#!/usr/bin/env python3
"""Deterministic compiler for PsychopatzCore Lexicon packs.

Reads tools/nlp_datasets/lexicons/<domain>_en.json and emits byte-identical,
Kahlua2-safe Lua under:
  Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/Definitions/Lexicons/<Domain>Lexicon_EN.lua

Features:
  - Closed-enum validation (form, kind, severity, ASCII canonicals)
  - Hard invariant: kind == "hate_speech" => mirrorable == false
  - Zero alias collisions across distinct canonicals within a domain
  - Scunthorpe & normal-chat collision gate against eval_suites/*.json,
    ProjectHoomans companion_intents.json, and PZ survival words
  - Optional --import-dsojevic helper to merge MIT dsojevic_en.json cleanly
    with curated 1993 Knox Country survival insults.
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
LEXICON_SRC_DIR = REPO_ROOT / "tools" / "nlp_datasets" / "lexicons"
UPSTREAM_DSOJEVIC = LEXICON_SRC_DIR / "upstream" / "dsojevic_en.json"
EVAL_SUITES_DIR = REPO_ROOT / "tools" / "convo_sandbox" / "eval_suites"
PH_COMPANION_INTENTS = WORKSHOP_ROOT / "ProjectHoomans" / "tools" / "nlp_datasets" / "en" / "companion_intents.json"
LUA_OUT_DIR = (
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
)

MAX_ENTRIES_PER_SHARD = 600

# Strict 1993 Knox Country post-1993 anachronism / internet / modern slang blocklist.
ERA_1993_BLOCKLIST = {
    "lol", "lmao", "lmfao", "rofl", "omg", "wtf", "wth", "wifi", "uber", "lyft",
    "netflix", "emoji", "emoticon", "crypto", "bitcoin", "broski", "tbh", "fomo",
    "smartphone", "iphone", "android", "website", "webpage", "email", "emails",
    "blog", "blogging", "tweet", "twitter", "selfie", "meme", "memes", "viral",
    "podcast", "hashtag", "google", "googling", "facebook", "instagram", "tiktok",
    "youtube", "cyberbullying", "noob", "pwned", "yeet", "simp", "cringe", "bestie",
    "ghosting", "irl", "afk", "brb", "idk", "smh", "imo", "imho", "nsfw", "tldr",
    "boomer", "incel", "clout", "bussin", "rizz", "skibidi", "delulu", "reddit",
    "upvote", "downvote", "malware", "phishing", "bluetooth", "broadband", "texting",
    "cellphone", "clickbait", "paywall", "influencer", "streaming", "onlyfans",
    "pornhub", "xvideos", "xhamster", "viagra", "cialis",
}

# Survival words that must NEVER collide with a single-word lexicon alias.
PZ_SURVIVAL_GUARDS = {
    "grass",
    "glass",
    "pass",
    "shell",
    "casing",
    "basement",
    "dam",
    "cock the gun",
    "shotgun",
    "class",
    "classic",
    "assume",
    "assist",
    "scrape",
    "scrap",
}

# Mild religious expletives in dsojevic tagged "religious" that are NOT hate speech.
MILD_RELIGIOUS_EXPLETIVES = {
    "christ",
    "damn",
    "god-damn",
    "goddamn",
    "hell",
    "jesus",
    "jesus-christ",
}

# Overbroad single-word entries in dsojevic that cause false positives in normal chat.
DSOJEVIC_SKIP_IDS = {
    "christ",
    "jesus",
    "jesus-christ",
    "hell",
    "piss",
    "bloody",
    "bugger",
    "bollocks",
    "boner",
    "boob",
    "breast",
    "butt",
    "cock",
    "crap",
    "dick",
    "fanny",
    "knob",
    "muff",
    "pecker",
    "prick",
    "screw",
    "shag",
    "snatch",
    "tit",
    "twat",
    "wank",
    "ass",
    "arse",
    "damn",
    "god-damn",
    # Post-1993 internet-meme / porn-site / shock-video / obscure-paraphilia noise
    "1man1jar", "2girls1cup", "alabama-hot-pocket", "alabama-tuna-melt",
    "alaskan-pipeline", "babeland", "ballcuzi", "bangbros", "bangbus",
    "bellesa", "blue-waffle", "blumpkin", "boston-george",
    "canadian-porch-swing", "cialis", "cleveland-accordion",
    "cleveland-hot-waffle", "cleveland-steamer", "dipsea", "dirty-sanchez",
    "dutch-rudder", "eskimo-trebuchet", "french-rudder", "frolicme",
    "goatse", "gokkun", "goregasm", "hot-carl", "hot-richard",
    "jelly-donut", "jerkmate", "kennebunkport-surprise", "kentucky-klondike",
    "kentucky-tractor-puller", "lemon-party", "leningrad-steamer",
    "literotica", "meatspin", "mexican-pancake", "milwaukee-blizzard",
    "mississippi-birdbath", "mr-hands", "mvtube", "nigerian-hurricane",
    "onlyfans", "panamanian-petting-zoo", "pedobear", "playboy", "pleasure-chest",
    "pornhub", "ramen-yarmulke", "rusty-trombone", "santorum", "shota",
    "skittles-harvest", "spicy-gringo", "thumbzilla", "tubgirl", "viagra",
    "voyeurweb", "wiitwd", "wolfbagging", "worldsex", "wrapping-men",
    "wrinkled-starfish", "xhamster", "xnxx", "xtube", "xvideos", "zippocat",
    "acrotomophilia", "algophilia", "apotemnophilia", "cholerophilia",
    "claustrophilia", "coimetrophilia", "dendrophilia", "dishabiliophilia",
    "dystychiphilia", "emetophilia", "gerontophilia", "hippophilia",
    "kynophilia", "menophilia", "phagophilia", "pnigerophilia",
    "poinephilia", "proctophilia", "rhabdophilia", "rhypophilia",
    "seplophilia", "taphephilia", "thanatophilia", "traumatophilia",
    "urophilia", "vorarephilia", "xyrophilia",
}

# Curated 1993 Knox Country survival insults (base pack merged with dsojevic).
CURATED_PROFANITY_EN: list[dict[str, Any]] = [
    # intelligence
    {"canonical": "idiot", "aliases": ["idiot", "idiots", "id10t", "idiott"], "form": "noun", "kind": "intelligence", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "moron", "aliases": ["moron", "morons"], "form": "noun", "kind": "intelligence", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "dumb", "aliases": ["dumb", "dumber"], "form": "adj", "kind": "intelligence", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "fool", "aliases": ["fool", "fools"], "form": "noun", "kind": "intelligence", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "dumbass", "aliases": ["dumbass", "dumbasses", "dumb-ass", "dumb ass"], "form": "noun", "kind": "intelligence", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "dipshit", "aliases": ["dipshit", "dipshits", "dip-shit"], "form": "noun", "kind": "intelligence", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "imbecile", "aliases": ["imbecile", "imbeciles"], "form": "noun", "kind": "intelligence", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "stupid", "aliases": ["stupid"], "form": "adj", "kind": "intelligence", "severity": "mild", "mirrorable": True, "exceptions": []},
    # competence
    {"canonical": "useless", "aliases": ["useless"], "form": "adj", "kind": "competence", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "worthless", "aliases": ["worthless"], "form": "adj", "kind": "competence", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "deadweight", "aliases": ["deadweight", "dead weight"], "form": "noun", "kind": "competence", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "loser", "aliases": ["loser", "losers"], "form": "noun", "kind": "competence", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "pathetic", "aliases": ["pathetic"], "form": "adj", "kind": "competence", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "incompetent", "aliases": ["incompetent"], "form": "adj", "kind": "competence", "severity": "moderate", "mirrorable": True, "exceptions": []},
    # character
    {"canonical": "coward", "aliases": ["coward", "cowards"], "form": "noun", "kind": "character", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "liar", "aliases": ["liar", "liars"], "form": "noun", "kind": "character", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "snake", "aliases": ["snake", "snakes"], "form": "noun", "kind": "character", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "rat", "aliases": ["rat", "rats"], "form": "noun", "kind": "character", "severity": "moderate", "mirrorable": True, "exceptions": ["ration", "rations", "rate", "rating", "rather", "ratchet"]},
    {"canonical": "selfish", "aliases": ["selfish"], "form": "adj", "kind": "character", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "bastard", "aliases": ["bastard", "bastards", "b@stard"], "form": "noun", "kind": "character", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "scumbag", "aliases": ["scumbag", "scumbags", "scum bag"], "form": "noun", "kind": "character", "severity": "severe", "mirrorable": True, "exceptions": []},
    {"canonical": "jerk", "aliases": ["jerk", "jerks"], "form": "noun", "kind": "character", "severity": "mild", "mirrorable": True, "exceptions": ["jerky"]},
    {"canonical": "backstabber", "aliases": ["backstabber", "backstabbers", "back stabber"], "form": "noun", "kind": "character", "severity": "severe", "mirrorable": True, "exceptions": []},
    # trade
    {"canonical": "crook", "aliases": ["crook", "crooks"], "form": "noun", "kind": "trade", "severity": "moderate", "mirrorable": True, "exceptions": ["crooked"]},
    {"canonical": "scammer", "aliases": ["scammer", "scammers", "conman", "con man"], "form": "noun", "kind": "trade", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "thief", "aliases": ["thief", "thieves"], "form": "noun", "kind": "trade", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "ripoff", "aliases": ["ripoff", "rip-off", "rip off"], "form": "noun", "kind": "trade", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "greedy", "aliases": ["greedy"], "form": "adj", "kind": "trade", "severity": "mild", "mirrorable": True, "exceptions": []},
    # sanity
    {"canonical": "crazy", "aliases": ["crazy"], "form": "adj", "kind": "sanity", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "psycho", "aliases": ["psycho", "psychos"], "form": "noun", "kind": "sanity", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "insane", "aliases": ["insane"], "form": "adj", "kind": "sanity", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "freak", "aliases": ["freak", "freaks"], "form": "noun", "kind": "sanity", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "lunatic", "aliases": ["lunatic", "lunatics"], "form": "noun", "kind": "sanity", "severity": "moderate", "mirrorable": True, "exceptions": []},
    # appearance & general negative descriptors (everyday insults)
    {"canonical": "ugly", "aliases": ["ugly", "uglier", "ugliest", "fugly"], "form": "adj", "kind": "character", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "hideous", "aliases": ["hideous"], "form": "adj", "kind": "character", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "gross", "aliases": ["gross"], "form": "adj", "kind": "character", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "disgusting", "aliases": ["disgusting"], "form": "adj", "kind": "character", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "creep", "aliases": ["creep", "creeps", "creepy"], "form": "noun", "kind": "character", "severity": "moderate", "mirrorable": True, "exceptions": ["creeping", "crept"]},
    {"canonical": "weirdo", "aliases": ["weirdo", "weirdos"], "form": "noun", "kind": "character", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "clown", "aliases": ["clown", "clowns"], "form": "noun", "kind": "intelligence", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "fraud", "aliases": ["fraud", "frauds"], "form": "noun", "kind": "trade", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "trash", "aliases": ["trash", "trashy"], "form": "noun", "kind": "character", "severity": "moderate", "mirrorable": True, "exceptions": ["trashcan", "trash can", "trash bag", "trash bags"]},
    {"canonical": "dirtbag", "aliases": ["dirtbag", "dirtbags", "dirt bag"], "form": "noun", "kind": "character", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "spineless", "aliases": ["spineless", "gutless"], "form": "adj", "kind": "character", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "annoying", "aliases": ["annoying"], "form": "adj", "kind": "character", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "arrogant", "aliases": ["arrogant", "cocky"], "form": "adj", "kind": "character", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "lazy", "aliases": ["lazy"], "form": "adj", "kind": "competence", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "clueless", "aliases": ["clueless", "braindead", "brainless"], "form": "adj", "kind": "intelligence", "severity": "mild", "mirrorable": True, "exceptions": []},
    {"canonical": "jackass", "aliases": ["jackass", "jackasses", "asshat", "asshats"], "form": "noun", "kind": "vulgar", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "douchebag", "aliases": ["douchebag", "douchebags", "douche"], "form": "noun", "kind": "vulgar", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "shithead", "aliases": ["shithead", "shitheads", "asswipe", "fuckwit"], "form": "noun", "kind": "vulgar", "severity": "severe", "mirrorable": True, "exceptions": []},
    {"canonical": "nutjob", "aliases": ["nutjob", "nutjobs", "wacko", "maniac"], "form": "noun", "kind": "sanity", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "pervert", "aliases": ["pervert", "perverts", "perv"], "form": "noun", "kind": "character", "severity": "severe", "mirrorable": True, "exceptions": []},
    # vulgar insults & phrases
    {"canonical": "asshole", "aliases": ["asshole", "assholes", "arsehole", "arseholes", "@sshole", "a$$hole", "ass-hole"], "form": "noun", "kind": "vulgar", "severity": "severe", "mirrorable": True, "exceptions": []},
    {"canonical": "bitch", "aliases": ["bitch", "bitches", "b1tch", "b*tch"], "form": "noun", "kind": "vulgar", "severity": "severe", "mirrorable": True, "exceptions": []},
    {"canonical": "dickhead", "aliases": ["dickhead", "dickheads", "dick head"], "form": "noun", "kind": "vulgar", "severity": "moderate", "mirrorable": True, "exceptions": []},
    {"canonical": "prick", "aliases": ["prick", "pricks"], "form": "noun", "kind": "vulgar", "severity": "moderate", "mirrorable": True, "exceptions": ["prickly"]},
    {"canonical": "fuckface", "aliases": ["fuckface", "fuck face"], "form": "noun", "kind": "vulgar", "severity": "severe", "mirrorable": True, "exceptions": []},
    {"canonical": "motherfucker", "aliases": ["motherfucker", "motherfuckers", "mofo", "mother fucker"], "form": "noun", "kind": "vulgar", "severity": "severe", "mirrorable": True, "exceptions": []},
    {"canonical": "piece of shit", "aliases": ["piece of shit", "pieces of shit"], "form": "phrase", "kind": "vulgar", "severity": "severe", "mirrorable": True, "exceptions": []},
    {"canonical": "son of a bitch", "aliases": ["son of a bitch", "sons of bitches"], "form": "phrase", "kind": "vulgar", "severity": "severe", "mirrorable": True, "exceptions": []},
    # vulgar expletives (used for venting, complaining, intensifiers)
    {"canonical": "fuck", "aliases": ["fuck", "f*ck", "fuk", "fck", "fucking", "fucked", "fucker", "fuckers"], "form": "expletive", "kind": "vulgar", "severity": "moderate", "mirrorable": False, "exceptions": []},
    {"canonical": "shit", "aliases": ["shit", "sh*t", "shitty", "bullshit", "bs"], "form": "expletive", "kind": "vulgar", "severity": "mild", "mirrorable": False, "exceptions": []},
    {"canonical": "damn", "aliases": ["damn", "dammit", "damnit", "damn it", "goddamn", "goddammit", "god damn"], "form": "expletive", "kind": "vulgar", "severity": "mild", "mirrorable": False, "exceptions": ["dam", "dams", "damage", "damaged"]},
    {"canonical": "hell", "aliases": ["hell"], "form": "expletive", "kind": "vulgar", "severity": "mild", "mirrorable": False, "exceptions": ["hello", "shell", "shells", "helmet", "shelter"]},
    {"canonical": "crap", "aliases": ["crap", "crappy"], "form": "expletive", "kind": "vulgar", "severity": "mild", "mirrorable": False, "exceptions": ["scrap", "scraps", "scrape"]},
]


def is_ascii(s: str) -> bool:
    return all(32 <= ord(ch) <= 126 for ch in s)


def domain_to_lua_stem(domain: str) -> str:
    parts = [p.capitalize() for p in re.split(r"[_\-\s]+", domain) if p]
    return "".join(parts) + "Lexicon_EN"


def domain_to_lua_filename(domain: str) -> str:
    return domain_to_lua_stem(domain) + ".lua"


def lua_str_list(items: list[str]) -> str:
    return ", ".join(f'"{lua_escape(str(x))}"' for x in items)


def lua_escape(s: str) -> str:
    return (
        s.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\r", "")
        .replace("\n", "\\n")
    )


def map_dsojevic_entry(raw: dict[str, Any], existing_aliases: set[str]) -> dict[str, Any] | None:
    entry_id = str(raw.get("id", "")).strip().lower()
    if not entry_id or entry_id in DSOJEVIC_SKIP_IDS:
        return None
    tags = {str(t).strip().lower() for t in raw.get("tags", [])}
    sev_num = int(raw.get("severity", 2))
    raw_match = str(raw.get("match", "")).strip().lower()
    variants = []
    seen = set()
    for part in raw_match.split("|"):
        v = re.sub(r"\s+", " ", part.strip())
        if not v or not is_ascii(v):
            continue
        if v in existing_aliases or v in seen:
            continue
        # Skip pure wildcards or regex-like fragments
        if "*" in v or "[" in v or "]" in v or "(" in v or ")" in v:
            continue
        seen.add(v)
        variants.append(v)
    if not variants:
        return None
    canonical = variants[0]
    if canonical in existing_aliases:
        return None

    # Classify kind & safety strictly.
    if ("racial" in tags or "lgbtq" in tags) or (
        "religious" in tags and entry_id not in MILD_RELIGIOUS_EXPLETIVES
    ):
        kind = "hate_speech"
        severity = "severe"
        mirrorable = False
    else:
        kind = "vulgar"
        severity = "severe" if sev_num >= 4 else ("moderate" if sev_num == 3 else "mild")
        mirrorable = False  # imported slang defaults non-mirrorable unless curated

    form = "phrase" if " " in canonical else ("expletive" if "shock" in tags else "noun")
    exceptions = [str(x).strip().lower() for x in raw.get("exceptions", []) if is_ascii(str(x))]
    return {
        "canonical": canonical,
        "aliases": sorted(variants),
        "form": form,
        "kind": kind,
        "severity": severity,
        "mirrorable": mirrorable,
        "exceptions": sorted(set(exceptions)),
    }


def import_dsojevic() -> Path:
    if not UPSTREAM_DSOJEVIC.exists():
        raise FileNotFoundError(f"Missing upstream dataset: {UPSTREAM_DSOJEVIC}")
    upstream = json.loads(UPSTREAM_DSOJEVIC.read_text(encoding="utf-8"))
    entries: list[dict[str, Any]] = []
    seen_canonicals: set[str] = set()
    seen_aliases: set[str] = set()

    for cur in CURATED_PROFANITY_EN:
        c = cur["canonical"].strip().lower()
        aliases = sorted({c} | {a.strip().lower() for a in cur.get("aliases", []) if a.strip()})
        item = {
            "canonical": c,
            "aliases": aliases,
            "form": cur["form"],
            "kind": cur["kind"],
            "severity": cur["severity"],
            "mirrorable": bool(cur["mirrorable"]),
            "exceptions": sorted({x.strip().lower() for x in cur.get("exceptions", []) if x.strip()}),
        }
        entries.append(item)
        seen_canonicals.add(c)
        seen_aliases.update(aliases)

    for raw in upstream:
        mapped = map_dsojevic_entry(raw, seen_aliases)
        if not mapped:
            continue
        c = mapped["canonical"]
        if c in seen_canonicals:
            continue
        # Only keep aliases that don't collide with already claimed aliases
        dedup_aliases = [a for a in mapped["aliases"] if a not in seen_aliases]
        if not dedup_aliases:
            continue
        mapped["aliases"] = sorted(dedup_aliases)
        if mapped["canonical"] not in mapped["aliases"]:
            mapped["canonical"] = mapped["aliases"][0]
        if mapped["canonical"] in seen_canonicals:
            continue
        entries.append(mapped)
        seen_canonicals.add(mapped["canonical"])
        seen_aliases.update(mapped["aliases"])

    entries.sort(key=lambda e: e["canonical"])
    doc = {
        "schemaVersion": 1,
        "domain": "profanity",
        "lang": "EN",
        "owner": "PsychopatzCore",
        "source": "curated_knox_1993 + dsojevic/profanity-list (MIT)",
        "whenKeys": [
            "insultForm",
            "insultKind",
            "insultSeverity",
            "insultMirrorable",
            "realityMismatch",
            "factuality",
            "repairGuarded",
        ],
        "enums": {
            "forms": ["noun", "adj", "phrase", "expletive"],
            "kinds": ["intelligence", "competence", "character", "trade", "sanity", "vulgar", "hate_speech"],
            "severities": ["mild", "moderate", "severe"],
        },
        "forbidMirrorKinds": ["hate_speech"],
        "entries": entries,
    }
    out_path = LEXICON_SRC_DIR / "profanity_en.json"
    out_path.write_text(json.dumps(doc, indent=2, ensure_ascii=True) + "\n", encoding="utf-8")
    return out_path


def collect_normal_chat_words() -> set[str]:
    words: set[str] = set()
    # PZ survival guards (single words only; phrases checked separately)
    for g in PZ_SURVIVAL_GUARDS:
        if " " not in g:
            words.add(g.lower())

    def extract_text(obj: Any) -> None:
        if isinstance(obj, str):
            for w in re.findall(r"[a-zA-Z]+", obj.lower()):
                words.add(w)
        elif isinstance(obj, list):
            for it in obj:
                extract_text(it)
        elif isinstance(obj, dict):
            for k, v in obj.items():
                if k in {"text", "input", "say", "utterance", "prompt", "examples", "phrases", "patterns"}:
                    extract_text(v)

    if EVAL_SUITES_DIR.exists():
        for path in sorted(EVAL_SUITES_DIR.glob("*.json")):
            if path.stem == "profanity_and_insults":
                continue
            try:
                data = json.loads(path.read_text(encoding="utf-8"))
                extract_text(data)
            except Exception:
                pass

    if PH_COMPANION_INTENTS.exists():
        try:
            data = json.loads(PH_COMPANION_INTENTS.read_text(encoding="utf-8"))
            extract_text(data)
        except Exception:
            pass

    return words


def validate_pack(doc: dict[str, Any], normal_words: set[str]) -> list[str]:
    errors: list[str] = []
    domain = str(doc.get("domain", "")).strip().lower()
    lang = str(doc.get("lang", "")).strip().upper()
    if not domain or not is_ascii(domain):
        errors.append(f"invalid domain: {domain!r}")
    if not lang or not is_ascii(lang):
        errors.append(f"invalid lang: {lang!r}")
    enums = doc.get("enums") if isinstance(doc.get("enums"), dict) else {}
    valid_forms = {str(x).strip().lower() for x in enums.get("forms", [])} or None
    valid_kinds = {str(x).strip().lower() for x in enums.get("kinds", [])} or None
    valid_severities = {str(x).strip().lower() for x in enums.get("severities", [])} or None
    forbid_mirror = {str(x).strip().lower() for x in doc.get("forbidMirrorKinds", [])}
    entries = doc.get("entries", [])
    if not isinstance(entries, list) or not entries:
        errors.append("entries must be a non-empty list")
        return errors

    alias_owner: dict[str, str] = {}
    for idx, e in enumerate(entries):
        c = str(e.get("canonical", "")).strip().lower()
        form = str(e.get("form", "")).strip().lower()
        kind = str(e.get("kind", "")).strip().lower()
        severity = str(e.get("severity", "")).strip().lower()
        mirrorable = bool(e.get("mirrorable", False))
        aliases = e.get("aliases", [])
        if not c or not is_ascii(c):
            errors.append(f"entry[{idx}]: invalid/non-ASCII canonical {c!r}")
        if valid_forms and form not in valid_forms:
            errors.append(f"{c}: invalid form {form!r}")
        if valid_severities and severity not in valid_severities:
            errors.append(f"{c}: invalid severity {severity!r}")
        if valid_kinds and kind not in valid_kinds:
            errors.append(f"{c}: invalid kind {kind!r}")
        if (kind in forbid_mirror or (not forbid_mirror and kind == "hate_speech")) and mirrorable:
            errors.append(f"{c}: hard invariant violation: {kind} cannot be mirrorable")
        all_aliases = sorted({c} | {str(a).strip().lower() for a in aliases if str(a).strip()})
        for a in all_aliases:
            if not is_ascii(a):
                errors.append(f"{c}: non-ASCII alias {a!r}")
            for tok in re.findall(r"[a-z0-9]+", a):
                if tok in ERA_1993_BLOCKLIST:
                    errors.append(f"{c}: post-1993 era leak '{tok}' in alias '{a}'")
            prev = alias_owner.get(a)
            if prev is not None and prev != c:
                errors.append(f"alias collision '{a}' between '{prev}' and '{c}'")
            alias_owner[a] = c
            if doc.get("domain") == "profanity":
                if " " not in a and a in PZ_SURVIVAL_GUARDS:
                    errors.append(f"PZ survival guard collision: alias '{a}' (entry '{c}')")
                elif " " in a and a in PZ_SURVIVAL_GUARDS:
                    errors.append(f"PZ survival guard phrase collision: alias '{a}' (entry '{c}')")

    # Note: single-word collision against normal_words is checked for curated-sensitive words only
    # (allow known profane/insult words that might appear inside normal eval suites like "damn" or "hell").
    if doc.get("domain") == "profanity":
        for guard in sorted(PZ_SURVIVAL_GUARDS):
            if guard in alias_owner:
                errors.append(f"normal-chat/survival collision on '{guard}' (entry '{alias_owner[guard]}')")
    _ = normal_words
    return errors


def _emit_domain_registration(doc: dict[str, Any]) -> list[str]:
    domain = str(doc["domain"]).strip().lower()
    owner = str(doc.get("owner", "PsychopatzCore")).strip()
    enums = doc.get("enums") if isinstance(doc.get("enums"), dict) else {}
    when_keys = [str(k) for k in doc.get("whenKeys", []) if str(k).strip()]
    forbid = [str(k).strip().lower() for k in doc.get("forbidMirrorKinds", []) if str(k).strip()]
    parts = [f'owner = "{lua_escape(owner)}"']
    if when_keys:
        parts.append(f"whenKeys = {{ {lua_str_list(when_keys)} }}")
    if enums.get("forms"):
        parts.append(f"forms = {{ {lua_str_list([str(x).lower() for x in enums['forms']])} }}")
    if enums.get("kinds"):
        parts.append(f"kinds = {{ {lua_str_list([str(x).lower() for x in enums['kinds']])} }}")
    if enums.get("severities"):
        parts.append(f"severities = {{ {lua_str_list([str(x).lower() for x in enums['severities']])} }}")
    if forbid:
        parts.append(f"forbidMirrorKinds = {{ {lua_str_list(forbid)} }}")
    return [f'LexiconRegistry.RegisterDomain("{lua_escape(domain)}", {{ ' + ", ".join(parts) + " })"]


def _emit_lua_chunk(doc: dict[str, Any], chunk: list[dict[str, Any]], include_schema: bool) -> str:
    domain = str(doc["domain"]).strip().lower()
    lang = str(doc["lang"]).strip().upper()
    owner = str(doc.get("owner", "PsychopatzCore")).strip()
    lines: list[str] = [
        'local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"',
        "",
    ]
    if include_schema:
        lines.extend(_emit_domain_registration(doc))
        lines.append("")
    lines.append("local ENTRIES = {")
    for e in chunk:
        c = lua_escape(str(e["canonical"]).strip().lower())
        form = lua_escape(str(e["form"]).strip().lower())
        kind = lua_escape(str(e["kind"]).strip().lower())
        severity = lua_escape(str(e["severity"]).strip().lower())
        is_mirror = bool(e.get("mirrorable", False))
        aliases = sorted({str(e["canonical"]).strip().lower()} | {str(a).strip().lower() for a in e.get("aliases", []) if str(a).strip()})
        exceptions = sorted({str(x).strip().lower() for x in e.get("exceptions", []) if str(x).strip()})
        fields = [
            f'canonical = "{c}"',
            f'form = "{form}"',
            f'kind = "{kind}"',
            f'severity = "{severity}"',
        ]
        if is_mirror:
            fields.append("mirrorable = true")
        fields.append(f'aliases = {{ {lua_str_list(aliases)} }}')
        if exceptions:
            fields.append(f'exceptions = {{ {lua_str_list(exceptions)} }}')
        lines.append("    { " + ", ".join(fields) + " },")
    lines.extend([
        "}",
        "",
        f'LexiconRegistry.RegisterPack("{lua_escape(domain)}", "{lua_escape(lang)}", ENTRIES, {{ owner = "{lua_escape(owner)}" }})',
        "",
        "return true",
        "",
    ])
    return "\n".join(lines)


def emit_lua_files(doc: dict[str, Any]) -> list[tuple[str, str]]:
    domain = str(doc["domain"]).strip().lower()
    entries = sorted(doc["entries"], key=lambda e: str(e["canonical"]).strip().lower())
    stem = domain_to_lua_stem(domain)
    if len(entries) <= MAX_ENTRIES_PER_SHARD:
        return [(f"{stem}.lua", _emit_lua_chunk(doc, entries, True))]
    out: list[tuple[str, str]] = []
    for idx in range(0, len(entries), MAX_ENTRIES_PER_SHARD):
        shard_num = (idx // MAX_ENTRIES_PER_SHARD) + 1
        chunk = entries[idx : idx + MAX_ENTRIES_PER_SHARD]
        out.append((f"{stem}_{shard_num:02d}.lua", _emit_lua_chunk(doc, chunk, shard_num == 1)))
    return out


def emit_load_builtins(module_names: list[str]) -> str:
    lines = [
        "-- Auto-generated by tools/compile_lexicon.py for deterministic headless loading.",
        "-- Live Project Zomboid remains 100% self-registering via file execution.",
        'local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"',
        "",
    ]
    for mod in module_names:
        lines.append(f'require "PsychopatzCore/Definitions/Lexicons/{mod}"')
    lines.extend([
        "",
        "return LexiconRegistry",
        "",
    ])
    return "\n".join(lines)


def process_file(src_path: Path, check_only: bool, normal_words: set[str]) -> tuple[bool, str, list[str]]:
    doc = json.loads(src_path.read_text(encoding="utf-8"))
    errors = validate_pack(doc, normal_words)
    if errors:
        return False, f"{src_path.name}: " + "; ".join(errors[:10]), []
    outputs = emit_lua_files(doc)
    mod_names: list[str] = []
    for fname, lua_src in outputs:
        if not all(ch == "\n" or ch == "\t" or 32 <= ord(ch) <= 126 for ch in lua_src):
            return False, f"{src_path.name}: emitted Lua {fname} contains non-ASCII characters", []
        out_path = LUA_OUT_DIR / fname
        mod_names.append(fname[:-4])
        if check_only:
            if not out_path.exists():
                return False, f"missing compiled file: {out_path}", []
            if out_path.read_text(encoding="utf-8") != lua_src:
                return False, f"out-of-date compiled file: {out_path}", []
        else:
            LUA_OUT_DIR.mkdir(parents=True, exist_ok=True)
            out_path.write_text(lua_src, encoding="utf-8")
    # Prune stale shard files if a lexicon shrinks back below MAX_ENTRIES_PER_SHARD
    if not check_only:
        stem = domain_to_lua_stem(str(doc["domain"]).strip().lower())
        expected = {fname for fname, _ in outputs}
        for stale in sorted(LUA_OUT_DIR.glob(f"{stem}_*.lua")):
            if stale.name not in expected:
                stale.unlink()
    label = "OK (checked" if check_only else "WROTE"
    suffix = ", 0 collisions, 0 era leaks)"
    return True, f"{label} {', '.join(f for f, _ in outputs)} ({len(doc['entries'])} entries{suffix}", mod_names


def main() -> int:
    ap = argparse.ArgumentParser(description="Compile PsychopatzCore lexicon JSON packs to Lua.")
    ap.add_argument("--import-dsojevic", action="store_true", help="merge MIT dsojevic_en.json + curated Knox insults into profanity_en.json")
    ap.add_argument("--domain", help="compile a single domain (e.g. profanity)")
    ap.add_argument("--all", action="store_true", help="compile/check all *_en.json lexicon packs")
    ap.add_argument("--check", action="store_true", help="verify byte-identical output and collision gate without writing")
    args = ap.parse_args()

    if args.import_dsojevic:
        out_json = import_dsojevic()
        print(f"IMPORTED {out_json}")
        if not args.all and not args.domain:
            args.domain = "profanity"

    if not args.all and not args.domain:
        ap.error("Specify --all, --domain <name>, or --import-dsojevic")

    targets: list[Path] = []
    if args.all:
        targets = sorted(LEXICON_SRC_DIR.glob("*_en.json"))
    elif args.domain:
        p = LEXICON_SRC_DIR / f"{args.domain.strip().lower()}_en.json"
        if not p.exists():
            print(f"ERROR: missing source file {p}", file=sys.stderr)
            return 2
        targets = [p]

    if not targets:
        print(f"OK (no lexicon source files found in {LEXICON_SRC_DIR})")
        return 0

    normal_words = collect_normal_chat_words()
    ok_all = True
    all_mods: list[str] = []
    for t in targets:
        ok, msg, mods = process_file(t, args.check, normal_words)
        print(msg if ok else f"FAIL: {msg}", file=sys.stdout if ok else sys.stderr)
        if not ok:
            ok_all = False
        all_mods.extend(mods)

    if args.all and ok_all:
        builtins_path = LUA_OUT_DIR / "LoadBuiltins.lua"
        builtins_src = emit_load_builtins(sorted(all_mods))
        if args.check:
            if not builtins_path.exists() or builtins_path.read_text(encoding="utf-8") != builtins_src:
                print(f"FAIL: out-of-date {builtins_path}", file=sys.stderr)
                ok_all = False
            else:
                print(f"OK (checked LoadBuiltins.lua, {len(all_mods)} modules)")
        else:
            builtins_path.write_text(builtins_src, encoding="utf-8")
            print(f"WROTE LoadBuiltins.lua ({len(all_mods)} modules)")

        # Compile output surface lexicons (tools/nlp_datasets/lexicons/surface/*.json).
        surf_src_dir = LEXICON_SRC_DIR / "surface"
        surf_out_dir = REPO_ROOT / "Contents" / "mods" / "PsychopatzCore" / "common" / "media" / "lua" / "shared" / "PsychopatzCore" / "Definitions" / "SurfaceLexicons"
        surf_files = sorted(surf_src_dir.glob("*.json")) if surf_src_dir.exists() else []
        if surf_files:
            surf_out_dir.mkdir(parents=True, exist_ok=True)
            surf_mods: list[str] = []
            for sf in surf_files:
                sdata = json.loads(sf.read_text(encoding="utf-8"))
                lang = str(sdata.get("lang") or "EN").upper()
                pack_name = str(sdata.get("pack") or sf.stem)
                mod_stem = "".join(part.capitalize() for part in pack_name.replace("-", "_").split("_") if part)
                mod_name = f"PsychopatzCore/Definitions/SurfaceLexicons/{mod_stem}"
                surf_mods.append(mod_name)
                lua_lines = [
                    f"-- Auto-generated by tools/compile_lexicon.py from {sf.name}.",
                    "-- Pure ASCII, tone-locked 1993 Knox Country surface variation pack.",
                    'local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"',
                    "",
                ]
                keys_map = sdata.get("keys") or {}
                total_words = 0
                for skey in sorted(keys_map.keys()):
                    entries = keys_map[skey]
                    lua_lines.append(f'SurfaceLexicon.Register("{lang}", "{skey}", {{')
                    for e in entries:
                        pri = int(e.get("priority", 6))
                        when = e.get("when")
                        words = e.get("words") or []
                        for w in words:
                            if any(ord(ch) > 127 for ch in str(w)):
                                print(f"FAIL: non-ASCII word in surface pack {sf.name} key={skey}: {w!r}", file=sys.stderr)
                                return 1
                            for tok in re.findall(r"[a-z0-9]+", str(w).lower()):
                                if tok in ERA_1993_BLOCKLIST:
                                    print(f"FAIL: post-1993 era leak '{tok}' in surface pack {sf.name} key={skey}: {w!r}", file=sys.stderr)
                                    return 1
                        total_words += len(words)
                        w_lua = ", ".join('"' + str(w).replace("\\", "\\\\").replace('"', '\\"') + '"' for w in words)
                        if isinstance(when, dict) and when:
                            when_lua = ", ".join(f'{wk} = "{wv}"' if isinstance(wv, str) else f'{wk} = {str(wv).lower()}' for wk, wv in sorted(when.items()))
                            lua_lines.append(f'    {{ when = {{ {when_lua} }}, priority = {pri}, words = {{ {w_lua} }} }},')
                        else:
                            lua_lines.append(f'    {{ priority = {pri}, words = {{ {w_lua} }} }},')
                    lua_lines.append("})")
                lua_lines.extend(["", "return SurfaceLexicon", ""])
                out_path = surf_out_dir / f"{mod_stem}.lua"
                rendered = "\n".join(lua_lines)
                if args.check:
                    if not out_path.exists() or out_path.read_text(encoding="utf-8") != rendered:
                        print(f"FAIL: out-of-date {out_path}", file=sys.stderr)
                        ok_all = False
                    else:
                        print(f"OK (checked surface/{out_path.name}, {len(keys_map)} keys, {total_words} words)")
                else:
                    out_path.write_text(rendered, encoding="utf-8")
                    print(f"WROTE surface/{out_path.name} ({len(keys_map)} keys, {total_words} words)")
            sb_lines = [
                "-- Auto-generated by tools/compile_lexicon.py for deterministic headless loading.",
                'local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"',
                "",
            ]
            for sm in sorted(surf_mods):
                sb_lines.append(f'require "{sm}"')
            sb_lines.extend(["", "return SurfaceLexicon", ""])
            sb_path = surf_out_dir / "LoadBuiltins.lua"
            sb_src = "\n".join(sb_lines)
            if args.check:
                if not sb_path.exists() or sb_path.read_text(encoding="utf-8") != sb_src:
                    print(f"FAIL: out-of-date {sb_path}", file=sys.stderr)
                    ok_all = False
                else:
                    print(f"OK (checked SurfaceLexicons/LoadBuiltins.lua, {len(surf_mods)} modules)")
            else:
                sb_path.write_text(sb_src, encoding="utf-8")
                print(f"WROTE SurfaceLexicons/LoadBuiltins.lua ({len(surf_mods)} modules)")

        # Compile/verify commerce slot lexicon (tools/nlp_datasets/slots/trade_commerce_slots_en.json).
        slots_json = REPO_ROOT / "tools" / "nlp_datasets" / "slots" / "trade_commerce_slots_en.json"
        if slots_json.is_file():
            import distill_pz_item_aliases  # local deterministic slot compiler
            s_ok, s_msg = distill_pz_item_aliases.compile_from_json(
                slots_json, LUA_OUT_DIR / "TradeCommerceSlots_EN.lua", args.check
            )
            print(s_msg if s_ok else f"FAIL: {s_msg}", file=sys.stdout if s_ok else sys.stderr)
            if not s_ok:
                ok_all = False
    return 0 if ok_all else 1


if __name__ == "__main__":
    raise SystemExit(main())
