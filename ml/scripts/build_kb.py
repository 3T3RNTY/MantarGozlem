"""Build the offline species knowledge base (app/assets/species.sqlite, tracked in git).

One row per classifier class (taxonomy.parquet), keyed by class_idx and GBIF key:
    names (scientific; English/Turkish common names - Turkish falls back to a machine
    translation (translate_names.py), then to English),
    taxonomy, edibility (most severe value over all sources, then manual review),
    caution notes, commonness (GBIF occurrence counts, global + per continent),
    Wikipedia summaries (en/tr), lookalikes (Wikidata "different from" + a manual list),
    links, sources, typical visual traits (train_traits.py) and reference photo credits
    (build_photos.py). Two columns drive the app's orange caution (app/lib/ml/assessment.dart):
    genus_risk ("deadly" for every species of a genus with a deadly species) and
    toxic_lookalikes (lookalikes that are deadly or poisonous).

Manual review lives in knowledge_base/edibility_overrides.csv (tracked in git):
    a species row with `edibility` set replaces the automatic value; a `note` (and its Turkish
    `note_tr`) is shown as a caution. A one-word name (a genus) attaches its note to every
    species of that genus, and `genus_risk` = deadly marks a genus with deadly species that the
    edibility data doesn't show (genera with a species rated deadly are marked automatically).
knowledge_base/lookalikes.csv (tracked) adds well-known dangerous confusions; pairs are symmetric.

All API responses are cached (see mantar.http), so re-runs are offline and fast.

Example:
    uv run python scripts/build_kb.py
"""

import json
import re
import sqlite3
from urllib.parse import unquote

import numpy as np
import pandas as pd
from tqdm import tqdm

from mantar.data import load_taxonomy
from mantar.gbif import occurrence_counts, vernacular_names
from mantar.http import get_json, pmap
from mantar.paths import APP_ASSETS, CHECKPOINTS, KNOWLEDGE_BASE, PROCESSED

OUT = APP_ASSETS / "species.sqlite"  # tracked in git: bundled with the app, works on clone
TRAIT_PROFILES = CHECKPOINTS / "trait_profiles.parquet"  # from train_traits.py
PHOTOS = PROCESSED / "photos.parquet"  # from build_photos.py
OVERRIDES = KNOWLEDGE_BASE / "edibility_overrides.csv"
MACHINE_NAMES = KNOWLEDGE_BASE / "common_names_tr_machine.csv"  # from translate_names.py
LOOKALIKES = KNOWLEDGE_BASE / "lookalikes.csv"

# Most severe first. A species gets the most severe edibility any source reports.
EDIBILITY_ORDER = [
    "deadly",
    "poisonous",
    "psychoactive",
    "caution",
    "inedible",
    "edible_cooked",
    "edible",
    "unknown",
]
WIKIDATA_EDIBILITY = {
    "deadly mushroom": "deadly",
    "poisonous mushroom": "poisonous",
    "psychoactive mushroom": "psychoactive",
    "caution mushroom": "caution",
    "allergenic mushroom": "caution",
    "inedible mushroom": "inedible",
    "edible when cooked": "edible_cooked",
    "edible mushroom": "edible",
    "choice mushroom": "edible",
}
SPARQL = """
    SELECT ?name ?item ?edLabel ?cn ?enwiki ?trwiki ?inat ?diffName WHERE {
      VALUES ?name { %s }
      { ?item wdt:P225 ?name . } UNION { VALUES (?name ?gbif) { %s } ?item wdt:P846 ?gbif . }
      OPTIONAL { ?item wdt:P789 ?ed . ?ed rdfs:label ?edLabel . FILTER(LANG(?edLabel) = "en") }
      OPTIONAL { ?item wdt:P1843 ?cn . FILTER(LANG(?cn) IN ("en", "tr")) }
      OPTIONAL { ?enwiki schema:about ?item ; schema:isPartOf <https://en.wikipedia.org/> . }
      OPTIONAL { ?trwiki schema:about ?item ; schema:isPartOf <https://tr.wikipedia.org/> . }
      OPTIONAL { ?item wdt:P3151 ?inat . }
      OPTIONAL { ?item wdt:P1889 ?diff . ?diff wdt:P225 ?diffName . }
    }"""


