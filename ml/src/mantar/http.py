"""Small HTTP helpers: resumable file downloads and cached JSON API calls with backoff."""

import hashlib
import json
import time
from collections.abc import Callable, Iterable
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import requests
from tqdm import tqdm

from mantar.paths import HTTP_CACHE

HEADERS = {"User-Agent": "MantarGozlem/0.1 (student course project; offline mushroom ID app)"}


def get_json(
    url: str, params: dict | None = None, post: bool = False, attempts: int = 8
) -> dict | None:
    """GET/POST a JSON API, cached on disk forever (delete HTTP_CACHE to refresh).

    404 is cached as None. Rate limits / dropped connections are retried with backoff,
    honouring Retry-After when the server sends one.
    """
    key = hashlib.sha1((url + json.dumps(params, sort_keys=True)).encode()).hexdigest()
    path = HTTP_CACHE / key[:2] / f"{key}.json"
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))

    for attempt in range(attempts):
        try:
            if post:
                r = requests.post(url, data=params, headers=HEADERS, timeout=120)
            else:
                r = requests.get(url, params=params, headers=HEADERS, timeout=60)
            if r.status_code == 404:
                data = None
                break
            r.raise_for_status()
            data = r.json()
            break
        except requests.RequestException as e:
            if attempt == attempts - 1:
                raise
            retry_after = getattr(e.response, "headers", {}).get("Retry-After", "")
            time.sleep(int(retry_after) if retry_after.isdigit() else 2 ** (attempt + 1))

    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    return data


def pmap(fn: Callable, items: Iterable, desc: str, workers: int = 4) -> list:
    """Thread-parallel map with a progress bar (for I/O-bound API calls)."""
    items = list(items)
    with ThreadPoolExecutor(workers) as pool:
        return list(tqdm(pool.map(fn, items), total=len(items), desc=desc))


def download(url: str, dest: Path, attempts: int = 20) -> None:
    """Stream `url` to `dest`, resuming a partial `.part` file after dropped connections."""
    part = dest.with_suffix(dest.suffix + ".part")
    for i in range(1, attempts + 1):
        try:
            done = part.stat().st_size if part.exists() else 0
            headers = HEADERS | ({"Range": f"bytes={done}-"} if done else {})
            with requests.get(url, headers=headers, stream=True, timeout=60) as r:
                if r.status_code == 416:  # already complete
                    break
                r.raise_for_status()
                if done and r.status_code != 206:  # server ignored Range -> restart
                    done = 0
                total = done + int(r.headers.get("content-length", 0))
                with (
                    open(part, "ab" if done else "wb") as f,
                    tqdm(
                        total=total, initial=done, unit="B", unit_scale=True, desc=dest.name
                    ) as bar,
                ):
                    for chunk in r.iter_content(chunk_size=1 << 20):
                        f.write(chunk)
                        bar.update(len(chunk))
            break
        except requests.RequestException as e:
            if i == attempts:
                raise
            wait = min(10 * i, 120)
            print(f"{dest.name}: {e.__class__.__name__}, retry {i}/{attempts - 1} in {wait}s")
            time.sleep(wait)
    part.rename(dest)
