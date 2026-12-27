"""Generate a separate review batch, with conservative checks on the proposed uses."""
import collections
import json
import re
import sys


# Unopened products only. OFF categories and culinary forms are estimates,
# not a manufacturer's statement about shelf life after opening.
DRY = set("""
    oil rice slow_grain dry_grain dry_beans dry_lentils split_lentils
    dry_split_pulses flour cornmeal chickpea_flour pasta puffed oats
    sugar cocoa soluble crackers cakes chips
    nuts seeds dried_fruit cashews pistachios coconut savory_nuts
""".split())


SHELF_STABLE = set("""
    vinegar cereal chocolate cookies rusks bran crumbs frisella candy infusion
""".split())


def storage(food, categories, *, panels=False):
    tags = set(categories)
    role = food["roles"][0][0]
    title = " ".join((food["name"], food.get("sales_name", ""))).casefold()
    evidence = {}
    if role == "ice_cream" or "en:frozen-foods" in tags or re.search(
        r"\b(?:surgelat[oaie]|congelat[oaie]|frozen)\b", title
    ):
        evidence["frozen"] = "off_category" if "en:frozen-foods" in tags else "off_name"
    if tags & {"en:refrigerated-foods", "en:chilled-foods"}:
        evidence["fridge"] = "off_category"
    if re.search(r"\b(?:refrigerat[oaie]|da frigo)\b", title):
        evidence["fridge"] = "off_name"
    if tags & {"en:canned-foods", "en:dry-pastas", "en:dried-products"}:
        evidence["pantry"] = "off_category"
    shelf = role in DRY or food.get("staple_type") == "dry_couscous"
    if panels:
        shelf |= role in SHELF_STABLE or (role == "couscous" and food["kcal"] >= 300)
    if not evidence and shelf and not re.search(
        r"\b(?:fresc[oa]|pront[oaie]|cott[oaie]|fresh)\b", title
    ):
        evidence["pantry"] = "culinary_form"
    if len(evidence) != 1:
        return {"storage": "unknown"}
    value, source = next(iter(evidence.items()))
    return {"storage": value, "storage_source": source, "storage_estimated": True}


def concern(f):
    role = f["roles"][0][0]
    name = f["name"].casefold()
    # Salt can contradict a single-ingredient description (e.g. pure oil).
    # Preserves and other prepared foods need a role-appropriate portion.
    if f["evidence"] == "single" and (f.get("salt") or 0) > 3:
        return "sale inatteso per la denominazione semplice"
    if role == "pasta" and f["protein"] == 0 and re.search(
        r"\b(?:semola|semoule|semolina|grano duro)\b", f["ingredients"], re.I
    ):
        return "proteine nulle nella pasta di semola"
    if role == "legume" and (f.get("salt") or 0) > 10:
        return "verificare se la tabella riguarda la salamoia"
    if role == "olives" and name.startswith("olio"):
        return "nome e forma discordanti"
    if role == "oil" and (f["fat"] < 85 or f["protein"] > 1 or f["carbs"] > 1):
        return "tabella olio"
    if role in {"dry_grain", "slow_grain", "flour", "puffed", "cornmeal", "oats",
                "dry_lentils", "split_lentils", "dry_split_pulses"} and (
        f["fat"] > 12 or f["protein"] > 30 or f["carbs"] < 25
    ):
        return "tabella da confrontare con il cereale o legume secco"
    if role in {"nuts", "seeds", "pistachios", "cashews"} and (
        f["protein"] > 50 or f["carbs"] > 48
    ):
        return "tabella da confrontare con il seme o frutto"
    if role == "rice" and (f["protein"] > 15 or f["fat"] > 6 or f["carbs"] < 58):
        return "tabella riso"
    if f["evidence"] != "single":
        if role in {"trail_mix", "syrup", "seeds", "protein_powder"} or (
            role == "chocolate" and ("marshmallow" in name or "saccottino" in name)
            or role == "fresh_pasta" and "arrabbiata" in name and "semola" not in f["ingredients"].lower()
            or role == "warm_grain" and "burgher" in name
            or role == "pastry" and "protein" in name
            or role == "pasta" and "cacio" in name
            or role == "cook_veg" and f["kcal"] > 150
            or role == "cocoa" and f["fat"] > 40
            or role == "puree" and "kinder" in name
        ):
            return "forma o destinazione da verificare"


def label_concern(food):
    role = food["roles"][0][0]
    name = food["name"].casefold()
    if role in {"flakes", "crackers", "batter", "pastry"} and food["kcal"] < 240:
        return "verificare la base della tabella, secca o preparata"
    if (role == "pasta" and "snack" in name
            or role == "pickled" and "cremos" in name
            or role == "warm_grain" and re.match("sauce|salsa|sugo", name)
            or role == "chocolate" and "con gocce" in name
            or role == "oven_potatoes" and "fagiolini" in name
            or role == "stew_fruit" and not food["ingredients"]):
        return "verificare la forma e la preparazione"


def select(source, output, ids, mode=None):
    if mode not in (None, "--labels", "--panels"):
        raise ValueError(mode)
    with open(source) as stream:
        foods = []
        for row in map(json.loads, stream):
            if "food" in row:
                food = row["food"]
                if mode and label_concern(food):
                    continue
                if "storage" not in food:
                    food.update(storage(food, row["categories"], panels=mode == "--panels"))
                foods.append(food)
    counts = collections.Counter(f["barcode"].lstrip("0") for f in foods)
    accepted = [f for f in foods if counts[f["barcode"].lstrip("0")] == 1 and not concern(f)]
    for food in accepted:
        minimum = 30 if food.get("staple_type") == "wheat_flour" else 1
        if food.get("pack") and food["pack"] < minimum:
            food["pack"] = None
    with open(output, "x") as dest:
        print("[", ",\n".join(json.dumps(f, ensure_ascii=False, sort_keys=True) for f in accepted),
              "]", sep="\n", file=dest)
    with open(ids, "x") as dest:
        json.dump([f["id"] for f in accepted], dest)
    print(len(accepted))


if __name__ == "__main__":
    select(*sys.argv[1:])
