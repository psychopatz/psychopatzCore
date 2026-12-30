#!/usr/bin/env python3
"""Deterministic offline distiller for 1993 Knox Country PZ item shorthand & category slots.

Generates:
  1. tools/nlp_datasets/slots/trade_commerce_slots_en.json
  2. Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/Definitions/Lexicons/TradeCommerceSlots_EN.lua

Maps colloquial 1993 Project Zomboid player phrasing ("seafood", "cans of food",
"fresh meat", "carpentry tools", "car parts", "sledge", "gen mag", "12g", "9mm",
"ripped sheets", "gas can", "smokes", "bourbon", etc.) AND all 12 MarketSense root
categories + major subcategories onto canonical MarketSense cat:/sub:/tag:/anyTag:
selectors and Build 42 fluid IDs. Validates every selector against MarketSense
MS_TagMapper_Roots.lua / MS_TagMapper_Parents.lua / MS_filter_Theme_Rules.lua,
enforces pure ASCII, 1993 Knox Country era hygiene, 0 alias collisions, and
longest-phrase-first matching.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
WORKSHOP_ROOT = REPO_ROOT.parent
SLOTS_JSON_PATH = REPO_ROOT / "tools" / "nlp_datasets" / "slots" / "trade_commerce_slots_en.json"
SLOTS_LUA_PATH = (
    REPO_ROOT
    / "Contents"
    / "mods"
    / "PsychopatzCore"
    / "common"
    / "media"
    / "lua"
    / "shared"
    / "PsychopatzCore"
    / "Definitions"
    / "Lexicons"
    / "TradeCommerceSlots_EN.lua"
)
MS_ROOTS_PATH = (
    WORKSHOP_ROOT
    / "MarketSense"
    / "Contents"
    / "mods"
    / "MarketSense"
    / "42.23"
    / "media"
    / "lua"
    / "shared"
    / "MarketSense"
    / "signatures"
    / "tags"
    / "MS_TagMapper_Roots.lua"
)
MS_PARENTS_PATH = (
    WORKSHOP_ROOT
    / "MarketSense"
    / "Contents"
    / "mods"
    / "MarketSense"
    / "42.23"
    / "media"
    / "lua"
    / "shared"
    / "MarketSense"
    / "signatures"
    / "tags"
    / "MS_TagMapper_Parents.lua"
)
MS_THEMES_PATH = (
    WORKSHOP_ROOT
    / "MarketSense"
    / "Contents"
    / "mods"
    / "MarketSense"
    / "42.23"
    / "media"
    / "lua"
    / "shared"
    / "MarketSense"
    / "signatures"
    / "TagFilters"
    / "MS_filter_Theme_Rules.lua"
)

MAX_COMPILED_BYTES = 20480

# Curated 1993 Knox Country PZ shorthand, all 12 MarketSense root categories, and
# natural-language subcategories (MIT/CC-BY-4.0/vanilla PZ + MarketSense taxonomy).
CURATED_SLOTS: list[dict[str, Any]] = [
    # --- 1. Food & Rations (root + exact MarketSense food hierarchy tags) ---
    {"id": "food", "label": "food", "cat": "Food", "aliases": [
        "food", "foods", "eat", "rations", "groceries", "grub", "provisions", "something to eat", "edibles",
    ]},
    {"id": "food_urgent", "label": "food", "cat": "Food", "urgent": "food", "aliases": [
        "hungry", "starving", "famished",
    ]},
    {"id": "canned_food", "label": "canned food", "cat": "Food", "anyTag": ["FoodNonPerishableCanned", "FoodPreserved"], "aliases": [
        "canned", "canned food", "canned goods", "cans of food", "tins of food", "tin cans",
        "canned beans", "canned soup", "canned meat", "canned veggies", "canned fruit",
        "tinned food", "tins", "cans", "mre", "preserved food", "pickled food", "jars of food",
    ]},
    {"id": "nonperishable_food", "label": "non-perishable food", "cat": "Food", "tag": "FoodNonPerishable", "aliases": [
        "nonperishable", "non perishable", "shelf stable", "dry food", "dry goods",
        "boxed food", "packaged food", "pantry food", "long lasting food",
    ]},
    {"id": "fresh_food", "label": "fresh food", "cat": "Food", "tag": "FoodPerishable", "perishable": True, "aliases": [
        "fresh food", "perishable", "perishables", "perishable food", "cooked food", "hot food", "hot meals",
    ]},
    {"id": "seafood", "label": "seafood", "cat": "Food", "tag": "FoodSeafood", "perishable": True, "aliases": [
        "seafood", "fish", "fishes", "fresh fish", "canned fish", "fish fillet", "fillet",
        "cod", "salmon", "trout", "bass", "pike", "catfish", "tuna", "sardines", "shrimp",
    ]},
    {"id": "meat", "label": "meat", "cat": "Food", "tag": "FoodMeat", "perishable": True, "aliases": [
        "meat", "meats", "fresh meat", "steak", "pork", "beef", "venison", "chicken", "bacon", "ham", "sausage", "jerky", "poultry",
    ]},
    {"id": "produce", "label": "fresh produce", "cat": "Food", "anyTag": ["FoodVegetables", "FoodFruits"], "perishable": True, "aliases": [
        "produce", "fresh produce", "vegetables", "veggies", "greens", "fruit", "fruits", "fresh fruit", "berries",
    ]},
    {"id": "dairy", "label": "dairy", "cat": "Food", "anyTag": ["FoodCheese", "FoodPerishableDairy", "FoodNonPerishableDairy", "BeverageMilk"], "perishable": True, "aliases": [
        "dairy", "milk", "cheese", "butter", "yogurt", "eggs",
    ]},
    {"id": "bakery", "label": "baked goods", "cat": "Food", "anyTag": ["FoodBaking", "FoodPerishableBread", "FoodNonPerishableBread"], "aliases": [
        "bread", "baked goods", "bakery", "flour", "baking supplies", "pastry",
    ]},
    {"id": "snacks", "label": "snacks", "cat": "Food", "anyTag": ["FoodSnack", "FoodCandy"], "aliases": [
        "snacks", "snack food", "chips", "crisps", "crackers", "nuts", "trail mix",
    ]},
    {"id": "spices", "label": "spices", "cat": "Food", "anyTag": ["FoodSpice", "FoodHerb", "FoodNonPerishableSauce"], "aliases": [
        "spices", "seasoning", "salt", "condiments", "sauces",
    ]},
    {"id": "coffee", "label": "coffee", "cat": "Food", "anyTag": ["FoodCoffee", "FoodTea", "BeverageCoffee", "BeverageTea"], "itemHint": "coffee", "aliases": [
        "coffee", "tea", "teabag",
    ]},
    {"id": "candy", "label": "candy", "cat": "Food", "tag": "FoodCandy", "itemHint": "candy", "aliases": [
        "candy", "chocolate", "sweets", "candy bar",
    ]},
    {"id": "pet_food", "label": "pet food", "cat": "Food", "tag": "FoodPetFood", "aliases": [
        "pet food", "dog food", "cat food",
    ]},

    # --- 2. Liquids, Drinks & Build 42 Fluids ---
    {"id": "liquids", "label": "liquids", "cat": "Liquid", "aliases": [
        "liquid", "liquids", "fluid", "fluids",
    ]},
    {"id": "drinks", "label": "drinks", "anyTag": ["Beverage", "LiquidBeverage"], "aliases": [
        "drink", "drinks", "beverage", "beverages", "soda", "pop", "juice", "soft drinks", "something to drink",
    ]},
    {"id": "water", "label": "water", "anyTag": ["LiquidWater", "BeverageWater"], "fluid": "Water", "aliases": [
        "water", "clean water", "drinking water", "bottles of water", "bottled water", "canteen", "water bottle",
    ]},
    {"id": "water_urgent", "label": "water", "anyTag": ["LiquidWater", "BeverageWater"], "fluid": "Water", "urgent": "water", "aliases": [
        "thirsty", "parched", "dehydrated",
    ]},
    {"id": "alcohol", "label": "alcohol", "anyTag": ["Theme.Alcohol", "BeverageAlcohol", "LiquidAlcohol"], "fluid": "Whiskey", "aliases": [
        "alcohol", "booze", "liquor", "bourbon", "whiskey", "whisky", "beer", "wine",
    ]},
    {"id": "bleach", "label": "bleach", "cat": "Liquid", "fluid": "Bleach", "itemHint": "bleach", "aliases": [
        "bleach", "disinfectant bleach", "cleaning chemicals",
    ]},
    {"id": "fuel", "label": "fuel", "anyTag": ["Theme.Fuel", "LiquidFuel", "ResourceFuel"], "fluid": "Petrol", "aliases": [
        "fuel", "gas", "gasoline", "petrol", "diesel", "gas can", "jerrycan", "jerry can", "jugs of gas",
    ]},
    {"id": "propane", "label": "propane", "anyTag": ["Theme.Fuel", "ResourceFuel"], "itemHint": "propane", "aliases": [
        "propane", "propane tank", "torch fuel",
    ]},

    # --- 3. Medical & First Aid ---
    {"id": "medical", "label": "medical supplies", "cat": "Medical", "aliases": [
        "meds", "medical", "medical supplies", "medicine", "firstaid", "first aid", "first aid supplies", "medkit", "trauma kit",
    ]},
    {"id": "medical_urgent", "label": "bandages", "cat": "Medical", "urgent": "medical", "aliases": [
        "bleeding", "injured", "hurt", "wounded", "bitten",
    ]},
    {"id": "bandages", "label": "bandages", "cat": "Medical", "itemHint": "bandage", "aliases": [
        "bandage", "bandages", "gauze", "ripped sheets", "rags", "adhesive bandage", "rolls of bandage",
    ]},
    {"id": "antibiotics", "label": "antibiotics", "cat": "Medical", "itemHint": "antibiotics", "aliases": [
        "antibiotics", "antibiotic", "pills",
    ]},
    {"id": "painkillers", "label": "painkillers", "cat": "Medical", "itemHint": "painkiller", "aliases": [
        "painkillers", "painkiller", "beta blockers", "betablockers", "vitamins", "antidepressants",
    ]},
    {"id": "sutures", "label": "medical supplies", "cat": "Medical", "itemHint": "suture", "aliases": [
        "sutures", "suture", "suture needle", "disinfectant", "alcohol wipes", "splint",
    ]},

    # --- 4. Weapons & Ammo ---
    {"id": "weapons", "label": "weapons", "cat": "Weapon", "aliases": [
        "weapon", "weapons", "arms", "armaments",
    ]},
    {"id": "melee", "label": "melee weapons", "cat": "Weapon", "tag": "WeaponMelee", "aliases": [
        "melee", "melee weapon", "melee weapons", "hand to hand", "close combat",
    ]},
    {"id": "firearms", "label": "firearms", "cat": "Weapon", "sub": "Ranged", "anyTag": ["WeaponRanged", "Firearm"], "aliases": [
        "gun", "guns", "firearm", "firearms", "ranged weapons", "sidearm",
    ]},
    {"id": "handguns", "label": "handguns", "cat": "Weapon", "sub": "Ranged", "tag": "FirearmHandgun", "aliases": [
        "pistol", "pistols", "handgun", "handguns", "revolver", "revolvers",
    ]},
    {"id": "rifles", "label": "rifles", "cat": "Weapon", "sub": "Ranged", "tag": "FirearmRifle", "aliases": [
        "rifle", "rifles", "hunting rifle", "carbine",
    ]},
    {"id": "shotgun", "label": "shotguns", "cat": "Weapon", "sub": "Ranged", "tag": "FirearmShotgun", "itemHint": "shotgun", "aliases": [
        "shotgun", "shotguns", "pump", "js2000", "double barrel",
    ]},
    {"id": "explosives", "label": "explosives", "cat": "Weapon", "tag": "Explosive", "aliases": [
        "explosive", "explosives", "molotov", "pipe bomb", "grenade",
    ]},
    {"id": "weapon_parts", "label": "weapon parts", "cat": "Weapon", "tag": "WeaponPart", "aliases": [
        "weapon parts", "gun parts", "gun attachments", "weapon mods", "scope", "choke tube",
    ]},
    {"id": "ammo", "label": "ammo", "cat": "Weapon", "sub": "Ammo", "tag": "Ammo", "aliases": [
        "ammo", "ammunition", "boxes of ammo", "bullets", "rounds", "cartridges", "mags",
    ]},
    {"id": "shells", "label": "shotgun shells", "cat": "Weapon", "sub": "Ammo", "tag": "Ammo", "itemHint": "shotgun shell", "aliases": [
        "shells", "shotgun shells", "boxes of shells", "12g", "12 gauge", "buckshot",
    ]},
    {"id": "ammo_9mm", "label": "9mm ammo", "cat": "Weapon", "sub": "Ammo", "tag": "Ammo", "itemHint": "9mm", "aliases": [
        "9mm", "9 mil", "9mil",
    ]},
    {"id": "ammo_45", "label": ".45 ammo", "cat": "Weapon", "sub": "Ammo", "tag": "Ammo", "itemHint": "45", "aliases": [
        "45", "45 auto", "45 acp", "38", "38 special", "44 magnum",
    ]},
    {"id": "ammo_rifle", "label": "rifle ammo", "cat": "Weapon", "sub": "Ammo", "tag": "Ammo", "itemHint": "556", "aliases": [
        "556", "223", "308", "rifle rounds", "rifle ammo",
    ]},
    {"id": "axe", "label": "axes", "cat": "Weapon", "tag": "WeaponAxe", "itemHint": "axe", "aliases": [
        "axe", "axes", "fire axe", "hatchet", "wood axe", "hand axe",
    ]},
    {"id": "crowbar", "label": "crowbar", "cat": "Weapon", "itemHint": "crowbar", "aliases": [
        "crowbar", "prybar", "pry bar",
    ]},
    {"id": "blades", "label": "blades", "cat": "Weapon", "anyTag": ["WeaponLongBlade", "WeaponSmallBlade"], "aliases": [
        "blade", "blades", "knife", "knives", "hunting knife", "machete", "katana", "cleaver",
    ]},
    {"id": "blunt", "label": "blunt weapons", "cat": "Weapon", "anyTag": ["WeaponBlunt", "WeaponSmallBlunt"], "aliases": [
        "blunt weapons", "baseball bat", "spiked bat", "club", "nightstick",
    ]},
    {"id": "spears", "label": "spears", "cat": "Weapon", "tag": "WeaponSpear", "aliases": [
        "spear", "spears",
    ]},

    # --- 5. Tools & Craft Disciplines ---
    {"id": "tools", "label": "tools", "cat": "Tool", "aliases": [
        "tool", "tools", "hand tools", "hardware tools", "wrench", "screwdriver", "saw", "hammer", "pliers",
    ]},
    {"id": "cooking", "label": "cooking gear", "cat": "Tool", "tag": "Cooking", "aliases": [
        "cooking", "cooking gear", "cooking supplies", "kitchenware", "pots and pans", "frying pan", "cooking pot", "utensils", "cutlery",
    ]},
    {"id": "carpentry", "label": "carpentry gear", "anyTag": ["ToolCarpentry", "MaterialCarpentry"], "aliases": [
        "carpentry", "carpentry tools", "carpentry supplies", "woodworking",
    ]},
    {"id": "mechanics", "label": "mechanics gear", "anyTag": ["ToolMechanics", "ResourceParts", "BuildingVehicle"], "aliases": [
        "mechanics", "mechanic tools", "car parts", "auto parts", "vehicle parts", "spare parts", "jack", "lug wrench",
    ]},
    {"id": "farming", "label": "farming supplies", "anyTag": ["ToolFarming", "ToolGardening", "Gardening", "GardeningSeed"], "aliases": [
        "farming", "farming tools", "farming supplies", "gardening", "gardening supplies", "seeds", "seed packets", "fertilizer", "trowel",
    ]},
    {"id": "fishing", "label": "fishing gear", "anyTag": ["ToolFishing", "MiscFishing"], "aliases": [
        "fishing", "fishing gear", "fishing tackle", "fishing rod", "tackle", "fishing line", "lures",
    ]},
    {"id": "tailoring", "label": "tailoring supplies", "anyTag": ["ToolTailoring", "MaterialTailoring", "ResourceFabric"], "aliases": [
        "tailoring", "tailoring supplies", "sewing", "sewing supplies", "sewing kit", "thread", "needle", "fabric", "cloth",
    ]},
    {"id": "blacksmith", "label": "metalworking gear", "anyTag": ["ToolBlacksmith", "ToolMasonry", "MaterialMetalworking"], "aliases": [
        "blacksmithing", "blacksmith tools", "metalworking", "masonry", "forge tools",
    ]},
    {"id": "sledgehammer", "label": "sledgehammer", "cat": "Tool", "itemHint": "sledgehammer", "aliases": [
        "sledge", "sledgehammer", "sledgie",
    ]},
    {"id": "welding", "label": "welding gear", "cat": "Tool", "tag": "ToolWelding", "itemHint": "torch", "aliases": [
        "welding", "welding gear", "blowtorch", "propane torch", "welding mask", "welding rods",
    ]},

    # --- 6. Resources & Crafting Materials ---
    {"id": "resources", "label": "materials", "cat": "Resource", "aliases": [
        "resource", "resources", "material", "materials", "crafting materials", "crafting supplies", "raw materials", "salvage",
    ]},
    {"id": "building_materials", "label": "building supplies", "anyTag": ["MaterialConstruction", "MaterialHardware", "MaterialWood", "MaterialCarpentry", "Building"], "aliases": [
        "building supplies", "building materials", "hardware", "nails", "boxes of nails", "screws", "planks", "lumber", "wood glue", "duct tape", "glue", "rope", "twine", "sheet metal",
    ]},

    # --- 7. Building, Furniture & Survival Camp ---
    {"id": "building", "label": "building gear", "cat": "Building", "aliases": [
        "building", "building gear", "furniture", "camp fixtures", "traps", "rain barrel",
    ]},
    {"id": "camping", "label": "survival gear", "anyTag": ["Theme.Survival", "BuildingSurvival"], "aliases": [
        "camping", "camping gear", "survival gear", "survival supplies", "tarp", "tent", "sleeping bag", "lighter", "matches",
    ]},

    # --- 8. Containers, Bags & Coolers ---
    {"id": "containers", "label": "containers", "cat": "Container", "aliases": [
        "container", "containers", "storage", "storage containers", "cases", "boxes",
    ]},
    {"id": "bags", "label": "bags", "cat": "Container", "sub": "Bag", "tag": "ContainerBag", "aliases": [
        "bag", "bags", "backpack", "backpacks", "pack", "rucksack", "alice pack", "duffel", "duffle", "satchel", "hiking bag", "fanny pack",
    ]},
    {"id": "coolers", "label": "coolers", "cat": "Container", "sub": "Cooler", "tag": "ContainerCooler", "aliases": [
        "cooler", "coolers", "icebox", "ice chest",
    ]},

    # --- 9. Clothing & Protection ---
    {"id": "clothing", "label": "clothing", "cat": "Clothing", "aliases": [
        "clothes", "clothing", "apparel", "outfits", "pants", "shirt", "gear",
    ]},
    {"id": "outerwear", "label": "outerwear", "cat": "Clothing", "tag": "ClothingOuterwear", "aliases": [
        "jacket", "jackets", "coat", "coats", "outerwear", "poncho", "leather jacket",
    ]},
    {"id": "footwear", "label": "footwear", "cat": "Clothing", "tag": "ClothingFootwear", "aliases": [
        "boots", "shoes", "footwear", "pairs of boots", "sneakers", "military boots",
    ]},
    {"id": "headgear", "label": "headgear", "cat": "Clothing", "tag": "ClothingHead", "aliases": [
        "hat", "hats", "headgear", "cap", "beanie", "balaclava",
    ]},
    {"id": "gloves", "label": "gloves", "cat": "Clothing", "tag": "ClothingHands", "aliases": [
        "gloves", "leather gloves", "work gloves",
    ]},
    {"id": "armor", "label": "armor", "cat": "Clothing", "anyTag": ["Protection.Armored", "ProtectiveGear"], "aliases": [
        "armor", "armour", "vest", "kevlar", "helmet", "bulletproof", "riot gear", "protective gear",
    ]},
    {"id": "winter", "label": "winter gear", "cat": "Clothing", "tag": "Theme.Winter", "aliases": [
        "winter", "winter gear", "winter coat", "parka", "scarf", "warm clothes",
    ]},

    # --- 10. Literature & Maps ---
    {"id": "literature", "label": "literature", "cat": "Literature", "aliases": [
        "literature", "reading material", "book", "books", "manual", "manuals",
    ]},
    {"id": "skill_books", "label": "skill books", "cat": "Literature", "tag": "SkillBook", "aliases": [
        "skill book", "skill books", "training books",
    ]},
    {"id": "magazines", "label": "magazines", "cat": "Literature", "anyTag": ["LiteratureMagazine", "LiteratureRecipe"], "aliases": [
        "magazine", "magazines", "recipe mag", "recipe magazine", "comic", "comics", "newspaper",
    ]},
    {"id": "maps", "label": "maps", "cat": "Literature", "tag": "LiteratureMap", "aliases": [
        "map", "maps", "road map", "annotated map",
    ]},
    {"id": "gen_mag", "label": "generator magazine", "cat": "Literature", "itemHint": "generator", "aliases": [
        "gen mag", "generator mag", "generator magazine", "how to use generators",
    ]},

    # --- 11. Electronics, Lights & Comms ---
    {"id": "electronics", "label": "electronics", "cat": "Electronics", "anyTag": ["Electronics", "Theme.Power"], "aliases": [
        "electronics", "electronic", "electrical parts", "battery", "batteries", "car battery", "generator", "scrap electronics", "wire",
    ]},
    {"id": "flashlights", "label": "flashlights", "cat": "Electronics", "anyTag": ["ElectronicsFlashlight", "ElectronicsLight"], "aliases": [
        "flashlight", "flashlights", "torch", "lantern", "lights",
    ]},
    {"id": "comms", "label": "radios", "anyTag": ["Theme.Communication", "ElectronicsRadio", "ElectronicsCommunicator"], "aliases": [
        "walkie", "walkie talkie", "radio", "radios", "ham radio", "transceiver",
    ]},

    # --- 12. Misc, Household & Quirks ---
    {"id": "misc", "label": "misc gear", "cat": "Misc", "aliases": [
        "misc", "miscellaneous", "household", "household items", "household stuff", "trinkets", "junk", "odds and ends", "plushies", "entertainment",
    ]},
    {"id": "cigarettes", "label": "cigarettes", "anyTag": ["Theme.Smoking", "Smoking"], "aliases": [
        "smokes", "cigarettes", "cigs", "cig", "tobacco", "pack of smokes", "packs of smokes",
    ]},
]

ERA_BLOCKLIST = {
    "smartphone", "iphone", "android", "wifi", "bluetooth", "gps", "crypto", "bitcoin", "tiktok", "usb",
}


def is_ascii(s: str) -> bool:
    return all(32 <= ord(ch) <= 126 for ch in s)


def lua_escape(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\r", "").replace("\n", "\\n")


def load_marketsense_validation_sets() -> tuple[set[str], set[str]]:
    cats: set[str] = set()
    tags: set[str] = set()
    if MS_ROOTS_PATH.is_file():
        src = MS_ROOTS_PATH.read_text(encoding="utf-8")
        for m in re.finditer(r'=\s*"([A-Za-z0-9_.]+)"', src):
            cats.add(m.group(1))
        for m in re.finditer(r'([A-Za-z0-9_]+)\s*=\s*"', src):
            tags.add(m.group(1))
    if MS_PARENTS_PATH.is_file():
        src = MS_PARENTS_PATH.read_text(encoding="utf-8")
        for m in re.finditer(r'([A-Za-z0-9_]+)\s*=\s*\{', src):
            tags.add(m.group(1))
        for m in re.finditer(r'"([A-Za-z0-9_.]+)"', src):
            tags.add(m.group(1))
    if MS_THEMES_PATH.is_file():
        src = MS_THEMES_PATH.read_text(encoding="utf-8")
        for m in re.finditer(r'\["(Theme\.[A-Za-z0-9_]+)"\]\s*=\s*true', src):
            tags.add(m.group(1))
    tags.update({"Protection.Armored"})
    return cats, tags


def build_slots_doc() -> dict[str, Any]:
    ms_cats, ms_tags = load_marketsense_validation_sets()
    entries: list[dict[str, Any]] = []
    seen_ids: set[str] = set()
    seen_aliases: dict[str, str] = {}

    for raw in sorted(CURATED_SLOTS, key=lambda r: str(r["id"])):
        sid = str(raw["id"]).strip().lower()
        if not sid or sid in seen_ids or not is_ascii(sid):
            raise ValueError(f"invalid or duplicate slot id: {sid!r}")
        seen_ids.add(sid)

        cat = raw.get("cat")
        sub = raw.get("sub")
        tag = raw.get("tag")
        any_tag = raw.get("anyTag")
        if cat and ms_cats and cat not in ms_cats:
            raise ValueError(f"slot {sid}: unknown MarketSense category {cat!r}")
        if tag and ms_tags and tag not in ms_tags:
            raise ValueError(f"slot {sid}: unknown MarketSense tag {tag!r}")
        if any_tag:
            for t in any_tag:
                if ms_tags and t not in ms_tags:
                    raise ValueError(f"slot {sid}: unknown MarketSense anyTag {t!r}")

        clean_aliases: list[str] = []
        for a in raw.get("aliases", []):
            na = re.sub(r"\s+", " ", str(a).strip().lower())
            if not na:
                continue
            if not is_ascii(na):
                raise ValueError(f"slot {sid}: non-ASCII alias {na!r}")
            for tok in re.findall(r"[a-z0-9]+", na):
                if tok in ERA_BLOCKLIST:
                    raise ValueError(f"slot {sid}: era leak {tok!r} in alias {na!r}")
            if na in seen_aliases and seen_aliases[na] != sid:
                raise ValueError(f"alias collision {na!r} between {seen_aliases[na]!r} and {sid!r}")
            seen_aliases[na] = sid
            clean_aliases.append(na)
        clean_aliases = sorted(set(clean_aliases))
        if not clean_aliases:
            raise ValueError(f"slot {sid}: empty aliases")

        entry: dict[str, Any] = {
            "id": sid,
            "label": str(raw["label"]).strip(),
            "aliases": clean_aliases,
        }
        if cat:
            entry["cat"] = str(cat)
        if sub:
            entry["sub"] = str(sub)
        if tag:
            entry["tag"] = str(tag)
        if any_tag:
            entry["anyTag"] = [str(t) for t in any_tag]
        if raw.get("fluid"):
            entry["fluid"] = str(raw["fluid"])
        if raw.get("itemHint"):
            entry["itemHint"] = str(raw["itemHint"])
        if raw.get("urgent"):
            entry["urgent"] = str(raw["urgent"])
        if raw.get("perishable") is True:
            entry["perishable"] = True
        entries.append(entry)

    return {
        "schemaVersion": 2,
        "domain": "trade_commerce_slots",
        "lang": "EN",
        "owner": "PsychopatzCore",
        "source": "curated_knox_1993_pz_shorthand + MarketSense 12-root taxonomy (MIT)",
        "slots": entries,
    }


def render_slots_lua(doc: dict[str, Any]) -> str:
    slots = doc.get("slots", [])

    lines = [
        "-- Auto-generated by tools/distill_pz_item_aliases.py (and verified by compile_lexicon.py).",
        "-- Lean (<20KB) 1993 Knox Country PZ shorthand + all 12 MarketSense root categories",
        "-- & subcategories. Longest-phrase-first lookup; Kahlua2-safe Lua 5.1 pure data.",
        "",
        'local PC_Util = require "PsychopatzCore/Collections/PC_Util"',
        "",
        "local SLOTS = {",
    ]
    for s in slots:
        parts = [f'id = "{lua_escape(s["id"])}"', f'label = "{lua_escape(s["label"])}"']
        if s.get("cat"):
            parts.append(f'cat = "{lua_escape(s["cat"])}"')
        if s.get("sub"):
            parts.append(f'sub = "{lua_escape(s["sub"])}"')
        if s.get("tag"):
            parts.append(f'tag = "{lua_escape(s["tag"])}"')
        if s.get("anyTag"):
            t_lua = ", ".join(f'"{lua_escape(t)}"' for t in s["anyTag"])
            parts.append(f"anyTag = {{ {t_lua} }}")
        if s.get("fluid"):
            parts.append(f'fluid = "{lua_escape(s["fluid"])}"')
        if s.get("itemHint"):
            parts.append(f'itemHint = "{lua_escape(s["itemHint"])}"')
        if s.get("urgent"):
            parts.append(f'urgent = "{lua_escape(s["urgent"])}"')
        if s.get("perishable") is True:
            parts.append("perishable = true")
        a_lua = ", ".join(f'"{lua_escape(a)}"' for a in s["aliases"])
        parts.append(f"aliases = {{ {a_lua} }}")
        lines.append("    { " + ", ".join(parts) + " },")

    lines.extend([
        "}",
        "",
        "local BY_ALIAS = {}",
        "local PHRASES = {}",
        "local ALL_ALIASES = {}",
        "for i = 1, #SLOTS do",
        "    local slot = SLOTS[i]",
        "    local al = slot.aliases",
        "    for j = 1, #al do",
        "        local a = al[j]",
        "        BY_ALIAS[a] = slot",
        "        ALL_ALIASES[#ALL_ALIASES + 1] = a",
        '        if string.find(a, " ", 1, true) ~= nil then',
        "            PHRASES[#PHRASES + 1] = a",
        "        end",
        "    end",
        "end",
        "local function comparePhraseLenDesc(a, b)",
        "    if #a ~= #b then return #a > #b end",
        "    return a < b",
        "end",
        "PC_Util.sort(PHRASES, comparePhraseLenDesc)",
        "",
        "local M = {",
        "    VERSION = 2,",
        "    SLOTS = SLOTS,",
        "    BY_ALIAS = BY_ALIAS,",
        "    PHRASES = PHRASES,",
        "    ALL_ALIASES = ALL_ALIASES,",
        "}",
        "",
        "function M.LookupPhrase(lowerText)",
        '    if type(lowerText) ~= "string" or lowerText == "" then return nil, nil end',
        '    local padded = " " .. lowerText .. " "',
        "    for i = 1, #PHRASES do",
        "        local p = PHRASES[i]",
        '        if string.find(padded, " " .. p .. " ", 1, true) ~= nil then',
        "            return BY_ALIAS[p], p",
        "        end",
        "    end",
        "    return nil, nil",
        "end",
        "",
        "function M.LookupWords(words, lowerText)",
        "    local phSlot, phHit = M.LookupPhrase(lowerText)",
        "    if phSlot then return phSlot, phHit end",
        '    if type(words) == "table" then',
        "        -- Prefer more specific (tagged/subcategorized) slot when multiple words match",
        "        local bestSlot, bestHit, bestRank = nil, nil, -1",
        "        for i = 1, #words do",
        '            local w = string.lower(tostring(words[i] or ""))',
        "            local hit = BY_ALIAS[w]",
        "            local matched = w",
        '            if not hit and #w > 3 and string.sub(w, -1) == "s" then',
        '                local sing = string.sub(w, 1, -2)',
        "                if BY_ALIAS[sing] then hit, matched = BY_ALIAS[sing], sing end",
        "            end",
        "            if hit then",
        "                local rank = (hit.itemHint and 4 or 0) + ((hit.tag or hit.anyTag) and 3 or 0) + (hit.sub and 2 or 0) + 1",
        "                if rank > bestRank then",
        "                    bestSlot, bestHit, bestRank = hit, matched, rank",
        "                end",
        "            end",
        "        end",
        "        if bestSlot then return bestSlot, bestHit end",
        "    end",
        "    return nil, nil",
        "end",
        "",
        "return M",
        "",
    ])
    rendered = "\n".join(lines)
    if len(rendered.encode("utf-8")) >= MAX_COMPILED_BYTES:
        raise ValueError(
            f"TradeCommerceSlots_EN.lua exceeded {MAX_COMPILED_BYTES} bytes: {len(rendered.encode('utf-8'))} bytes"
        )
    if not all(ch == "\n" or ch == "\t" or 32 <= ord(ch) <= 126 for ch in rendered):
        raise ValueError("TradeCommerceSlots_EN.lua contains non-ASCII characters")
    return rendered


def compile_from_json(json_path: Path, lua_path: Path, check_only: bool) -> tuple[bool, str]:
    if not json_path.is_file():
        return False, f"missing slot source: {json_path}"
    doc = json.loads(json_path.read_text(encoding="utf-8"))
    rendered = render_slots_lua(doc)
    size_b = len(rendered.encode("utf-8"))
    n_slots = len(doc.get("slots", []))
    n_aliases = sum(len(s.get("aliases", [])) for s in doc.get("slots", []))
    if check_only:
        if not lua_path.is_file() or lua_path.read_text(encoding="utf-8") != rendered:
            return False, f"out-of-date compiled slot lexicon: {lua_path}"
        return True, f"OK (checked {lua_path.name}, {n_slots} slots, {n_aliases} aliases, {size_b}B)"
    lua_path.parent.mkdir(parents=True, exist_ok=True)
    lua_path.write_text(rendered, encoding="utf-8")
    return True, f"WROTE {lua_path.name} ({n_slots} slots, {n_aliases} aliases, {size_b}B)"


def main() -> int:
    ap = argparse.ArgumentParser(description="Distill PZ 1993 commerce shorthand slots to JSON + Lua.")
    ap.add_argument("--check", action="store_true", help="verify JSON and compiled Lua are byte-identical without writing")
    args = ap.parse_args()

    doc = build_slots_doc()
    json_src = json.dumps(doc, indent=2, ensure_ascii=True) + "\n"
    lua_src = render_slots_lua(doc)
    size_b = len(lua_src.encode("utf-8"))
    n_slots = len(doc["slots"])
    n_aliases = sum(len(s["aliases"]) for s in doc["slots"])

    if args.check:
        if not SLOTS_JSON_PATH.is_file() or SLOTS_JSON_PATH.read_text(encoding="utf-8") != json_src:
            print(f"FAIL: out-of-date {SLOTS_JSON_PATH}", file=sys.stderr)
            return 1
        if not SLOTS_LUA_PATH.is_file() or SLOTS_LUA_PATH.read_text(encoding="utf-8") != lua_src:
            print(f"FAIL: out-of-date {SLOTS_LUA_PATH}", file=sys.stderr)
            return 1
        print(f"OK (checked TradeCommerceSlots_EN.lua: {n_slots} slots, {n_aliases} aliases, {size_b}B)")
        return 0

    SLOTS_JSON_PATH.parent.mkdir(parents=True, exist_ok=True)
    SLOTS_JSON_PATH.write_text(json_src, encoding="utf-8")
    SLOTS_LUA_PATH.parent.mkdir(parents=True, exist_ok=True)
    SLOTS_LUA_PATH.write_text(lua_src, encoding="utf-8")
    print(f"WROTE {SLOTS_JSON_PATH.name} + {SLOTS_LUA_PATH.name} ({n_slots} slots, {n_aliases} aliases, {size_b}B)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
