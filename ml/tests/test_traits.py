import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))

from train_traits import parse_caption  # noqa: E402


def test_colour_belongs_to_the_nearest_part():
    text = (
        "The mushroom has a vibrant red cap adorned with white spots. "
        "Supporting the cap is a thick, light yellowish-white stem."
    )
    assert parse_caption(text) == ["cap_red", "spots", "stem_white"]


def test_copula_and_dark_shades():
    assert parse_caption("The cap is dark brown and the stem appears to be pale yellow.") == [
        "cap_dark",
        "stem_yellow",
    ]


def test_negations_are_skipped():
    assert parse_caption("The gills are not visible. There is no ring on the stem.") == []
    assert parse_caption("It has no pores.") == []


def test_colour_of_another_object_is_not_the_parts():
    assert parse_caption("The stem has a white ring near the top.") == ["ring"]


def test_structures_and_substrate():
    text = "Several orange brackets grow on a fallen log. The underside shows small pores."
    assert parse_caption(text) == ["bracket", "on_wood", "pores"]


def test_missing_caption():
    assert parse_caption(None) == []
