# SPDX-License-Identifier: GPL-3.0-or-later
"""Who's in the crowd: everybody build-crowd.py makes, paint-crowd.py paints
and the game seats. A county fair somewhere between 1980 and 2000; generic
adults, pushed about with sliders, who resemble nobody in particular."""

WHITE, BLACK, ASIAN = {"caucasian": 1.0, "african": 0.0, "asian": 0.0}, {"caucasian": 0.0, "african": 1.0, "asian": 0.0}, {"caucasian": 0.0, "african": 0.0, "asian": 1.0}
MIXED, BROWN = {"caucasian": 0.45, "african": 0.35, "asian": 0.2}, {"caucasian": 0.55, "african": 0.05, "asian": 0.4}

SKINS = {
    "m_young": "sys/skins/young_caucasian_male", "m_young2": "sys/skins/young_caucasian_male2", "m_mid": "sys/skins/middleage_caucasian_male", "m_old": "sys/skins/old_caucasian_male",
    "m_stubble": "skins02/skins/jartur69_middleage_slavic_male_with_genitals_and_beard", "m_weathered": "skins02/skins/jartur69_old_slavic_male_with_genitals_and_beard",
    "m_ginger": "skins02/skins/toigo_light_skin_male_ginger", "m_freckles": "skins02/skins/toigo_light_skin_male_freckles", "m_tanned": "skins02/skins/toigo_light_skin_male_bronze",
    "m_black": "sys/skins/young_african_male", "m_black_mid": "sys/skins/middleage_african_male", "m_black_old": "sys/skins/old_african_male",
    "m_asian": "sys/skins/young_asian_male", "m_asian_mid": "sys/skins/middleage_asian_male",
    "f_young": "sys/skins/young_caucasian_female", "f_young2": "sys/skins/young_caucasian_female2", "f_mid": "sys/skins/middleage_caucasian_female", "f_old": "sys/skins/old_caucasian_female",
    "f_freckles": "skins01/skins/toigo_light_skin_female_freckles", "f_ginger": "skins01/skins/toigo_light_skin_female_ginger", "f_tanned": "skins01/skins/toigo_light_skin_female_bronze",
    "f_black": "sys/skins/young_african_female", "f_black_mid": "sys/skins/middleage_african_female", "f_asian": "sys/skins/young_asian_female", "f_indian": "skins01/skins/cutoff3d_indian_female_skin",
    "f_eurasian": "skins01/skins/onlytheghosts_middle_aged_eurasian_female",
}
# What hair colours reflect.
HAIR = {"black": (0.045, 0.04, 0.038), "dark": (0.1, 0.07, 0.05), "brown": (0.2, 0.135, 0.085), "light": (0.27, 0.175, 0.1), "blond": (0.42, 0.29, 0.16), "bleached": (0.52, 0.4, 0.25),
        "red": (0.36, 0.15, 0.065), "grey": (0.3, 0.285, 0.27), "white": (0.45, 0.435, 0.41), "salt": (0.27, 0.25, 0.23)}


def person(man, age, weight, race, skin, top, bottom, hair, tone, cloth, lower, **more):
    """`age` in years; `weight` 0-1; `cloth` and `lower`: what paint-crowd.py
    does to the shirt and the trousers."""
    slider = 0.1875 + (age - 10) / 15 * 0.3125 if age < 25 else 0.5 + (age - 25) / 65 * 0.5
    macro = {"gender": 1.0 if man else 0.0, "age": slider, "muscle": more.pop("muscle", 0.55 if man else 0.45), "weight": weight, "proportions": more.pop("proportions", 0.5),
             "height": more.pop("height", 0.55 if man else 0.47), "cupsize": 0.5, "firmness": 0.4, "race": race}
    return {"macro": macro, "skin": SKINS[skin], "top": top, "bottom": bottom, "hair": hair, "tone": HAIR[tone], "cloth": cloth, "lower": lower,
            "shoes": more.pop("shoes", "shoes05" if age < 45 else "shoes01"), **more}


TEE, KNIT = {"kind": "plain"}, {"kind": "knit"}
DENIM, DARK_DENIM, PALE_DENIM, BLACK_DENIM = ({"kind": "denim", "fade": f, "color": c} for f, c in ((0.55, (0.13, 0.19, 0.29)), (0.25, (0.055, 0.08, 0.14)), (0.9, (0.3, 0.38, 0.48)), (0.3, (0.035, 0.035, 0.04))))
KHAKI, OLIVE, GREY_WORK = ({"kind": "cotton", "color": c} for c in ((0.42, 0.34, 0.23), (0.15, 0.15, 0.09), (0.18, 0.18, 0.18)))


