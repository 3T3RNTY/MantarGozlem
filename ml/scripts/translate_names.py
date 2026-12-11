"""Machine-translate English common names into Turkish for species without a Turkish name.

Writes knowledge_base/common_names_tr_machine.csv (tracked in git), which build_kb.py reads:

    scientific_name, name_en, name_tr, reviewed

Only the first (main) English name of each species is translated. Existing rows are kept, so
hand corrections survive re-runs: fix `name_tr` and set `reviewed` to "yes" (the app then shows
it as a normal Turkish name instead of marking it as machine-translated). Literal translations
of mushroom names can be misleading, which is why unreviewed ones are labelled in the app. An
empty `name_tr` rejects a translation: the app shows the English name (done for garbled names of
poisonous species, e.g. "Kokulu" = fragrant for "Stinking Dapperling").

Model: Helsinki-NLP/opus-mt-tc-big-en-tr (MarianMT, CC BY 4.0), run locally on the GPU.

Example:
    uv run python scripts/build_kb.py           # names come from the knowledge base
    uv run python scripts/translate_names.py
    uv run python scripts/build_kb.py           # picks up the translations
"""

import argparse
import sqlite3

import pandas as pd
import torch
from tqdm import tqdm
from transformers import AutoModelForSeq2SeqLM, AutoTokenizer

from mantar.paths import APP_ASSETS, KNOWLEDGE_BASE

MODEL = "Helsinki-NLP/opus-mt-tc-big-en-tr"
OUT = KNOWLEDGE_BASE / "common_names_tr_machine.csv"


def translate(names: list[str], batch_size: int) -> list[str]:
    tok = AutoTokenizer.from_pretrained(MODEL)
    model = AutoModelForSeq2SeqLM.from_pretrained(MODEL).cuda().eval()
    out = []
    for i in tqdm(range(0, len(names), batch_size), desc="translate"):
        enc = tok(names[i : i + batch_size], return_tensors="pt", padding=True).to("cuda")
        with torch.no_grad():
            gen = model.generate(**enc, num_beams=4, max_new_tokens=32)
        out += tok.batch_decode(gen, skip_special_tokens=True)
    return [s.strip().rstrip(".") for s in out]


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    p.add_argument("--batch-size", type=int, default=64)
    args = p.parse_args()

    with sqlite3.connect(APP_ASSETS / "species.sqlite") as con:
        kb = pd.read_sql(
            "SELECT scientific_name, common_names_en FROM species "
            "WHERE common_names_en IS NOT NULL AND common_names_tr_source != 'native'",
            con,
        )
    kb["name_en"] = kb["common_names_en"].str.split("; ").str[0]

    old = pd.read_csv(OUT, dtype=str).fillna("") if OUT.exists() else pd.DataFrame(
        columns=["scientific_name", "name_en", "name_tr", "reviewed"]
    )  # fmt: skip
    # Re-translate only when the species is new or its main English name changed.
    done = set(zip(old["scientific_name"], old["name_en"], strict=True))
    todo = kb[
        [(s, n) not in done for s, n in zip(kb["scientific_name"], kb["name_en"], strict=True)]
    ]
    print(f"{len(kb)} species without a Turkish name, {len(todo)} to translate")
    new = pd.DataFrame(
        {
            "scientific_name": todo["scientific_name"],
            "name_en": todo["name_en"],
            "name_tr": translate(todo["name_en"].tolist(), args.batch_size) if len(todo) else [],
            "reviewed": "",
        }
    )
    keep = old[
        old["scientific_name"].isin(set(kb["scientific_name"]) - set(todo["scientific_name"]))
    ]
    out = pd.concat([keep, new]).sort_values("scientific_name")
    out.to_csv(OUT, index=False, lineterminator="\n")
    print(f"wrote {OUT} ({len(out)} names, {(out['reviewed'] == 'yes').sum()} reviewed)")


if __name__ == "__main__":
    main()