def wikidata(tax: pd.DataFrame, chunk: int = 150) -> dict[str, dict]:
    """Per scientific name: Wikidata item, edibility, common names, sitelinks, iNat id, lookalikes.

    Items are matched by GBIF key (P846) or by taxon name (P225).
    """
    rows = tax[["species", "gbif_key"]].to_dict("records")
    batches = [rows[i : i + chunk] for i in range(0, len(rows), chunk)]

    def run(batch: list[dict]) -> list[dict]:
        names = " ".join(json.dumps(r["species"]) for r in batch)
        pairs = " ".join(
            f'({json.dumps(r["species"])} "{int(r["gbif_key"])}")'
            for r in batch
            if pd.notna(r["gbif_key"])
        )
        res = get_json(
            "https://query.wikidata.org/sparql",
            {"query": SPARQL % (names, pairs), "format": "json"},
            post=True,  # the query is too long for a GET URL
        )
        return res["results"]["bindings"]

    out: dict[str, dict] = {}
    for bindings in pmap(run, batches, "wikidata", workers=2):
        for b in bindings:
            v = {k: x["value"] for k, x in b.items()}
            d = out.setdefault(
                v["name"],
                {
                    "qid": v["item"].rsplit("/", 1)[-1],
                    "edibility": set(),
                    "common_en": set(),
                    "common_tr": set(),
                    "enwiki": None,
                    "trwiki": None,
                    "inat": None,
                    "diff": set(),
                },
            )
            if v.get("edLabel") in WIKIDATA_EDIBILITY:
                d["edibility"].add(WIKIDATA_EDIBILITY[v["edLabel"]])
            if "cn" in v:
                d[f"common_{b['cn'].get('xml:lang')}"].add(v["cn"])
            for k in ("enwiki", "trwiki", "inat"):
                d[k] = d[k] or v.get(k)
            if "diffName" in v:
                d["diff"].add(v["diffName"])
    return out


def wiki_summaries(urls: list[str], chunk: int = 20) -> dict[str, dict]:
    """Lead-section plain-text extracts, 20 pages per MediaWiki API call (per-page REST calls
    get throttled hard). Returns {article url: {"title", "extract", "url"}}."""
    by_host: dict[str, dict[str, str]] = {}
    for url in urls:
        host, title = url.split("/wiki/", 1)
        by_host.setdefault(host, {})[unquote(title).replace("_", " ")] = url

    out: dict[str, dict] = {}
    for host, titles in by_host.items():
        names = sorted(titles)
        for i in tqdm(range(0, len(names), chunk), desc=f"wikipedia {host}"):
            batch = names[i : i + chunk]
            r = get_json(
                f"{host}/w/api.php",
                {
                    "action": "query",
                    "prop": "extracts",
                    "exintro": 1,
                    "explaintext": 1,
                    "redirects": 1,
                    "format": "json",
                    "formatversion": 2,
                    "titles": "|".join(batch),
                },
            )
            q = r.get("query", {})
            # Follow title normalisation / redirects back to the requested title.
            alias = {t: t for t in batch}
            for m in q.get("normalized", []) + q.get("redirects", []):
                for src, dst in list(alias.items()):
                    if dst == m["from"]:
                        alias[src] = m["to"]
            pages = {p["title"]: p for p in q.get("pages", []) if p.get("extract")}
            for src, dst in alias.items():
                if dst in pages:
                    url = titles[src]
                    out[url] = {"title": dst, "extract": pages[dst]["extract"], "url": url}
    return out