def plaid(a, b, size=0.075):
    return {"kind": "plaid", "color": a, "second": b, "size": size}


CAST = [
    person(1, 27, 0.5, WHITE, "m_young", "tee", "jeans", "mullet", "brown", {**TEE, "print": "bolt"}, DENIM, beard="moustache"),
    person(1, 46, 0.9, WHITE, "m_stubble", "tee", "jeans", "short", "dark", TEE, DENIM, hat="cap", beard="beard", belly=0.5, face="squint"),
    person(0, 26, 0.5, WHITE, "f_young", "fitted", "slim", "long", "blond", TEE, PALE_DENIM, face="smile"),
    person(0, 44, 0.68, WHITE, "f_mid", "tee", "slim", "perm", "red", TEE, DENIM),
    person(1, 64, 0.62, WHITE, "m_weathered", "shirt", "jeans", "short", "white", plaid((0.3, 0.035, 0.03), (0.03, 0.03, 0.035)), DARK_DENIM, hat="cowboy", beard="moustache", face="squint", shoes="shoes03"),
    person(1, 29, 0.5, BLACK, "m_black", "tee", "jeans", "crew", "black", {**TEE, "print": "number"}, DARK_DENIM, face="smile", height=0.62),
    person(0, 39, 0.66, BLACK, "f_black_mid", "tee", "trousers", "perm", "black", TEE, KHAKI, face="laugh"),
    person(1, 68, 0.74, WHITE, "m_old", "rolled", "trousers", "fringe", "white", {"kind": "chambray", "color": (0.3, 0.38, 0.47)}, GREY_WORK, hat="cap", belly=0.45, glasses=1),
    person(1, 31, 0.48, ASIAN, "m_asian", "long", "jeans", "messy", "black", TEE, DENIM),
    person(0, 69, 0.64, WHITE, "f_old", "long", "trousers", "perm", "white", KNIT, GREY_WORK, glasses=3, shoes="shoes04"),
    person(1, 41, 0.7, WHITE, "m_mid", "jacket", "jeans", "back", "salt", {"kind": "denim", "fade": 0.7, "color": (0.16, 0.22, 0.31)}, BLACK_DENIM, beard="beard"),
    person(0, 30, 0.45, ASIAN, "f_asian", "fitted", "cutoffs", "bob", "black", {**TEE, "stripes": 0.022}, DENIM, face="smile"),
    person(1, 53, 0.98, WHITE, "m_mid", "rolled", "jeans", "fringe", "dark", plaid((0.08, 0.14, 0.26), (0.5, 0.48, 0.42), 0.06), DENIM, hat="cap", belly=0.75, beard="long_beard"),
    person(0, 24, 0.5, WHITE, "f_freckles", "fitted", "cutoffs", "ponytail", "light", TEE, PALE_DENIM, hat="cap", face="laugh"),
    person(1, 23, 0.42, WHITE, "m_freckles", "tee", "shorts", "messy", "blond", {**TEE, "print": "number"}, {"kind": "cotton", "color": (0.06, 0.07, 0.1)}, hat="backwards", face="laugh"),
    person(1, 37, 0.62, WHITE, "m_tanned", "tee", "trousers", "short", "brown", {**TEE, "pocket": True}, OLIVE, glasses=2, muscle=0.75),
    person(0, 52, 0.86, WHITE, "f_mid", "tee", "trousers", "bob", "light", {**TEE, "print": "flower"}, BLACK_DENIM, glasses=4),
    person(1, 34, 0.55, BROWN, "m_tanned", "shirt", "jeans", "back", "black", plaid((0.42, 0.33, 0.16), (0.07, 0.045, 0.03), 0.09), DARK_DENIM, beard="moustache", shoes="shoes03"),
    person(0, 35, 0.55, BROWN, "f_indian", "long", "slim", "wavy", "black", {**TEE, "stripes": 0.05}, DENIM),
    person(1, 58, 0.66, BLACK, "m_black_mid", "rolled", "trousers", "crew", "salt", {"kind": "chambray", "color": (0.52, 0.5, 0.45)}, KHAKI, hat="bucket", beard="moustache", face="smile"),
    person(1, 30, 0.6, WHITE, "m_ginger", "hoodie", "jeans", "crew", "red", {"kind": "fleece"}, DENIM, hat="cap", beard="long_beard", muscle=0.65),
    person(0, 28, 0.58, WHITE, "f_ginger", "hoodie", "slim", "wavy", "red", {"kind": "fleece"}, BLACK_DENIM, face="smile"),
    person(1, 45, 0.55, WHITE, "m_weathered", "tee", "jeans", "mullet", "light", {**TEE, "print": "wings"}, PALE_DENIM, beard="long_beard", face="squint"),
    person(0, 58, 0.6, WHITE, "f_eurasian", "rolled", "jeans", "crew", "grey", {"kind": "chambray", "color": (0.45, 0.3, 0.3)}, PALE_DENIM, glasses=1),
    person(1, 50, 0.8, WHITE, "m_mid", "tee", "shorts", "fringe", "brown", {**TEE, "print": "bars"}, KHAKI, belly=0.6, glasses=2, face="gape"),
    person(0, 33, 0.72, WHITE, "f_tanned", "tee", "jeans", "ponytail", "brown", {**TEE, "print": "bars"}, DENIM),
    person(1, 72, 0.5, BLACK, "m_black_old", "shirt", "trousers", "crew", "white", {"kind": "chambray", "color": (0.56, 0.55, 0.52)}, GREY_WORK, hat="cap"),
    person(0, 37, 0.48, MIXED, "f_black", "fitted", "jeans", "afro", "dark", TEE, DENIM, face="smile"),
    # Dressed for snow.
    *[person(m, age, w, race, skin, "parka", low, hair, tone, {"kind": kind}, cloth, season="winter", hat=cover, hood=up, beard=beard, shoes="shoes03", face=face) for m, age, w, race, skin, low, hair, tone, kind, cloth, cover, up, beard, face in (
        (1, 44, 0.7, WHITE, "m_stubble", "jeans", "short", "dark", "quilted", DENIM, "beanie", None, "beard", "squint"),
        (0, 29, 0.5, WHITE, "f_young", "slim", "long", "light", "quilted", DARK_DENIM, "beanie", None, None, "smile"),
        (1, 62, 0.65, WHITE, "m_weathered", "trousers", "fringe", "white", "canvas", OLIVE, "cap", None, "moustache", "squint"),
        (0, 48, 0.7, BLACK, "f_black_mid", "trousers", "perm", "black", "quilted", GREY_WORK, None, True, None, ""),
        (1, 31, 0.52, BLACK, "m_black", "jeans", "crew", "black", "canvas", DARK_DENIM, "beanie", None, None, "laugh"),
        (0, 66, 0.66, WHITE, "f_old", "trousers", "perm", "white", "canvas", GREY_WORK, "beanie", None, None, ""),
        (1, 26, 0.5, ASIAN, "m_asian", "jeans", "messy", "black", "quilted", BLACK_DENIM, None, True, None, "gape"),
        (1, 52, 0.95, WHITE, "m_mid", "jeans", "fringe", "brown", "canvas", DENIM, "cap", None, "long_beard", "squint"),
        (0, 36, 0.6, BROWN, "f_indian", "jeans", "wavy", "black", "canvas", DENIM, None, True, None, "smile"),
        (0, 24, 0.48, WHITE, "f_ginger", "slim", "wavy", "red", "quilted", BLACK_DENIM, "beanie", None, None, "laugh"))],
    # Dressed for rain.
    *[person(m, age, w, race, skin, "raincoat", low, hair, tone, {"kind": "nylon"}, cloth, season="rain", hat=cover, hood=up, beard=beard, shoes="shoes03", face="squint") for m, age, w, race, skin, low, hair, tone, cloth, cover, up, beard in (
        (1, 40, 0.7, WHITE, "m_mid", "jeans", "short", "brown", DARK_DENIM, None, True, "beard"),
        (0, 34, 0.55, WHITE, "f_young2", "jeans", "long", "brown", DENIM, None, True, None),
        (1, 59, 0.75, BLACK, "m_black_old", "trousers", "crew", "salt", GREY_WORK, "cap", None, "moustache"),
        (0, 55, 0.7, WHITE, "f_mid", "trousers", "bob", "grey", KHAKI, None, True, None),
        (1, 28, 0.5, WHITE, "m_young2", "jeans", "messy", "light", DENIM, "cap", None, None))],
]
