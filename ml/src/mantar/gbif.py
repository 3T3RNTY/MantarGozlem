"""GBIF backbone taxonomy: accepted species + higher ranks, occurrence counts, vernacular names."""

from collections import Counter

from mantar.http import get_json, pmap

API = "https://api.gbif.org/v1"
RANKS = ("species", "genus", "family", "order", "class", "phylum")


def match_names(names: list[str], workers: int = 4) -> dict[str, dict]:
    """{name: GBIF name-match JSON} (fuzzy match within kingdom Fungi)."""

    def one(name: str) -> dict:
        return get_json(
            f"{API}/species/match", {"name": name, "kingdom": "Fungi", "strict": "false"}
        )

    return dict(zip(names, pmap(one, names, "GBIF match", workers), strict=True))


def accepted_taxon(match: dict) -> dict | None:
    """Accepted species-level taxon from a match, or None if it didn't resolve to a species."""
    if match.get("matchType") == "NONE" or not match.get("speciesKey"):
        return None
    return {"gbif_key": match["speciesKey"], **{rank: match.get(rank) for rank in RANKS}}


def occurrence_counts(keys: list[int], workers: int = 3) -> dict[int, dict]:
    """{key: {"total": n, "continents": {continent: n}}} from the occurrence index."""

    def one(key: int) -> dict:
        r = get_json(
            f"{API}/occurrence/search",
            {"taxonKey": key, "limit": 0, "facet": "continent", "facetLimit": 10},
        )
        facets = {c["name"]: c["count"] for f in r.get("facets", []) for c in f["counts"]}
        return {"total": r["count"], "continents": facets}

    return dict(zip(keys, pmap(one, keys, "GBIF occurrences", workers), strict=True))


def vernacular_names(keys: list[int], langs=("eng", "tur"), workers: int = 3) -> dict[int, dict]:
    """{key: {lang: [names, most frequently cited first]}}, case-insensitively deduplicated."""

    def one(key: int) -> dict:
        r = get_json(f"{API}/species/{key}/vernacularNames", {"limit": 500}) or {"results": []}
        out = {}
        for lang in langs:
            counts = Counter(
                v["vernacularName"].strip() for v in r["results"] if v.get("language") == lang
            )
            seen, names = set(), []
            for name, _ in counts.most_common():
                if name.lower() not in seen:
                    seen.add(name.lower())
                    names.append(name)
            out[lang] = names
        return out

    return dict(zip(keys, pmap(one, keys, "GBIF vernacular", workers), strict=True))