def trait_profiles() -> pd.Series:
    """class_idx -> JSON {trait id: mean probability over the species' photos, in percent};
    values below 3 % are left out (the app reads a missing trait as 0)."""
    prof = (pd.read_parquet(TRAIT_PROFILES).set_index("class_idx") * 100).round().astype(int)
    return prof.apply(
        lambda r: json.dumps({k: v for k, v in r.items() if v >= 3}, separators=(",", ":")),
        axis=1,
    ).rename("traits")


def photo_credits() -> pd.Series:
    """class_idx -> JSON [{file, author, licence}] of the bundled reference photos."""
    df = pd.read_parquet(PHOTOS).sort_values(["class_idx", "n"])
    return (
        df.groupby("class_idx")
        .apply(
            lambda g: json.dumps(g[["file", "author", "licence"]].to_dict("records")),
            include_groups=False,
        )
        .rename("photos")
    )


def load_overrides() -> tuple[dict[str, str], dict[str, str], dict[str, str], set[str]]:
    """({species: edibility}, {species or genus: note}, {same: Turkish note}, {risky genus})
    from the manual review file."""
    df = pd.read_csv(OVERRIDES, dtype=str).fillna("")
    bad = set(df["edibility"]) - set(EDIBILITY_ORDER) - {""}
    assert not bad, f"unknown edibility values in {OVERRIDES.name}: {bad}"
    assert set(df["genus_risk"]) <= {"", "deadly"}, f"{OVERRIDES.name}: genus_risk is deadly/empty"
    edibility = {r.name: r.edibility for r in df.itertuples() if r.edibility}
    notes = {r.name: r.note for r in df.itertuples() if r.note}
    notes_tr = {r.name: r.note_tr for r in df.itertuples() if r.note_tr}
    assert notes_tr.keys() == notes.keys(), f"{OVERRIDES.name}: every note needs a note_tr"
    risky = {r.name for r in df.itertuples() if r.genus_risk}
    return edibility, notes, notes_tr, risky


def load_lookalikes() -> list[tuple[str, str]]:
    """Manual (species, lookalike) pairs; build_kb adds both directions."""
    df = pd.read_csv(LOOKALIKES, dtype=str)
    return list(zip(df["species"], df["lookalike"], strict=True))


def load_machine_names() -> dict[str, tuple[str, bool]]:
    """{species: (Turkish name, reviewed by hand)} from translate_names.py's output. Unreviewed
    rows the model left untranslated ("Chanterelle" -> "Chanterelle") are skipped."""
    if not MACHINE_NAMES.exists():
        return {}
    df = pd.read_csv(MACHINE_NAMES, dtype=str).fillna("")
    reviewed = df["reviewed"] == "yes"
    usable = (df["name_tr"] != "") & (
        reviewed | (df["name_tr"].str.lower() != df["name_en"].str.lower())
    )
    return {r.scientific_name: (r.name_tr, r.reviewed == "yes") for r in df[usable].itertuples()}


def most_severe(values: set[str]) -> str:
    return min(values, key=EDIBILITY_ORDER.index) if values else "unknown"


def commonness_tier(counts: pd.Series) -> pd.Series:
    """Fixed tiers on global GBIF occurrence counts (readable, stable across rebuilds)."""
    bins = [-1, 500, 5_000, 50_000, np.inf]
    return pd.cut(counts, bins, labels=["rare", "uncommon", "common", "very_common"]).astype(str)


def join_names(*groups) -> str | None:
    """Merge name lists, keeping order and dropping near-duplicates
    ("Death Cap" / "Deathcap" / "The Death Cap")."""
    seen, out = set(), []
    for name in (n for g in groups for n in g):
        key = re.sub(r"[^a-z0-9çğıöşü]", "", name.lower().removeprefix("the "))
        if key not in seen:
            seen.add(key)
            out.append(name)
    return "; ".join(out) or None


