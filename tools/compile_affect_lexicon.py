#!/usr/bin/env python3
"""Deterministic compiler for distilled EN Affective Fallback Lexicon & Survival Affordances.

Distills:
  - MIT VADER sentiment lexicon (tools/nlp_datasets/lexicons/upstream/vader_lexicon.txt)
  - Apache-2.0 GoEmotions cues (tools/nlp_datasets/lexicons/upstream/goemotions_cues.json)
  - Curated 1993 Knox Country survival affordances (tools/nlp_datasets/en/survival_affordances_en.json)

Emits Kahlua2-safe, pure-ASCII Lua shards (<= 600 entries/shard, <= 250 KB RAM):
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
TARGET_MAX_WORDS = 1250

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

# Curated 1993 Knox Country survival affect overrides (supplements VADER + GoEmotions).
SURVIVAL_AFFECT_OVERRIDES: dict[str, tuple[float, str]] = {
    # grief
    "grief": (-0.82, "grief"),
    "grieving": (-0.82, "grief"),
    "mourn": (-0.78, "grief"),
    "mourning": (-0.78, "grief"),
    "bury": (-0.65, "grief"),
    "burying": (-0.75, "grief"),
    "buried": (-0.70, "grief"),
    "grave": (-0.65, "grief"),
    "graves": (-0.65, "grief"),
    "funeral": (-0.72, "grief"),
    "heartbroken": (-0.85, "grief"),
    "heartbreaking": (-0.82, "grief"),
    "devastated": (-0.85, "grief"),
    "bereaved": (-0.80, "grief"),
    "widowed": (-0.75, "grief"),
    "tragedy": (-0.78, "grief"),
    "tragic": (-0.75, "grief"),
    "loss": (-0.60, "grief"),
    "died": (-0.70, "grief"),
    "gone": (-0.42, "grief"),
    "sad": (-0.60, "grief"),
    "sadly": (-0.55, "grief"),
    "sorrow": (-0.78, "grief"),
    "weeping": (-0.72, "grief"),
    "crying": (-0.65, "grief"),
    "tears": (-0.58, "grief"),
    "lonely": (-0.62, "grief"),
    "homesick": (-0.60, "grief"),
    # fear
    "afraid": (-0.68, "fear"),
    "scared": (-0.72, "fear"),
    "terrified": (-0.88, "fear"),
    "terrifying": (-0.85, "fear"),
    "petrified": (-0.85, "fear"),
    "frightened": (-0.75, "fear"),
    "panicking": (-0.80, "fear"),
    "panicked": (-0.78, "fear"),
    "panic": (-0.75, "fear"),
    "dread": (-0.75, "fear"),
    "dreading": (-0.72, "fear"),
    "nightmare": (-0.75, "fear"),
    "nightmares": (-0.75, "fear"),
    "shaking": (-0.62, "fear"),
    "trembling": (-0.68, "fear"),
    "spooked": (-0.62, "fear"),
    "nervous": (-0.55, "fear"),
    "anxious": (-0.60, "fear"),
    "worried": (-0.55, "fear"),
    "horrified": (-0.85, "fear"),
    "horror": (-0.80, "fear"),
    "scary": (-0.65, "fear"),
    "creepy": (-0.55, "fear"),
    "trapped": (-0.72, "fear"),
    # anger
    "furious": (-0.85, "anger"),
    "enraged": (-0.88, "anger"),
    "livid": (-0.85, "anger"),
    "infuriated": (-0.82, "anger"),
    "outraged": (-0.80, "anger"),
    "rage": (-0.82, "anger"),
    "angry": (-0.70, "anger"),
    "mad": (-0.60, "anger"),
    "frustrated": (-0.62, "anger"),
    "frustrating": (-0.60, "anger"),
    "irritated": (-0.55, "anger"),
    "annoying": (-0.55, "anger"),
    "annoyed": (-0.55, "anger"),
    "resent": (-0.65, "anger"),
    "bitter": (-0.62, "anger"),
    "disgusting": (-0.75, "anger"),
    "disgusted": (-0.72, "anger"),
    "sick": (-0.52, "anger"),
    "hate": (-0.72, "anger"),
    "hated": (-0.70, "anger"),
    "despise": (-0.78, "anger"),
    "betrayed": (-0.82, "anger"),
    # despair
    "despair": (-0.88, "despair"),
    "hopeless": (-0.85, "despair"),
    "doomed": (-0.85, "despair"),
    "pointless": (-0.72, "despair"),
    "helpless": (-0.78, "despair"),
    "worthless": (-0.78, "despair"),
    "miserable": (-0.80, "despair"),
    "bleak": (-0.68, "despair"),
    "defeated": (-0.72, "despair"),
    "crushed": (-0.75, "despair"),
    "shattered": (-0.78, "despair"),
    "broken": (-0.60, "despair"),
    "hollow": (-0.62, "despair"),
    "numb": (-0.60, "despair"),
    "exhausted": (-0.62, "despair"),
    "drained": (-0.60, "despair"),
    "ruined": (-0.72, "despair"),
    "ashamed": (-0.68, "despair"),
    "disappointed": (-0.58, "despair"),
    "regret": (-0.62, "despair"),
    "wretched": (-0.78, "despair"),
    "desperate": (-0.75, "despair"),
    # gratitude
    "grateful": (0.82, "gratitude"),
    "thankful": (0.80, "gratitude"),
    "appreciate": (0.72, "gratitude"),
    "appreciated": (0.72, "gratitude"),
    "appreciative": (0.75, "gratitude"),
    "indebted": (0.65, "gratitude"),
    "obliged": (0.62, "gratitude"),
    "blessed": (0.72, "gratitude"),
    "lifesaver": (0.85, "gratitude"),
    # warmth
    "glad": (0.65, "warmth"),
    "proud": (0.72, "warmth"),
    "fond": (0.65, "warmth"),
    "cherish": (0.78, "warmth"),
    "loyal": (0.70, "warmth"),
    "caring": (0.70, "warmth"),
    "kindness": (0.72, "warmth"),
    "compassion": (0.75, "warmth"),
    "comfort": (0.65, "warmth"),
    "comforting": (0.68, "warmth"),
    "reassuring": (0.70, "warmth"),
    "wonderful": (0.78, "warmth"),
    "grateful_heart": (0.75, "warmth"),
    "admire": (0.72, "warmth"),
    "respect": (0.65, "warmth"),
    "dependable": (0.70, "warmth"),
    "trustworthy": (0.72, "warmth"),
    "faithful": (0.70, "warmth"),
    # relief
    "relieved": (0.78, "relief"),
    "relief": (0.75, "relief"),
    "survived": (0.65, "relief"),
    "alive": (0.58, "relief"),
    "breathing": (0.45, "relief"),
    "hopeful": (0.68, "relief"),
    "hopefully": (0.55, "relief"),
    "calmer": (0.60, "relief"),
    "phew": (0.70, "relief"),
    "finally": (0.40, "relief"),
    "unharmed": (0.72, "relief"),
    "unscathed": (0.72, "relief"),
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


def load_distilled_lexicon() -> tuple[list[tuple[str, float, str | None]], dict[str, int]]:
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

    # Parse MIT VADER lexicon (token \t mean_sentiment \t sd \t raw_ratings)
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
        # High-signal valence threshold (|vader| >= 1.5 -> normalized >= 0.375)
        if abs(score) < 1.5:
            continue
        norm_val = max(-1.0, min(1.0, round(score / 4.0, 3)))
        vader_rows.append((abs(score), w, norm_val))

    vader_rows.sort(key=lambda r: (-r[0], r[1]))

    merged: dict[str, tuple[float, str | None]] = {}
    # 1. Seed survival affect overrides first (guaranteed inclusion & exact affect tag)
    for w, (val, aff) in sorted(SURVIVAL_AFFECT_OVERRIDES.items()):
        if WORD_RE.match(w) and w not in ERA_1993_BLOCKLIST:
            merged[w] = (round(val, 3), aff)

    # 2. Merge GoEmotions cues with VADER valence if present
    vader_lookup = {w: val for _, w, val in vader_rows}
    for w, aff in sorted(go_cue_map.items()):
        if w in merged:
            continue
        if w in vader_lookup:
            merged[w] = (vader_lookup[w], aff)
        else:
            default_v = 0.60 if aff in ("gratitude", "warmth", "relief") else -0.60
            merged[w] = (default_v, aff)

    # 3. Fill remaining capacity up to TARGET_MAX_WORDS with highest-signal VADER words
    for _, w, norm_val in vader_rows:
        if len(merged) >= TARGET_MAX_WORDS:
            break
        if w not in merged:
            merged[w] = (norm_val, None)

    entries = sorted((w, v, a) for w, (v, a) in merged.items())
    stats = {
        "totalWords": len(entries),
        "withCue": sum(1 for _, _, a in entries if a is not None),
        "blocked1993": blocked_count,
        "shards": (len(entries) + MAX_ENTRIES_PER_SHARD - 1) // MAX_ENTRIES_PER_SHARD,
    }
    return entries, stats


def render_affect_shards(entries: list[tuple[str, float, str | None]]) -> list[tuple[str, str]]:
    outputs: list[tuple[str, str]] = []
    shard_names: list[str] = []
    for idx in range(0, len(entries), MAX_ENTRIES_PER_SHARD):
        part_num = (idx // MAX_ENTRIES_PER_SHARD) + 1
        chunk = entries[idx:idx + MAX_ENTRIES_PER_SHARD]
        fname = f"AffectLexicon_EN_Part{part_num}.lua"
        shard_names.append(fname[:-4])
        lines = [
            f"-- Auto-generated by tools/compile_affect_lexicon.py (shard {part_num}, {len(chunk)} entries).",
            "-- Distilled from MIT VADER + Apache-2.0 GoEmotions (strict 1993 Knox Country EN filter).",
            "-- Pure ASCII, Kahlua2-safe Lua 5.1 (<= 600 entries/shard, zero duplicate table copies).",
            "",
            "PsychopatzCore = PsychopatzCore or {}",
            "PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}",
            "PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}",
            "local AL = PsychopatzCore.ConvoEngine.NLU.AffectLexicon or {}",
            "PsychopatzCore.ConvoEngine.NLU.AffectLexicon = AL",
            'AL.EN = AL.EN or { lang = "EN", valence = {}, cue = {}, modifiers = {} }',
            "local V = AL.EN.valence",
            "local C = AL.EN.cue",
            "",
        ]
        for w, val, aff in chunk:
            if aff:
                lines.append(f'V["{w}"] = {val:.3f}; C["{w}"] = "{aff}"')
            else:
                lines.append(f'V["{w}"] = {val:.3f}')
        lines.extend(["", "return true", ""])
        outputs.append((fname, "\n".join(lines)))

    # Facade loader attaching degree modifiers and triggering shards once
    facade = [
        "-- Auto-generated by tools/compile_affect_lexicon.py.",
        "-- Unified distilled EN Affective Lexicon (MIT VADER + Apache-2.0 GoEmotions, 1993 Knox filter).",
        "-- Pure ASCII, Kahlua2-safe Lua 5.1.",
        "",
        "PsychopatzCore = PsychopatzCore or {}",
        "PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}",
        "PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}",
        "",
        "local AffectLexicon = PsychopatzCore.ConvoEngine.NLU.AffectLexicon or {}",
        "PsychopatzCore.ConvoEngine.NLU.AffectLexicon = AffectLexicon",
        'AffectLexicon.EN = AffectLexicon.EN or { lang = "EN", valence = {}, cue = {}, modifiers = {} }',
        "",
    ]
    for sname in shard_names:
        facade.append(f'require "PsychopatzCore/Definitions/Lexicons/{sname}"')
    facade.extend([
        "",
        "local M = AffectLexicon.EN.modifiers",
    ])
    for mk, mv in sorted(DEGREE_MODIFIERS.items()):
        facade.append(f'M["{mk}"] = {mv:.2f}')
    facade.extend([
        f"AffectLexicon.EN.wordCount = {len(entries)}",
        "",
        "return AffectLexicon.EN",
        "",
    ])
    outputs.append(("AffectLexicon_EN.lua", "\n".join(facade)))
    return outputs


def render_affordances() -> tuple[str, str, int]:
    doc = json.loads(AFFORDANCES_PATH.read_text(encoding="utf-8"))
    raw_entries = list(doc.get("entries") or [])
    # Longest phrases first for deterministic matching
    raw_entries.sort(key=lambda e: (-len(str(e["phrase"])), str(e["phrase"])))
    lines = [
        "-- Auto-generated by tools/compile_affect_lexicon.py from survival_affordances_en.json.",
        "-- Curated 1993 Knox Country survival symptom-to-need affordance map.",
        "-- Pure ASCII, Kahlua2-safe Lua 5.1.",
        "",
        "PsychopatzCore = PsychopatzCore or {}",
        "PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}",
        "PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}",
        "",
        "local Affordances = {",
        '    lang = "EN",',
        "    entries = {",
    ]
    for e in raw_entries:
        p = str(e["phrase"]).strip().lower().replace("\\", "\\\\").replace('"', '\\"')
        n = str(e["need"]).strip().lower()
        sev = str(e.get("severity") or "moderate").strip().lower()
        if any(ord(ch) > 127 for ch in p + n + sev):
            raise ValueError(f"Non-ASCII in survival affordance: {e}")
        lines.append(f'        {{ phrase = "{p}", need = "{n}", severity = "{sev}" }},')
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
    ap = argparse.ArgumentParser(description="Compile distilled EN AffectLexicon & SurvivalAffordances to Lua.")
    ap.add_argument("--check", action="store_true", help="verify byte-identical output without writing")
    args = ap.parse_args()

    entries, stats = load_distilled_lexicon()
    outputs = render_affect_shards(entries)
    aff_name, aff_src, aff_count = render_affordances()
    outputs.append((aff_name, aff_src))

    # Sanity check: zero anachronisms, pure ASCII
    for w, _, _ in entries:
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
        f"{verb} AffectLexicon_EN ({stats['totalWords']} words, {stats['withCue']} cues, "
        f"{stats['shards']} shards <= {MAX_ENTRIES_PER_SHARD}) + "
        f"SurvivalAffordances_EN ({aff_count} entries), 0 era leaks)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
