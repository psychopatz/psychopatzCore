#!/usr/bin/env python3
"""Deterministic compiler for distilled 3-axis (V, A, D) EN Affective Fallback Lexicon
& 6-field Causal Survival Affordance Graph.

Distills:
  - MIT VADER sentiment lexicon (tools/nlp_datasets/lexicons/upstream/vader_lexicon.txt)
  - Apache-2.0 GoEmotions cues (tools/nlp_datasets/lexicons/upstream/goemotions_cues.json)
  - Curated 1993 Knox Country 3-axis (Valence, Arousal, Dominance) survival norms
  - Curated 1993 Knox Country 6-field causal survival graph (tools/nlp_datasets/en/survival_affordances_en.json)

Emits Kahlua2-safe, pure-ASCII Lua shards (<= 600 entries/shard, bootRAM-conscious):
  - AffectLexicon_EN_Part1.lua .. AffectLexicon_EN_PartN.lua
  - AffectLexicon_EN.lua
  - SurvivalAffordances_EN.lua

Supports --check for byte-identical CI verification.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
UPSTREAM_DIR = REPO_ROOT / "tools" / "nlp_datasets" / "lexicons" / "upstream"
VADER_PATH = UPSTREAM_DIR / "vader_lexicon.txt"
VADER_LICENSE = UPSTREAM_DIR / "LICENSE_vader_MIT.txt"
GOEMOTIONS_PATH = UPSTREAM_DIR / "goemotions_cues.json"
GOEMOTIONS_LICENSE = UPSTREAM_DIR / "LICENSE_goemotions_APACHE2.txt"
AFFORDANCES_PATH = REPO_ROOT / "tools" / "nlp_datasets" / "en" / "survival_affordances_en.json"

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
# Sized <= 960 so each axis table fits inside a 1,024-slot Lua 5.1 hash table
# (keeping 3-axis VAD bootRAM well under the 1.60 MB ceiling).
TARGET_MAX_WORDS = 950

# Strict 1993 Knox Country anachronism / internet / tech / modern slang blocklist.
ERA_1993_BLOCKLIST = {
    "lol", "lmao", "lmfao", "rofl", "omg", "wtf", "wth", "wifi", "uber", "lyft",
    "netflix", "emoji", "emoticon", "crypto", "bitcoin", "broski", "tbh", "fomo",
    "app", "apps", "smartphone", "iphone", "android", "website", "webpage", "email",
    "emails", "blog", "blogging", "tweet", "twitter", "selfie", "meme", "memes",
    "viral", "podcast", "hashtag", "google", "googling", "amazon", "facebook",
    "instagram", "tiktok", "youtube", "laptop", "cyber", "cyberbullying", "gamer",
    "noob", "n00b", "pwn", "pwned", "yeet", "simp", "sus", "vibe", "vibes", "cringe",
    "bestie", "ghosting", "irl", "afk", "brb", "idk", "smh", "imo", "imho", "ftw",
    "fyi", "nsfw", "tldr", "hmu", "fwb", "bae", "fleek", "salty", "woke", "boomer",
    "karen", "incel", "stan", "clout", "slay", "bussin", "rizz", "skibidi", "delulu",
    "reddit", "subreddit", "upvote", "downvote", "spam", "spammer", "troll", "trolling",
    "hacker", "hacking", "malware", "phishing", "online", "internet", "browser",
    "download", "upload", "software", "login", "logout", "password", "username",
    "anime", "manga", "cosplay", "podcasting", "streaming", "influencer", "clickbait",
    "paywall", "bluetooth", "broadband", "texting", "voicemail", "cellphone",
    "hottie", "bff", "xoxo", "meh", "yolo", "swag", "dope", "lit", "chillax",
    "bromance", "frenemy", "staycation", "photobomb", "unfriend", "retweet",
}

# Mundane/domain-neutral or CLINC150-prone words that must NOT carry affect weight.
NEUTRAL_OOD_BLOCKLIST = {
    "account", "advice", "allow", "allowed", "approval", "approve", "approved",
    "award", "awards", "balance", "bank", "banned", "benefit", "benefits", "best",
    "better", "bonus", "book", "bright", "care", "certain", "chance", "charge",
    "charges", "check", "clean", "clear", "cool", "credit", "credits", "cut",
    "deal", "debt", "default", "delay", "delayed", "demand", "drop", "due",
    "easy", "energy", "enjoy", "error", "errors", "exchange", "fair", "favorite",
    "favor", "fee", "fees", "fine", "fit", "fix", "fixed", "flight", "free",
    "fresh", "friend", "friends", "fun", "future", "gain", "gift", "gifts", "good",
    "grant", "great", "growth", "guarantee", "hand", "happy", "help", "helpful",
    "hit", "holiday", "honor", "hotel", "increase", "info", "input", "insurance",
    "interest", "interested", "interesting", "joke", "jokes", "kind", "laugh",
    "leave", "legal", "letting", "like", "liked", "likes", "limit", "loan",
    "loans", "love", "loved", "loves", "low", "lower", "luck", "lucky", "matter",
    "miss", "missed", "missing", "natural", "nice", "ok", "okay", "open", "order",
    "party", "pass", "pay", "payment", "peace", "perfect", "plan", "play",
    "please", "point", "popular", "positive", "power", "present", "pretty",
    "price", "prize", "problem", "problems", "profit", "promise", "protect",
    "quality", "rate", "reach", "ready", "recommend", "refund", "reward", "rich",
    "right", "risk", "safe", "safety", "save", "saved", "score", "secure",
    "security", "sense", "share", "sharing", "short", "smart", "smile", "solid",
    "sorry", "sound", "special", "split", "stop", "stranger", "strong", "style",
    "success", "super", "support", "sure", "sweet", "tax", "taxes", "thank",
    "thanks", "top", "treat", "true", "trust", "vacation", "value", "values",
    "warm", "welcome", "well", "win", "winner", "winning", "wish", "won", "worth",
    "yes", "zero",
}

# Default (arousal [0..1], dominance [-1..1]) anchors by affect family.
CUE_DEFAULT_AD: dict[str, tuple[float, float]] = {
    "fear": (0.86, -0.72),
    "grief": (0.22, -0.62),
    "despair": (0.24, -0.68),
    "anger": (0.82, 0.56),
    "defiance": (0.84, 0.80),
    "gratitude": (0.46, 0.30),
    "warmth": (0.44, 0.36),
    "relief": (0.22, 0.42),
}

# Curated 1993 Knox Country 3-axis (Valence, Arousal, Dominance, cue) overrides.
# Clearly separates:
#   - panic / fear   : low V, HIGH A (>= 0.78), LOW D (<= -0.55)
#   - grief / despair: low V, LOW A  (<= 0.30), LOW D (<= -0.50)
#   - defiance       : mixed V, HIGH A (>= 0.75), HIGH D (>= +0.65)
#   - anger          : low V, HIGH A (>= 0.75), HIGH D (>= +0.40)
SURVIVAL_AFFECT_OVERRIDES: dict[str, tuple[float, float, float, str]] = {
    # grief (low V, low A, low D)
    "grief": (-0.82, 0.22, -0.66, "grief"),
    "grieving": (-0.82, 0.22, -0.66, "grief"),
    "mourn": (-0.78, 0.20, -0.62, "grief"),
    "mourning": (-0.78, 0.20, -0.62, "grief"),
    "bury": (-0.65, 0.24, -0.54, "grief"),
    "burying": (-0.75, 0.25, -0.60, "grief"),
    "buried": (-0.70, 0.22, -0.58, "grief"),
    "grave": (-0.65, 0.20, -0.55, "grief"),
    "graves": (-0.65, 0.20, -0.55, "grief"),
    "funeral": (-0.72, 0.18, -0.60, "grief"),
    "heartbroken": (-0.85, 0.26, -0.68, "grief"),
    "heartbreaking": (-0.82, 0.26, -0.64, "grief"),
    "devastated": (-0.85, 0.28, -0.72, "grief"),
    "bereaved": (-0.80, 0.20, -0.66, "grief"),
    "widowed": (-0.75, 0.20, -0.62, "grief"),
    "tragedy": (-0.78, 0.28, -0.62, "grief"),
    "tragic": (-0.75, 0.26, -0.60, "grief"),
    "loss": (-0.60, 0.22, -0.52, "grief"),
    "died": (-0.70, 0.24, -0.60, "grief"),
    "gone": (-0.42, 0.20, -0.42, "grief"),
    "sad": (-0.60, 0.22, -0.50, "grief"),
    "sadly": (-0.55, 0.20, -0.45, "grief"),
    "sorrow": (-0.78, 0.20, -0.62, "grief"),
    "weeping": (-0.72, 0.30, -0.64, "grief"),
    "crying": (-0.65, 0.32, -0.58, "grief"),
    "tears": (-0.58, 0.26, -0.52, "grief"),
    "lonely": (-0.62, 0.18, -0.54, "grief"),
    "homesick": (-0.60, 0.20, -0.48, "grief"),
    # fear / panic (low V, high A, low D)
    "afraid": (-0.68, 0.80, -0.68, "fear"),
    "scared": (-0.72, 0.84, -0.72, "fear"),
    "terrified": (-0.88, 0.94, -0.84, "fear"),
    "terrifying": (-0.85, 0.90, -0.80, "fear"),
    "petrified": (-0.85, 0.88, -0.84, "fear"),
    "frightened": (-0.75, 0.84, -0.74, "fear"),
    "panicking": (-0.82, 0.95, -0.82, "fear"),
    "panicked": (-0.80, 0.92, -0.80, "fear"),
    "panic": (-0.78, 0.92, -0.78, "fear"),
    "dread": (-0.75, 0.78, -0.70, "fear"),
    "dreading": (-0.72, 0.76, -0.68, "fear"),
    "nightmare": (-0.75, 0.82, -0.72, "fear"),
    "nightmares": (-0.75, 0.82, -0.72, "fear"),
    "shaking": (-0.62, 0.80, -0.66, "fear"),
    "trembling": (-0.68, 0.82, -0.72, "fear"),
    "spooked": (-0.62, 0.78, -0.58, "fear"),
    "nervous": (-0.55, 0.74, -0.54, "fear"),
    "anxious": (-0.60, 0.78, -0.58, "fear"),
    "worried": (-0.55, 0.70, -0.50, "fear"),
    "horrified": (-0.85, 0.92, -0.80, "fear"),
    "horror": (-0.80, 0.88, -0.76, "fear"),
    "scary": (-0.65, 0.78, -0.62, "fear"),
    "creepy": (-0.55, 0.68, -0.50, "fear"),
    "trapped": (-0.74, 0.86, -0.82, "fear"),
    "surrounded": (-0.76, 0.90, -0.78, "fear"),
    "cornered": (-0.74, 0.88, -0.80, "fear"),
    "overrun": (-0.84, 0.92, -0.80, "fear"),
    "screaming": (-0.74, 0.92, -0.72, "fear"),
    # defiance / resolute high-agency stand (high A, high D)
    "defiant": (0.10, 0.84, 0.86, "defiance"),
    "defiance": (0.08, 0.84, 0.86, "defiance"),
    "unbroken": (0.25, 0.78, 0.86, "defiance"),
    "resolute": (0.22, 0.76, 0.82, "defiance"),
    "unyielding": (0.15, 0.80, 0.84, "defiance"),
    "fearless": (0.30, 0.82, 0.88, "defiance"),
    "relentless": (0.05, 0.84, 0.82, "defiance"),
    "refuse": (-0.20, 0.78, 0.76, "defiance"),
    "refusing": (-0.20, 0.78, 0.76, "defiance"),
    "resist": (-0.15, 0.80, 0.78, "defiance"),
    "defend": (0.15, 0.80, 0.78, "defiance"),
    "reclaim": (0.18, 0.80, 0.80, "defiance"),
    "confront": (-0.18, 0.82, 0.76, "defiance"),
    "fierce": (-0.10, 0.86, 0.82, "defiance"),
    "brave": (0.35, 0.76, 0.82, "defiance"),
    "determined": (0.28, 0.78, 0.82, "defiance"),
    "vengeance": (-0.42, 0.88, 0.80, "defiance"),
    "vengeful": (-0.45, 0.86, 0.78, "defiance"),
    "reckoning": (-0.30, 0.84, 0.80, "defiance"),
    "surrender": (-0.52, 0.50, -0.78, "despair"),
    # anger (low V, high A, positive D)
    "furious": (-0.85, 0.92, 0.68, "anger"),
    "enraged": (-0.88, 0.94, 0.70, "anger"),
    "livid": (-0.85, 0.90, 0.66, "anger"),
    "infuriated": (-0.82, 0.88, 0.64, "anger"),
    "outraged": (-0.80, 0.86, 0.62, "anger"),
    "rage": (-0.82, 0.92, 0.68, "anger"),
    "angry": (-0.70, 0.82, 0.56, "anger"),
    "mad": (-0.60, 0.78, 0.50, "anger"),
    "frustrated": (-0.62, 0.72, 0.32, "anger"),
    "frustrating": (-0.60, 0.70, 0.30, "anger"),
    "irritated": (-0.55, 0.68, 0.40, "anger"),
    "annoying": (-0.55, 0.66, 0.38, "anger"),
    "annoyed": (-0.55, 0.68, 0.42, "anger"),
    "resent": (-0.65, 0.68, 0.44, "anger"),
    "bitter": (-0.62, 0.60, 0.34, "anger"),
    "disgusting": (-0.75, 0.76, 0.46, "anger"),
    "disgusted": (-0.72, 0.74, 0.48, "anger"),
    "sick": (-0.52, 0.42, -0.30, "despair"),
    "hate": (-0.72, 0.84, 0.60, "anger"),
    "hated": (-0.70, 0.80, 0.54, "anger"),
    "despise": (-0.78, 0.82, 0.62, "anger"),
    "betrayed": (-0.82, 0.80, 0.25, "anger"),
    # despair (low V, low A, low D)
    "despair": (-0.88, 0.20, -0.78, "despair"),
    "hopeless": (-0.85, 0.18, -0.78, "despair"),
    "doomed": (-0.85, 0.24, -0.80, "despair"),
    "pointless": (-0.72, 0.18, -0.66, "despair"),
    "helpless": (-0.78, 0.24, -0.82, "despair"),
    "worthless": (-0.78, 0.20, -0.74, "despair"),
    "miserable": (-0.80, 0.24, -0.68, "despair"),
    "bleak": (-0.68, 0.18, -0.60, "despair"),
    "defeated": (-0.72, 0.20, -0.76, "despair"),
    "crushed": (-0.75, 0.24, -0.72, "despair"),
    "shattered": (-0.78, 0.26, -0.74, "despair"),
    "broken": (-0.60, 0.22, -0.62, "despair"),
    "hollow": (-0.62, 0.16, -0.60, "despair"),
    "numb": (-0.60, 0.14, -0.58, "despair"),
    "exhausted": (-0.62, 0.16, -0.56, "despair"),
    "drained": (-0.60, 0.16, -0.56, "despair"),
    "ruined": (-0.72, 0.26, -0.68, "despair"),
    "ashamed": (-0.68, 0.30, -0.64, "despair"),
    "disappointed": (-0.58, 0.24, -0.46, "despair"),
    "regret": (-0.62, 0.26, -0.52, "despair"),
    "wretched": (-0.78, 0.24, -0.70, "despair"),
    "desperate": (-0.75, 0.62, -0.72, "despair"),
    # gratitude
    "grateful": (0.82, 0.46, 0.32, "gratitude"),
    "thankful": (0.80, 0.44, 0.30, "gratitude"),
    "appreciate": (0.72, 0.42, 0.32, "gratitude"),
    "appreciated": (0.72, 0.42, 0.34, "gratitude"),
    "appreciative": (0.75, 0.44, 0.34, "gratitude"),
    "indebted": (0.65, 0.40, 0.18, "gratitude"),
    "obliged": (0.62, 0.38, 0.22, "gratitude"),
    "blessed": (0.72, 0.40, 0.36, "gratitude"),
    "lifesaver": (0.85, 0.54, 0.38, "gratitude"),
    # warmth
    "glad": (0.65, 0.46, 0.36, "warmth"),
    "proud": (0.72, 0.58, 0.62, "warmth"),
    "fond": (0.65, 0.40, 0.34, "warmth"),
    "cherish": (0.78, 0.46, 0.38, "warmth"),
    "loyal": (0.70, 0.48, 0.52, "warmth"),
    "caring": (0.70, 0.42, 0.38, "warmth"),
    "kindness": (0.72, 0.40, 0.38, "warmth"),
    "compassion": (0.75, 0.42, 0.40, "warmth"),
    "comfort": (0.65, 0.28, 0.38, "warmth"),
    "comforting": (0.68, 0.28, 0.40, "warmth"),
    "reassuring": (0.70, 0.30, 0.44, "warmth"),
    "wonderful": (0.78, 0.56, 0.42, "warmth"),
    "admire": (0.72, 0.48, 0.40, "warmth"),
    "respect": (0.65, 0.46, 0.50, "warmth"),
    "dependable": (0.70, 0.38, 0.52, "warmth"),
    "trustworthy": (0.72, 0.38, 0.50, "warmth"),
    "faithful": (0.70, 0.40, 0.46, "warmth"),
    # relief (positive V, low A, positive D)
    "relieved": (0.78, 0.20, 0.46, "relief"),
    "relief": (0.75, 0.20, 0.44, "relief"),
    "survived": (0.65, 0.34, 0.50, "relief"),
    "alive": (0.58, 0.38, 0.44, "relief"),
    "breathing": (0.45, 0.24, 0.36, "relief"),
    "hopeful": (0.68, 0.36, 0.42, "relief"),
    "hopefully": (0.55, 0.32, 0.34, "relief"),
    "calmer": (0.60, 0.16, 0.46, "relief"),
    "phew": (0.70, 0.22, 0.42, "relief"),
    "finally": (0.40, 0.28, 0.34, "relief"),
    "unharmed": (0.72, 0.24, 0.48, "relief"),
    "unscathed": (0.72, 0.24, 0.48, "relief"),
}

DEGREE_MODIFIERS: dict[str, float] = {
    "really": 1.3,
    "very": 1.3,
    "so": 1.25,
    "extremely": 1.35,
    "deeply": 1.3,
    "totally": 1.25,
    "completely": 1.3,
    "utterly": 1.35,
    "terribly": 1.3,
    "awfully": 1.25,
    "damn": 1.2,
    "dead": 1.2,
    "truly": 1.25,
    "barely": 0.5,
    "hardly": 0.5,
    "kinda": 0.65,
    "sorta": 0.65,
    "slightly": 0.6,
    "somewhat": 0.65,
    "almost": 0.6,
}

WORD_RE = re.compile(r"^[a-z]{3,16}$")


def is_allowed_1993_word(word: str) -> bool:
    if not WORD_RE.match(word):
        return False
    if word in ERA_1993_BLOCKLIST or word in NEUTRAL_OOD_BLOCKLIST:
        return False
    return True


def derive_ad(val: float, cue: str | None) -> tuple[float, float]:
    if cue and cue in CUE_DEFAULT_AD:
        a, d = CUE_DEFAULT_AD[cue]
        return round(a, 3), round(d, 3)
    a = min(0.92, max(0.18, 0.34 + abs(val) * 0.42))
    d = max(-0.85, min(0.85, val * 0.48))
    return round(a, 3), round(d, 3)


def load_distilled_lexicon() -> tuple[list[tuple[str, float, float, float, str | None]], dict[str, int]]:
    if not VADER_PATH.exists() or not VADER_LICENSE.exists():
        raise FileNotFoundError(f"Missing MIT VADER upstream files in {UPSTREAM_DIR}")
    if not GOEMOTIONS_PATH.exists() or not GOEMOTIONS_LICENSE.exists():
        raise FileNotFoundError(f"Missing Apache-2.0 GoEmotions upstream files in {UPSTREAM_DIR}")

    go_data = json.loads(GOEMOTIONS_PATH.read_text(encoding="utf-8"))
    go_cue_map: dict[str, str] = {}
    for aff, words in (go_data.get("cuesByAffect") or {}).items():
        for w in words:
            w = str(w).strip().lower()
            if is_allowed_1993_word(w) and w not in go_cue_map:
                go_cue_map[w] = str(aff)

    vader_rows: list[tuple[float, str, float]] = []
    blocked_count = 0
    for line in VADER_PATH.read_text(encoding="utf-8", errors="ignore").splitlines():
        parts = line.split("\t")
        if len(parts) < 2:
            continue
        w = parts[0].strip().lower()
        try:
            score = float(parts[1])
        except ValueError:
            continue
        if w in ERA_1993_BLOCKLIST:
            blocked_count += 1
            continue
        if not is_allowed_1993_word(w):
            continue
        if abs(score) < 1.5:
            continue
        norm_val = max(-1.0, min(1.0, round(score / 4.0, 3)))
        vader_rows.append((abs(score), w, norm_val))

    vader_rows.sort(key=lambda r: (-r[0], r[1]))

    merged: dict[str, tuple[float, float, float, str | None]] = {}
    for w, (val, aro, dom, aff) in sorted(SURVIVAL_AFFECT_OVERRIDES.items()):
        if WORD_RE.match(w) and w not in ERA_1993_BLOCKLIST:
            merged[w] = (round(val, 3), round(aro, 3), round(dom, 3), aff)

    vader_lookup = {w: val for _, w, val in vader_rows}
    for w, aff in sorted(go_cue_map.items()):
        if w in merged:
            continue
        v = vader_lookup[w] if w in vader_lookup else (0.60 if aff in ("gratitude", "warmth", "relief") else -0.60)
        a, d = derive_ad(v, aff)
        merged[w] = (v, a, d, aff)

    for _, w, norm_val in vader_rows:
        if len(merged) >= TARGET_MAX_WORDS:
            break
        if w not in merged:
            a, d = derive_ad(norm_val, None)
            merged[w] = (norm_val, a, d, None)

    entries = sorted((w, v, a, d, c) for w, (v, a, d, c) in merged.items())
    stats = {
        "totalWords": len(entries),
        "withCue": sum(1 for _, _, _, _, c in entries if c is not None),
        "blocked1993": blocked_count,
        "shards": (len(entries) + MAX_ENTRIES_PER_SHARD - 1) // MAX_ENTRIES_PER_SHARD,
    }
    return entries, stats


CUE_TO_ID = {
    "anger": 1, "defiance": 2, "despair": 3, "fear": 4,
    "gratitude": 5, "grief": 6, "relief": 7, "warmth": 8,
}


def pack_vad(val: float, aro: float, dom: float, cue: str | None) -> int:
    vi = max(0, min(2000, int(round((val + 1.0) * 1000.0))))
    ai = max(0, min(2000, int(round((aro + 1.0) * 1000.0))))
    di = max(0, min(2000, int(round((dom + 1.0) * 1000.0))))
    ci = CUE_TO_ID.get(cue or "", 0)
    return (vi * 4004001 + ai * 2001 + di) * 10 + ci


def render_affect_shards(entries: list[tuple[str, float, float, float, str | None]]) -> list[tuple[str, str]]:
    outputs: list[tuple[str, str]] = []
    shard_names: list[str] = []
    for idx in range(0, len(entries), MAX_ENTRIES_PER_SHARD):
        part_num = (idx // MAX_ENTRIES_PER_SHARD) + 1
        chunk = entries[idx:idx + MAX_ENTRIES_PER_SHARD]
        fname = f"AffectLexicon_EN_Part{part_num}.lua"
        shard_names.append(fname[:-4])
        lines = [
            f"-- Auto-generated by tools/compile_affect_lexicon.py (shard {part_num}, {len(chunk)} entries, packed 3-axis VAD+cue).",
            "-- Distilled from MIT VADER + Apache-2.0 GoEmotions + 1993 Knox Country VAD norms.",
            "-- Pure ASCII, Kahlua2-safe Lua 5.1 (<= 600 entries/shard, single packed table for boot RAM).",
            "",
            "PsychopatzCore = PsychopatzCore or {}",
            "PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}",
            "PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}",
            "local AL = PsychopatzCore.ConvoEngine.NLU.AffectLexicon or {}",
            "PsychopatzCore.ConvoEngine.NLU.AffectLexicon = AL",
            'AL.EN = AL.EN or { lang = "EN", axes = 3, vad = {}, modifiers = {} }',
            "AL.EN.vad = AL.EN.vad or {}",
            "local P = AL.EN.vad",
            "",
        ]
        for w, val, aro, dom, aff in chunk:
            pv = pack_vad(val, aro, dom, aff)
            lines.append(f'P["{w}"] = {pv}')
        lines.extend(["", "return true", ""])
        outputs.append((fname, "\n".join(lines)))

    facade = [
        "-- Auto-generated by tools/compile_affect_lexicon.py.",
        "-- Unified 3-axis (V, A, D) distilled EN Affective Lexicon (1993 Knox filter).",
        "-- Packs (V, A, D, cue) into one exact IEEE-754 integer per word with GetVAD + lazy proxies.",
        "-- Pure ASCII, Kahlua2-safe Lua 5.1.",
        "",
        "PsychopatzCore = PsychopatzCore or {}",
        "PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}",
        "PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}",
        "",
        "local AffectLexicon = PsychopatzCore.ConvoEngine.NLU.AffectLexicon or {}",
        "PsychopatzCore.ConvoEngine.NLU.AffectLexicon = AffectLexicon",
        'local EN = AffectLexicon.EN or { lang = "EN", axes = 3, vad = {}, modifiers = {} }',
        "AffectLexicon.EN = EN",
        "EN.axes = 3",
        "EN.vad = EN.vad or {}",
        "EN.modifiers = EN.modifiers or {}",
        "",
    ]
    for sname in shard_names:
        facade.append(f'require "PsychopatzCore/Definitions/Lexicons/{sname}"')
    facade.extend([
        "",
        "local VAD = EN.vad",
        'local CUE_BY_ID = { "anger", "defiance", "despair", "fear", "gratitude", "grief", "relief", "warmth" }',
        "local function unpackV(p) return (math.floor(math.floor(p / 10) / 4004001) - 1000) * 0.001 end",
        "local function unpackA(p) return ((math.floor(math.floor(p / 10) / 2001) % 2001) - 1000) * 0.001 end",
        "local function unpackD(p) return ((math.floor(p / 10) % 2001) - 1000) * 0.001 end",
        "local function unpackC(p) local ci = p % 10; return ci > 0 and CUE_BY_ID[ci] or nil end",
        "function EN.GetVAD(w)",
        "    local p = VAD[w]",
        "    if not p then return nil, nil, nil, nil end",
        "    local q = math.floor(p / 10)",
        "    return (math.floor(q / 4004001) - 1000) * 0.001, ((math.floor(q / 2001) % 2001) - 1000) * 0.001, ((q % 2001) - 1000) * 0.001, CUE_BY_ID[p % 10]",
        "end",
        "EN.valence = setmetatable({}, { __index = function(_, k) local p = VAD[k]; return p and unpackV(p) or nil end })",
        "EN.arousal = setmetatable({}, { __index = function(_, k) local p = VAD[k]; return p and unpackA(p) or nil end })",
        "EN.dominance = setmetatable({}, { __index = function(_, k) local p = VAD[k]; return p and unpackD(p) or nil end })",
        "EN.cue = setmetatable({}, { __index = function(_, k) local p = VAD[k]; return p and unpackC(p) or nil end })",
        "",
        "local M = EN.modifiers",
    ])
    for mk, mv in sorted(DEGREE_MODIFIERS.items()):
        facade.append(f'M["{mk}"] = {mv:.2f}')
    facade.extend([
        f"EN.wordCount = {len(entries)}",
        "",
        "return EN",
        "",
    ])
    outputs.append(("AffectLexicon_EN.lua", "\n".join(facade)))
    return outputs


def _lua_esc(s: str) -> str:
    return str(s).strip().replace("\\", "\\\\").replace('"', '\\"')


def _lua_str_arr(items: list[Any]) -> str:
    return "{ " + ", ".join(f'"{_lua_esc(str(x))}"' for x in items) + " }"


def render_affordances() -> tuple[str, str, int]:
    doc = json.loads(AFFORDANCES_PATH.read_text(encoding="utf-8"))
    raw_entries = list(doc.get("entries") or [])
    raw_preconds = dict(doc.get("actionPreconditions") or {})
    raw_entries.sort(key=lambda e: (-len(str(e["phrase"])), str(e["phrase"])))
    lines = [
        "-- Auto-generated by tools/compile_affect_lexicon.py from survival_affordances_en.json.",
        "-- Curated 1993 Knox Country 6-field causal survival graph + action preconditions.",
        "-- Pure ASCII, Kahlua2-safe Lua 5.1.",
        "",
        "PsychopatzCore = PsychopatzCore or {}",
        "PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}",
        "PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}",
        "",
        "local Affordances = {",
        '    lang = "EN",',
        "    schemaVersion = 2,",
        "    actionPreconditions = {",
    ]
    for op_key in sorted(raw_preconds.keys()):
        p = raw_preconds[op_key]
        cond = _lua_esc(p["condition"])
        risk = _lua_esc(p["risk"])
        ritem = _lua_esc(p["remedyItem"])
        ract = _lua_esc(p["remedyAction"])
        skill = _lua_esc(p["skill"])
        rooms = _lua_str_arr(list(p.get("searchRooms") or []))
        reqs = _lua_str_arr(list(p.get("requiredItems") or []))
        lines.append(
            f'        ["{_lua_esc(op_key)}"] = {{ condition = "{cond}", risk = "{risk}", '
            f'remedyItem = "{ritem}", remedyAction = "{ract}", searchRooms = {rooms}, '
            f'skill = "{skill}", requiredItems = {reqs} }},'
        )
    lines.extend([
        "    },",
        "    entries = {",
    ])
    for e in raw_entries:
        phrase = _lua_esc(str(e["phrase"]).lower())
        need = _lua_esc(str(e["need"]).lower())
        sev = _lua_esc(str(e.get("severity") or "moderate").lower())
        cond = _lua_esc(str(e["condition"]))
        risk = _lua_esc(str(e["risk"]))
        ritem = _lua_esc(str(e["remedyItem"]))
        ract = _lua_esc(str(e["remedyAction"]))
        skill = _lua_esc(str(e["skill"]))
        rooms_list = list(e.get("searchRooms") or [])
        rooms = _lua_str_arr(rooms_list)
        all_txt = phrase + need + sev + cond + risk + ritem + ract + skill + "".join(str(r) for r in rooms_list)
        if any(ord(ch) > 127 for ch in all_txt):
            raise ValueError(f"Non-ASCII in survival affordance: {e}")
        lines.append(
            f'        {{ phrase = "{phrase}", need = "{need}", severity = "{sev}", '
            f'condition = "{cond}", risk = "{risk}", remedyItem = "{ritem}", '
            f'remedyAction = "{ract}", searchRooms = {rooms}, skill = "{skill}" }},'
        )
    lines.extend([
        "    },",
        "}",
        "",
        "PsychopatzCore.ConvoEngine.NLU.SurvivalAffordances = PsychopatzCore.ConvoEngine.NLU.SurvivalAffordances or {}",
        "PsychopatzCore.ConvoEngine.NLU.SurvivalAffordances.EN = Affordances",
        "return Affordances",
        "",
    ])
    return "SurvivalAffordances_EN.lua", "\n".join(lines), len(raw_entries)


def main() -> int:
    ap = argparse.ArgumentParser(description="Compile 3-axis VAD AffectLexicon & 6-field SurvivalAffordances to Lua.")
    ap.add_argument("--check", action="store_true", help="verify byte-identical output without writing")
    args = ap.parse_args()

    entries, stats = load_distilled_lexicon()
    outputs = render_affect_shards(entries)
    aff_name, aff_src, aff_count = render_affordances()
    outputs.append((aff_name, aff_src))

    for w, _, _, _, _ in entries:
        if w in ERA_1993_BLOCKLIST:
            print(f"FAIL: 1993 blocklisted word leaked: {w}", file=sys.stderr)
            return 1

    ok_all = True
    for fname, lua_src in outputs:
        if not all(ch == "\n" or ch == "\t" or 32 <= ord(ch) <= 126 for ch in lua_src):
            print(f"FAIL: non-ASCII character in emitted {fname}", file=sys.stderr)
            return 1
        out_path = LUA_OUT_DIR / fname
        if args.check:
            if not out_path.exists():
                print(f"FAIL: missing compiled file {out_path}", file=sys.stderr)
                ok_all = False
            elif out_path.read_text(encoding="utf-8") != lua_src:
                print(f"FAIL: out-of-date compiled file {out_path}", file=sys.stderr)
                ok_all = False
        else:
            LUA_OUT_DIR.mkdir(parents=True, exist_ok=True)
            out_path.write_text(lua_src, encoding="utf-8")

    if not args.check:
        expected = {fname for fname, _ in outputs}
        for stale in sorted(LUA_OUT_DIR.glob("AffectLexicon_EN_Part*.lua")):
            if stale.name not in expected:
                stale.unlink()

    if not ok_all:
        return 1

    verb = "OK (checked" if args.check else "WROTE"
    print(
        f"{verb} 3-axis VAD AffectLexicon_EN ({stats['totalWords']} words, {stats['withCue']} cues, "
        f"{stats['shards']} shards <= {MAX_ENTRIES_PER_SHARD}) + "
        f"6-field SurvivalAffordances_EN ({aff_count} entries), 0 era leaks)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