def main() -> None:
    OUT.parent.mkdir(parents=True, exist_ok=True)
    tax = load_taxonomy()
    known = set(tax["species"])
    override_edibility, notes, notes_tr, risky_genera = load_overrides()
    machine_names = load_machine_names()
    manual_pairs = load_lookalikes()
    missing = {n for pair in manual_pairs for n in pair} - known
    assert not missing, f"{LOOKALIKES.name}: not in the taxonomy: {sorted(missing)}"

    wd = wikidata(tax)
    lookalikes = {name: d.get("diff", set()) & known for name, d in wd.items()}
    for a, b in manual_pairs + [(b, a) for a, b in manual_pairs]:
        lookalikes.setdefault(a, set()).add(b)
    for a, others in list(lookalikes.items()):  # Wikidata isn't always symmetric
        for b in others:
            lookalikes.setdefault(b, set()).add(a)
    keys = [int(k) for k in tax["gbif_key"].dropna().unique()]
    counts = occurrence_counts(keys)
    vernacular = vernacular_names(keys)
    urls = [d[k] for d in wd.values() for k in ("enwiki", "trwiki") if d.get(k)]
    extracts = wiki_summaries(urls)

    rows = []
    for t in tax.itertuples():
        d = wd.get(t.species, {})
        key = None if pd.isna(t.gbif_key) else int(t.gbif_key)
        vn = vernacular.get(key, {})

        ed_sources = {f"wikidata:{e}" for e in d.get("edibility", ())}
        if t.poisonous == 1:
            ed_sources.add("fungitastic:poisonous")
        edibility = most_severe({s.split(":", 1)[1] for s in ed_sources})
        if t.species in override_edibility:
            edibility = override_edibility[t.species]
            ed_sources.add(f"manual:{edibility}")
        note = " ".join(n for n in (notes.get(t.genus), notes.get(t.species)) if n) or None
        note_tr = " ".join(n for n in (notes_tr.get(t.genus), notes_tr.get(t.species)) if n) or None

        names_en = join_names(sorted(d.get("common_en", ())), vn.get("eng", []))
        names_tr = join_names(sorted(d.get("common_tr", ())), vn.get("tur", []))
        mt = machine_names.get(t.species)
        if names_tr:
            tr_source = "native"
        elif mt and names_en:
            # Translated main name first, the English names after it for reference.
            names_tr = join_names([mt[0]], names_en.split("; "))
            tr_source = "reviewed" if mt[1] else "machine"
        else:
            tr_source = "english" if names_en else None
        en, tr = extracts.get(d.get("enwiki")), extracts.get(d.get("trwiki"))
        c = counts.get(key, {})
        rows.append(
            {
                "class_idx": t.class_idx,
                "gbif_key": key,
                "scientific_name": t.species,
                "genus": t.genus,
                "family": t.family,
                "order_name": t.order,
                "common_names_en": names_en,
                # The app shows Turkish names when available, otherwise the English ones.
                "common_names_tr": names_tr or names_en,
                "common_names_tr_source": tr_source,  # native | reviewed | machine | english
                "common_names_tr_is_fallback": tr_source == "english",
                "edibility": edibility,
                "edibility_sources": "; ".join(sorted(ed_sources)) or None,
                "edibility_note": note,
                "edibility_note_tr": note_tr,
                "gbif_occurrences": c.get("total"),
                "continent_occurrences": json.dumps(c.get("continents", {})),
                "lookalikes": "; ".join(sorted(lookalikes.get(t.species, ()))) or None,
                "summary_en": en and en["extract"],
                "summary_tr": tr and tr["extract"],
                "wikipedia_en": en and en["url"],
                "wikipedia_tr": tr and tr["url"],
                "inaturalist": d.get("inat") and f"https://www.inaturalist.org/taxa/{d['inat']}",
                "gbif": key and f"https://www.gbif.org/species/{key}",
                "wikidata": d.get("qid") and f"https://www.wikidata.org/wiki/{d['qid']}",
                "training_sources": t.sources,
            }
        )
    kb = pd.DataFrame(rows)
    kb["commonness"] = commonness_tier(kb["gbif_occurrences"].fillna(0))
    # Nullable ints, so SQLite stores INTEGER instead of REAL (missing values made them floats).
    kb[["gbif_key", "gbif_occurrences"]] = kb[["gbif_key", "gbif_occurrences"]].astype("Int64")
    kb = kb.join(trait_profiles(), on="class_idx").join(photo_credits(), on="class_idx")

    deadly_genera = set(kb.loc[kb["edibility"] == "deadly", "genus"]) | risky_genera
    kb["genus_risk"] = kb["genus"].map(lambda g: "deadly" if g in deadly_genera else None)
    toxic = set(kb.loc[kb["edibility"].isin(["deadly", "poisonous"]), "scientific_name"])
    kb["toxic_lookalikes"] = kb["scientific_name"].map(
        lambda n: "; ".join(sorted(lookalikes.get(n, set()) & toxic)) or None
    )

    unmatched = set(override_edibility) | {n for n in notes if " " in n}
    unmatched |= {g for g in risky_genera if g not in set(tax["genus"])}
    if unmatched - known:
        print("override names not in taxonomy:", ", ".join(sorted(unmatched - known)))

    OUT.unlink(missing_ok=True)
    with sqlite3.connect(OUT) as con:
        kb.to_sql("species", con, index=False)
        con.execute("CREATE UNIQUE INDEX idx_species_class ON species(class_idx)")
        con.execute("CREATE INDEX idx_species_genus ON species(genus)")
        pd.DataFrame(
            [
                (
                    "edibility",
                    "Wikidata P789 (CC0); FungiTastic 'poisonous' flag (CC BY-SA); "
                    "manual review (knowledge_base/edibility_overrides.csv)",
                ),
                ("common_names", "Wikidata P1843 (CC0); GBIF vernacular names (GBIF.org)"),
                (
                    "common_names_tr (machine)",
                    "Helsinki-NLP/opus-mt-tc-big-en-tr (CC BY 4.0), "
                    "knowledge_base/common_names_tr_machine.csv",
                ),
                ("commonness", "GBIF occurrence counts (GBIF.org)"),
                ("summary_en/tr", "Wikipedia page summaries (CC BY-SA 4.0)"),
                (
                    "lookalikes",
                    "Wikidata P1889 (CC0); manual list (knowledge_base/lookalikes.csv)",
                ),
                (
                    "genus_risk, toxic_lookalikes",
                    "derived from edibility and lookalikes; manual genus_risk "
                    "(knowledge_base/edibility_overrides.csv)",
                ),
                (
                    "traits",
                    "probes on BioCLIP 2 embeddings trained on FungiTastic captions "
                    "(ml/scripts/train_traits.py)",
                ),
                (
                    "photos",
                    "training images: iNaturalist 2021, FGVCx 2018, FungiTastic "
                    "(per-photo licence and author in the photos column)",
                ),
            ],
            columns=["fields", "source"],
        ).to_sql("sources", con, index=False)

    print(f"wrote {OUT} ({OUT.stat().st_size / 2**20:.1f} MiB, {len(kb)} species)")
    print(kb["edibility"].value_counts().to_string())
    tr = kb["common_names_tr_source"].value_counts()
    print(
        f"en names {kb['common_names_en'].notna().sum()} | "
        f"tr names {tr.get('native', 0)} native, {tr.get('reviewed', 0)} reviewed, "
        f"{tr.get('machine', 0)} machine-translated, {tr.get('english', 0)} English fallback | "
        f"notes {kb['edibility_note'].notna().sum()} | "
        f"lookalikes {kb['lookalikes'].notna().sum()} "
        f"(toxic {kb['toxic_lookalikes'].notna().sum()}) | "
        f"risky genera {len(deadly_genera)} ({kb['genus_risk'].notna().sum()} species) | "
        f"en summary {kb['summary_en'].notna().sum()} | tr summary {kb['summary_tr'].notna().sum()}"
    )


if __name__ == "__main__":
    main()
