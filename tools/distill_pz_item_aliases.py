#!/usr/bin/env python3
"""Deterministic offline distiller for 1993 Knox Country PZ item shorthand & category slots.

Generates:
  1. tools/nlp_datasets/slots/trade_commerce_slots_en.json
  2. Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/Definitions/Lexicons/TradeCommerceSlots_EN.lua

Maps colloquial 1993 Project Zomboid player shorthand ("sledge", "gen mag", "12g",
"buckshot", "9mm", "ripped sheets", "gas can", "smokes", "bourbon", "canned beans",
"nails", "crowbar", "tarp", "propane", etc.) onto canonical MarketSense cat:/sub:/tag:
selectors and Build 42 fluid IDs. Validates selectors against MarketSense taxonomy
when available, enforces pure ASCII, 1993 Knox Country era hygiene, 0 alias collisions,
and a lean < 10 KB compiled Lua budget.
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

MAX_COMPILED_BYTES = 10240

# Curated 1993 Knox Country PZ shorthand & category slot map (MIT/CC-BY-4.0/vanilla PZ taxonomy).
# Each row defines canonical selector(s) + player shorthand aliases.
CURATED_SLOTS: list[dict[str, Any]] = [
    # Food & rations
    {"id": "food", "label": "food", "cat": "Food", "aliases": ["food", "eat", "rations", "groceries", "snacks", "grub", "provisions"]},
    {"id": "food_urgent", "label": "food", "cat": "Food", "urgent": "food", "aliases": ["hungry", "starving", "famished"]},
    {"id": "canned_food", "label": "canned food", "cat": "Food", "tag": "FoodNonPerishable", "aliases": ["canned", "canned food", "canned goods", "canned beans", "tinned food", "tins", "cans", "mre", "nonperishable"]},
    {"id": "seafood", "label": "seafood", "cat": "Food", "perishable": True, "aliases": ["seafood", "fish", "fishes", "cod", "salmon", "trout", "bass", "pike", "catfish"]},
    {"id": "meat", "label": "meat", "cat": "Food", "perishable": True, "aliases": ["meat", "steak", "pork", "beef", "venison", "chicken", "bacon", "ham"]},
    {"id": "produce", "label": "fresh produce", "cat": "Food", "perishable": True, "aliases": ["produce", "fresh produce", "vegetables", "veggies", "fruit", "fruits", "berries"]},
    {"id": "coffee", "label": "coffee", "cat": "Food", "itemHint": "coffee", "aliases": ["coffee", "tea", "teabag"]},
    {"id": "candy", "label": "candy", "cat": "Food", "itemHint": "candy", "aliases": ["candy", "chocolate", "sweets", "candy bar"]},
    # Drinks & Build 42 fluids
    {"id": "drinks", "label": "drinks", "cat": "Liquid", "aliases": ["drinks", "beverage", "beverages", "soda", "pop"]},
    {"id": "water", "label": "water", "cat": "Liquid", "tag": "LiquidWater", "fluid": "Water", "aliases": ["water", "clean water", "drinking water", "canteen", "water bottle"]},
    {"id": "water_urgent", "label": "water", "cat": "Liquid", "tag": "LiquidWater", "fluid": "Water", "urgent": "water", "aliases": ["thirsty", "parched", "dehydrated"]},
    {"id": "alcohol", "label": "alcohol", "tag": "Theme.Alcohol", "fluid": "Whiskey", "aliases": ["alcohol", "booze", "liquor", "bourbon", "whiskey", "whisky", "beer", "wine"]},
    {"id": "bleach", "label": "bleach", "cat": "Liquid", "fluid": "Bleach", "itemHint": "bleach", "aliases": ["bleach", "disinfectant bleach"]},
    {"id": "fuel", "label": "fuel", "tag": "Theme.Fuel", "fluid": "Petrol", "aliases": ["fuel", "gas", "gasoline", "petrol", "diesel", "gas can", "jerrycan", "jerry can"]},
    {"id": "propane", "label": "propane", "tag": "Theme.Fuel", "itemHint": "propane", "aliases": ["propane", "propane tank", "torch fuel"]},
    # Medical
    {"id": "medical", "label": "medical supplies", "cat": "Medical", "aliases": ["meds", "medical", "medicine", "firstaid", "first aid", "medkit", "trauma kit"]},
    {"id": "medical_urgent", "label": "bandages", "cat": "Medical", "urgent": "medical", "aliases": ["bleeding", "injured", "hurt", "wounded", "bitten"]},
    {"id": "bandages", "label": "bandages", "cat": "Medical", "itemHint": "bandage", "aliases": ["bandage", "bandages", "gauze", "ripped sheets", "rags", "adhesive bandage"]},
    {"id": "antibiotics", "label": "antibiotics", "cat": "Medical", "itemHint": "antibiotics", "aliases": ["antibiotics", "antibiotic", "pills"]},
    {"id": "painkillers", "label": "painkillers", "cat": "Medical", "itemHint": "painkiller", "aliases": ["painkillers", "painkiller", "beta blockers", "betablockers", "vitamins", "antidepressants"]},
    {"id": "sutures", "label": "medical supplies", "cat": "Medical", "itemHint": "suture", "aliases": ["sutures", "suture", "suture needle", "disinfectant", "alcohol wipes", "splint"]},
    # Weapons & Ammo
    {"id": "weapons", "label": "weapons", "cat": "Weapon", "aliases": ["weapon", "weapons", "melee", "blade", "blades"]},
    {"id": "firearms", "label": "firearms", "cat": "Weapon", "sub": "Ranged", "aliases": ["gun", "guns", "firearm", "firearms", "rifle", "rifles", "pistol", "pistols", "revolver", "sidearm"]},
    {"id": "shotgun", "label": "shotguns", "cat": "Weapon", "sub": "Ranged", "itemHint": "shotgun", "aliases": ["shotgun", "shotguns", "pump", "js2000", "double barrel"]},
    {"id": "ammo", "label": "ammo", "cat": "Weapon", "sub": "Ammo", "aliases": ["ammo", "ammunition", "bullets", "rounds", "cartridges", "mags"]},
    {"id": "shells", "label": "shotgun shells", "cat": "Weapon", "sub": "Ammo", "itemHint": "shotgun shell", "aliases": ["shells", "shotgun shells", "12g", "12 gauge", "buckshot"]},
    {"id": "ammo_9mm", "label": "9mm ammo", "cat": "Weapon", "sub": "Ammo", "itemHint": "9mm", "aliases": ["9mm", "9 mil", "9mil"]},
    {"id": "ammo_45", "label": ".45 ammo", "cat": "Weapon", "sub": "Ammo", "itemHint": "45", "aliases": ["45", "45 auto", "45 acp", "38", "38 special", "44 magnum"]},
    {"id": "ammo_rifle", "label": "rifle ammo", "cat": "Weapon", "sub": "Ammo", "itemHint": "556", "aliases": ["556", "223", "308", "rifle rounds", "rifle ammo"]},
    {"id": "axe", "label": "axes", "cat": "Weapon", "itemHint": "axe", "aliases": ["axe", "axes", "fire axe", "hatchet", "wood axe", "hand axe"]},
    {"id": "crowbar", "label": "crowbar", "cat": "Weapon", "itemHint": "crowbar", "aliases": ["crowbar", "prybar", "pry bar"]},
    {"id": "blade_heavy", "label": "blades", "cat": "Weapon", "itemHint": "machete", "aliases": ["machete", "katana", "hunting knife", "baseball bat", "spiked bat"]},
    # Tools, Building & Survival
    {"id": "tools", "label": "tools", "cat": "Tool", "aliases": ["tool", "tools", "hardware", "wrench", "screwdriver", "saw", "hammer", "pliers"]},
    {"id": "sledgehammer", "label": "sledgehammer", "cat": "Tool", "itemHint": "sledgehammer", "aliases": ["sledge", "sledgehammer", "sledgie"]},
    {"id": "welding", "label": "welding gear", "cat": "Tool", "itemHint": "torch", "aliases": ["blowtorch", "propane torch", "welding mask", "welding rods"]},
    {"id": "building", "label": "building supplies", "cat": "Resource", "aliases": ["building", "building supplies", "nails", "screws", "planks", "lumber", "wood glue", "duct tape", "glue", "rope", "twine", "sheet metal"]},
    {"id": "camping", "label": "survival gear", "tag": "Theme.Survival", "aliases": ["tarp", "tent", "sleeping bag", "flashlight", "torch", "lighter", "matches", "fishing rod", "seeds"]},
    # Containers & Bags
    {"id": "bags", "label": "bags", "cat": "Container", "sub": "Bag", "aliases": ["bag", "bags", "backpack", "backpacks", "pack", "rucksack", "alice pack", "duffel", "duffle", "satchel", "hiking bag"]},
    {"id": "coolers", "label": "coolers", "cat": "Container", "sub": "Cooler", "aliases": ["cooler", "coolers", "icebox", "ice chest"]},
    # Clothing & Protection
    {"id": "clothing", "label": "clothing", "cat": "Clothing", "aliases": ["clothes", "clothing", "jacket", "coat", "boots", "gloves", "pants", "shirt", "gear"]},
    {"id": "armor", "label": "armor", "cat": "Clothing", "tag": "Protection.Armored", "aliases": ["armor", "armour", "vest", "kevlar", "helmet", "bulletproof", "riot gear"]},
    {"id": "winter", "label": "winter gear", "cat": "Clothing", "tag": "Theme.Winter", "aliases": ["winter", "winter gear", "winter coat", "parka", "scarf", "warm clothes"]},
    # Literature & Magazines
    {"id": "books", "label": "books", "cat": "Literature", "aliases": ["book", "books", "skill book", "skill books", "manual"]},
    {"id": "magazines", "label": "magazines", "cat": "Literature", "aliases": ["magazine", "magazines", "recipe mag", "recipe magazine"]},
    {"id": "gen_mag", "label": "generator magazine", "cat": "Literature", "itemHint": "generator", "aliases": ["gen mag", "generator mag", "generator magazine", "how to use generators"]},
    # Power, Electronics & Comms
    {"id": "electronics", "label": "electronics", "tag": "Theme.Power", "aliases": ["electronics", "electronic", "battery", "batteries", "car battery", "generator", "scrap electronics", "wire"]},
    {"id": "comms", "label": "radios", "tag": "Theme.Communication", "aliases": ["walkie", "walkie talkie", "radio", "ham radio", "transceiver"]},
    # Quirks / Smokes
    {"id": "cigarettes", "label": "cigarettes", "tag": "Theme.Smoking", "aliases": ["smokes", "cigarettes", "cigs", "cig", "tobacco", "pack of smokes"]},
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
    if MS_THEMES_PATH.is_file():
        src = MS_THEMES_PATH.read_text(encoding="utf-8")
        for m in re.finditer(r'\["(Theme\.[A-Za-z0-9_]+)"\]\s*=\s*true', src):
            tags.add(m.group(1))
    # Known MarketSense facet tags from MS_filter_Facets / MS_filter_Rarity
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
        if cat and ms_cats and cat not in ms_cats:
            raise ValueError(f"slot {sid}: unknown MarketSense category {cat!r}")
        if tag and ms_tags and tag not in ms_tags:
            raise ValueError(f"slot {sid}: unknown MarketSense tag {tag!r}")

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
        "schemaVersion": 1,
        "domain": "trade_commerce_slots",
        "lang": "EN",
        "owner": "PsychopatzCore",
        "source": "curated_knox_1993_pz_shorthand + MarketSense taxonomy (MIT)",
        "slots": entries,
    }


def render_slots_lua(doc: dict[str, Any]) -> str:
    slots = doc.get("slots", [])
    lines = [
        "-- Auto-generated by tools/distill_pz_item_aliases.py (and verified by compile_lexicon.py).",
        "-- Lean (<10KB) 1993 Knox Country PZ shorthand -> MarketSense selector slot table.",
        "-- Kahlua2-safe Lua 5.1; pure data, zero runtime closures.",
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
        "",
        "local M = {",
        "    VERSION = 1,",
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
        "        for i = 1, #words do",
        '            local w = string.lower(tostring(words[i] or ""))',
        "            local hit = BY_ALIAS[w]",
        "            if hit then return hit, w end",
        '            if #w > 3 and string.sub(w, -1) == "s" then',
        "                local sing = string.sub(w, 1, -2)",
        "                if BY_ALIAS[sing] then return BY_ALIAS[sing], sing end",
        "            end",
        "        end",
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
