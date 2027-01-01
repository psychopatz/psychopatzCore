"""Original 256x256 PZ Build 42 3-layer emotive & reflex facial overlay generator.

Generates 100% original, UV-aligned transparent RGBA PNG overlays split into
three orthogonal layers matching PZ's CharacterSmartTexture / ItemVisual stack:
  - Upper (13 variants x 5 tones = 65): 12 canonical PsychopatzFeeling uppers + drowsy
  - Blink (2 variants x 5 tones = 10):  relaxed blink + tight squeeze (> < wince)
  - Mouth (20 variants x 5 tones = 100): 8 resting + 5 emotive lip-sync + 7 reflexes

Total: 175 PNGs per gender (350 total), each XML strictly <= 100 baseTextures
(safely below ItemVisual.save signed-byte ceiling of 127).

Zero third-party dependencies (pure Python stdlib PNG reader/writer via struct + zlib).
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
import re
import struct
import uuid
import zlib
from typing import Any

from .config import StudioConfig, discover_config

RGB = tuple[int, int, int]
RGBA = tuple[int, int, int, int]

VALID_BODIES = ("male", "female")
VALID_TONES = (1, 2, 3, 4, 5)
VALID_LAYERS = ("upper", "blink", "mouth")

UPPER_VARIANTS = (
    "calm",
    "happy",
    "grateful",
    "flirty",
    "proud",
    "sad",
    "afraid",
    "guilty",
    "annoyed",
    "angry",
    "disgust",
    "suspicious",
    "drowsy",
)

BLINK_VARIANTS = (
    "blink",
    "squeeze",
)

MOUTH_VARIANTS = (
    # Resting demeanors (8)
    "neutral",
    "smile",
    "smirk",
    "frown",
    "tense_o",
    "scowl",
    "sneer",
    "flat",
    # Emotive speaking lip-sync (5)
    "talk_half",
    "talk_wide",
    "smile_open",
    "frown_open",
    "grit_open",
    # Physical / vocal reflexes (7)
    "yawn",
    "sneeze",
    "cough",
    "shout",
    "gasp",
    "kiss",
    "gag",
    # Phoneme visemes & consumable activity shapes (5 -> 25 total x 5 tones = 125 <= 127)
    "vis_o",
    "vis_e",
    "vis_fv",
    "vis_m",
    "chew",
)

LAYER_VARIANTS: dict[str, tuple[str, ...]] = {
    "upper": UPPER_VARIANTS,
    "blink": BLINK_VARIANTS,
    "mouth": MOUTH_VARIANTS,
}

_LAYER_DIR_MAP = {
    "upper": "Upper",
    "blink": "Blink",
    "mouth": "Mouth",
}

# 1:1 with PsychopatzCore.Feeling.CANONICAL (12 canonical feelings in 4 families)
CANONICAL_FEELINGS: tuple[dict[str, Any], ...] = (
    {
        "id": "calm",
        "label": "Calm",
        "family": "baseline",
        "upper": "calm",
        "resting_mouth": "neutral",
        "speak_half": "talk_half",
        "speak_wide": "talk_wide",
        "strong_wide": "talk_wide",
        "blink_gap_ms": [2600, 5200],
        "blink_dur_ms": 135,
        "preview_clip": "PC_CalmNod",
        "idle_clip": "PC_IdleCalm",
        "sample_line": "Take a breath. We still have canned soup, clean bandages, and half a tank of gas left.",
    },
    {
        "id": "happy",
        "label": "Happy",
        "family": "positive",
        "upper": "happy",
        "resting_mouth": "smile",
        "speak_half": "talk_half",
        "speak_wide": "smile_open",
        "strong_wide": "smile_open",
        "blink_gap_ms": [2400, 4600],
        "blink_dur_ms": 120,
        "preview_clip": "PC_HappyLaugh",
        "idle_clip": "PC_IdlePositive",
        "sample_line": "*grins warmly* Hey! Look who actually made it back in one piece!",
    },
    {
        "id": "grateful",
        "label": "Grateful",
        "family": "positive",
        "upper": "grateful",
        "resting_mouth": "smile",
        "speak_half": "talk_half",
        "speak_wide": "smile_open",
        "strong_wide": "smile_open",
        "blink_gap_ms": [2800, 5400],
        "blink_dur_ms": 150,
        "preview_clip": "PC_GratefulHeart",
        "idle_clip": "PC_IdlePositive",
        "sample_line": "*exhales softly* Seriously, thank you. I do not think I would have made it without you.",
    },
    {
        "id": "flirty",
        "label": "Flirty",
        "family": "positive",
        "upper": "flirty",
        "resting_mouth": "smirk",
        "speak_half": "talk_half",
        "speak_wide": "smile_open",
        "strong_wide": "smile_open",
        "blink_gap_ms": [3000, 5800],
        "blink_dur_ms": 190,
        "preview_clip": "PC_FlirtyTilt",
        "idle_clip": "PC_IdlePositive",
        "sample_line": "*tilts head with a lingering look* Well now... didn't expect company this good out here.",
    },
    {
        "id": "proud",
        "label": "Proud",
        "family": "positive",
        "upper": "proud",
        "resting_mouth": "smirk",
        "speak_half": "talk_half",
        "speak_wide": "talk_wide",
        "strong_wide": "smile_open",
        "blink_gap_ms": [2800, 5500],
        "blink_dur_ms": 130,
        "preview_clip": "PC_ProudChinUp",
        "idle_clip": "PC_IdlePositive",
        "sample_line": "Cleared the whole block myself. Told you we could hold this street!",
    },
    {
        "id": "sad",
        "label": "Sad",
        "family": "vulnerable",
        "upper": "sad",
        "resting_mouth": "frown",
        "speak_half": "frown_open",
        "speak_wide": "frown_open",
        "strong_wide": "frown_open",
        "blink_gap_ms": [3200, 6200],
        "blink_dur_ms": 230,
        "preview_clip": "PC_SadSigh",
        "idle_clip": "PC_IdleVulnerable",
        "sample_line": "*lowers gaze* We lost them back at the highway... nothing left to go back for.",
    },
    {
        "id": "afraid",
        "label": "Afraid",
        "family": "vulnerable",
        "upper": "afraid",
        "resting_mouth": "tense_o",
        "speak_half": "frown_open",
        "speak_wide": "gasp",
        "strong_wide": "gasp",
        "blink_gap_ms": [1200, 2600],
        "blink_dur_ms": 100,
        "preview_clip": "PC_AfraidFlinch",
        "idle_clip": "PC_IdleVulnerable",
        "sample_line": "*shivers and glances back* Wait... did you hear that? Something is scratching at the kitchen door!",
    },
    {
        "id": "guilty",
        "label": "Guilty",
        "family": "vulnerable",
        "upper": "guilty",
        "resting_mouth": "frown",
        "speak_half": "talk_half",
        "speak_wide": "frown_open",
        "strong_wide": "frown_open",
        "blink_gap_ms": [1800, 3600],
        "blink_dur_ms": 170,
        "preview_clip": "PC_GuiltyDowncast",
        "idle_clip": "PC_IdleVulnerable",
        "sample_line": "*rubs neck awkwardly* Look, I messed up... I should have checked the latch before dark.",
    },
    {
        "id": "annoyed",
        "label": "Annoyed",
        "family": "aversive",
        "upper": "annoyed",
        "resting_mouth": "scowl",
        "speak_half": "talk_half",
        "speak_wide": "grit_open",
        "strong_wide": "grit_open",
        "blink_gap_ms": [3000, 6000],
        "blink_dur_ms": 210,
        "preview_clip": "PC_AnnoyedTilt",
        "idle_clip": "PC_IdleAversive",
        "sample_line": "*pinches bridge of nose* Are we seriously doing this again right now?",
    },
    {
        "id": "angry",
        "label": "Angry",
        "family": "aversive",
        "upper": "angry",
        "resting_mouth": "scowl",
        "speak_half": "grit_open",
        "speak_wide": "talk_wide",
        "strong_wide": "shout",
        "blink_gap_ms": [3600, 7200],
        "blink_dur_ms": 110,
        "preview_clip": "PC_AngryPoint",
        "idle_clip": "PC_IdleAversive",
        "sample_line": "*glares fiercely* You left the gate wide open! Are you trying to get us all killed out here?!",
    },
    {
        "id": "disgust",
        "label": "Disgust",
        "family": "aversive",
        "upper": "disgust",
        "resting_mouth": "sneer",
        "speak_half": "grit_open",
        "speak_wide": "talk_wide",
        "strong_wide": "gag",
        "blink_gap_ms": [2500, 5000],
        "blink_dur_ms": 160,
        "preview_clip": "PC_DisgustWaveOff",
        "idle_clip": "PC_IdleAversive",
        "sample_line": "*waves hand in front of face* Ugh, get that rotten mess away from me!",
    },
    {
        "id": "suspicious",
        "label": "Suspicious",
        "family": "aversive",
        "upper": "suspicious",
        "resting_mouth": "flat",
        "speak_half": "talk_half",
        "speak_wide": "talk_wide",
        "strong_wide": "grit_open",
        "blink_gap_ms": [3400, 6600],
        "blink_dur_ms": 150,
        "preview_clip": "PC_SuspiciousCant",
        "idle_clip": "PC_IdleAversive",
        "sample_line": "*narrows eyes* Funny story... how exactly did you end up with that radio?",
    },
)

FEELING_MAP: dict[str, dict[str, Any]] = {f["id"]: f for f in CANONICAL_FEELINGS}

# 12 Animated Multi-Beat Physical & Vocal Reflex Micro-Sequences
# 1:1 with PsychopatzVoiceCatalog + CoreGestures + CoreEmotions + Puppet Opera
REFLEX_SEQUENCES: tuple[dict[str, Any], ...] = (
    {
        "id": "yawn",
        "label": "Yawn",
        "triggers": ["idle.yawn", "mood.bored"],
        "preview_clip": "Bob_EmoteYawn",
        "sustained": False,
        "beats": [
            {"dur_ms": 280, "upper": "drowsy", "blink": None, "mouth": "talk_half"},
            {"dur_ms": 1050, "upper": "drowsy", "blink": "blink", "mouth": "yawn"},
            {"dur_ms": 340, "upper": "drowsy", "blink": None, "mouth": "talk_half"},
        ],
    },
    {
        "id": "sneeze",
        "label": "Achoo!",
        "triggers": ["respiratory.sneeze_light", "respiratory.sneeze_heavy"],
        "preview_clip": "PC_DisgustRecoil",
        "sustained": False,
        "beats": [
            {"dur_ms": 320, "upper": "afraid", "blink": None, "mouth": "gasp"},
            {"dur_ms": 420, "upper": "disgust", "blink": "squeeze", "mouth": "sneeze"},
            {"dur_ms": 260, "upper": "annoyed", "blink": "blink", "mouth": "neutral"},
        ],
    },
    {
        "id": "cough",
        "label": "Cough",
        "triggers": ["respiratory.cough", "respiratory.muffled_cough"],
        "preview_clip": "PC_DisgustRecoil",
        "sustained": False,
        "beats": [
            {"dur_ms": 220, "upper": "annoyed", "blink": "squeeze", "mouth": "cough"},
            {"dur_ms": 140, "upper": "annoyed", "blink": None, "mouth": "talk_half"},
            {"dur_ms": 260, "upper": "disgust", "blink": "squeeze", "mouth": "cough"},
            {"dur_ms": 180, "upper": "annoyed", "blink": None, "mouth": "neutral"},
        ],
    },
    {
        "id": "pain",
        "label": "Pain / Wince",
        "triggers": ["injury.*", "combat.attack_heavy", "effort.corpse_high"],
        "preview_clip": "PC_AfraidFlinch",
        "sustained": False,
        "beats": [
            {"dur_ms": 520, "upper": "angry", "blink": "squeeze", "mouth": "grit_open"},
            {"dur_ms": 260, "upper": "sad", "blink": None, "mouth": "frown_open"},
        ],
    },
    {
        "id": "shout",
        "label": "Shout",
        "triggers": ["social.shout", "emotion.angry.v4", "death.*"],
        "preview_clip": "Bob_EmoteShout",
        "sustained": False,
        "beats": [
            {"dur_ms": 140, "upper": "angry", "blink": None, "mouth": "grit_open"},
            {"dur_ms": 620, "upper": "angry", "blink": None, "mouth": "shout"},
            {"dur_ms": 220, "upper": "angry", "blink": None, "mouth": "grit_open"},
        ],
    },
    {
        "id": "gasp",
        "label": "Gasp / Startle",
        "triggers": ["combat.startle", "reaction.freeze", "emotion.afraid.v4"],
        "preview_clip": "Bob_EmoteSpooked",
        "sustained": False,
        "beats": [
            {"dur_ms": 560, "upper": "afraid", "blink": None, "mouth": "gasp"},
            {"dur_ms": 340, "upper": "afraid", "blink": None, "mouth": "tense_o"},
        ],
    },
    {
        "id": "cry",
        "label": "Sob / Cry",
        "triggers": ["emotion.sad.v2", "emotion.sad.v4", "mood.sad"],
        "preview_clip": "PNC_CryStandingQuiet",
        "sustained": False,
        "beats": [
            {"dur_ms": 420, "upper": "sad", "blink": "squeeze", "mouth": "frown_open"},
            {"dur_ms": 300, "upper": "sad", "blink": None, "mouth": "frown"},
            {"dur_ms": 480, "upper": "sad", "blink": "squeeze", "mouth": "frown_open"},
            {"dur_ms": 320, "upper": "sad", "blink": None, "mouth": "frown"},
        ],
    },
    {
        "id": "laugh",
        "label": "Laugh",
        "triggers": ["emotion.happy.v3", "emotion.happy.v4", "reaction.clap"],
        "preview_clip": "PC_HappyLaugh",
        "sustained": False,
        "beats": [
            {"dur_ms": 240, "upper": "happy", "blink": "squeeze", "mouth": "smile_open"},
            {"dur_ms": 150, "upper": "happy", "blink": None, "mouth": "smile"},
            {"dur_ms": 260, "upper": "happy", "blink": "squeeze", "mouth": "smile_open"},
            {"dur_ms": 150, "upper": "happy", "blink": None, "mouth": "smile"},
            {"dur_ms": 280, "upper": "happy", "blink": "squeeze", "mouth": "smile_open"},
        ],
    },
    {
        "id": "kiss",
        "label": "Kiss / Pout",
        "triggers": ["emotion.flirty.v4", "social.kiss"],
        "preview_clip": "PC_FlirtyBlowKiss",
        "sustained": False,
        "beats": [
            {"dur_ms": 260, "upper": "flirty", "blink": None, "mouth": "kiss"},
            {"dur_ms": 580, "upper": "flirty", "blink": "blink", "mouth": "kiss"},
            {"dur_ms": 340, "upper": "flirty", "blink": None, "mouth": "smile"},
        ],
    },
    {
        "id": "gag",
        "label": "Gag / Vomit",
        "triggers": ["action.vomit", "emotion.disgust.v4"],
        "preview_clip": "Bob_EmoteSmellGag",
        "sustained": False,
        "beats": [
            {"dur_ms": 260, "upper": "disgust", "blink": None, "mouth": "sneer"},
            {"dur_ms": 620, "upper": "disgust", "blink": "squeeze", "mouth": "gag"},
            {"dur_ms": 280, "upper": "disgust", "blink": None, "mouth": "sneer"},
        ],
    },
    {
        "id": "shiver",
        "label": "Shiver",
        "triggers": ["mood.shiver", "emotion.afraid.v2"],
        "preview_clip": "Bob_EmoteShiver",
        "sustained": False,
        "beats": [
            {"dur_ms": 200, "upper": "afraid", "blink": None, "mouth": "grit_open"},
            {"dur_ms": 180, "upper": "afraid", "blink": "squeeze", "mouth": "tense_o"},
            {"dur_ms": 220, "upper": "afraid", "blink": None, "mouth": "grit_open"},
            {"dur_ms": 200, "upper": "afraid", "blink": "squeeze", "mouth": "tense_o"},
            {"dur_ms": 220, "upper": "afraid", "blink": None, "mouth": "grit_open"},
        ],
    },
    {
        "id": "sleep",
        "label": "Sleep",
        "triggers": ["action.sleep"],
        "preview_clip": "PC_IdleCalm",
        "sustained": True,
        "beats": [
            {"dur_ms": 4000, "upper": "drowsy", "blink": "blink", "mouth": "neutral"},
        ],
    },
)

REFLEX_MAP: dict[str, dict[str, Any]] = {r["id"]: r for r in REFLEX_SEQUENCES}

# 4 Looping Consumable & Action Facial Activities (NPC Scenes + Local Player AnimVars)
ACTIVITY_SEQUENCES: tuple[dict[str, Any], ...] = (
    {
        "id": "eat",
        "label": "Eat / Chew",
        "loop": True,
        "triggers": ["survival.eat.inventory", "PerformingAction=eat"],
        "preview_clip": "Bob_Idle",
        "beats": [
            {"dur_ms": 240, "upper": None, "blink": None, "mouth": "talk_half"},
            {"dur_ms": 280, "upper": None, "blink": None, "mouth": "chew"},
            {"dur_ms": 220, "upper": None, "blink": None, "mouth": "vis_m"},
            {"dur_ms": 260, "upper": None, "blink": None, "mouth": "chew"},
        ],
    },
    {
        "id": "drink",
        "label": "Drink / Sip",
        "loop": True,
        "triggers": ["survival.drink.inventory", "survival.drink.world", "PerformingAction=drink"],
        "preview_clip": "Bob_DrinkFromBottle",
        "beats": [
            {"dur_ms": 340, "upper": None, "blink": None, "mouth": "kiss"},
            {"dur_ms": 420, "upper": None, "blink": None, "mouth": "vis_o"},
            {"dur_ms": 260, "upper": None, "blink": "blink", "mouth": "vis_m"},
            {"dur_ms": 240, "upper": None, "blink": None, "mouth": "neutral"},
        ],
    },
    {
        "id": "smoke",
        "label": "Smoke",
        "loop": True,
        "triggers": ["FoodType=cigarettes", "FoodType=pipe", "action.smoke"],
        "preview_clip": "Bob_IdleSmoke",
        "beats": [
            {"dur_ms": 520, "upper": "drowsy", "blink": None, "mouth": "kiss"},
            {"dur_ms": 480, "upper": "drowsy", "blink": "blink", "mouth": "vis_m"},
            {"dur_ms": 720, "upper": None, "blink": None, "mouth": "vis_o"},
            {"dur_ms": 480, "upper": None, "blink": None, "mouth": "neutral"},
        ],
    },
    {
        "id": "pills",
        "label": "Take Pills",
        "loop": False,
        "triggers": ["PerformingAction=takepills"],
        "preview_clip": "Bob_Idle",
        "beats": [
            {"dur_ms": 280, "upper": None, "blink": None, "mouth": "talk_wide"},
            {"dur_ms": 300, "upper": None, "blink": "blink", "mouth": "vis_m"},
            {"dur_ms": 240, "upper": None, "blink": None, "mouth": "neutral"},
        ],
    },
)

STAGE_REFLEX_HINTS: tuple[tuple[str, str], ...] = (
    ("sneez", "sneeze"),
    ("achoo", "sneeze"),
    ("cough", "cough"),
    ("yawn", "yawn"),
    ("laugh", "laugh"),
    ("chuckl", "laugh"),
    ("giggl", "laugh"),
    ("sob", "cry"),
    ("weep", "cry"),
    ("cries", "cry"),
    ("crying", "cry"),
    ("winc", "pain"),
    ("groan", "pain"),
    ("flinch", "gasp"),
    ("gasp", "gasp"),
    ("shiver", "shiver"),
    ("trembl", "shiver"),
    ("gag", "gag"),
    ("retch", "gag"),
    ("kiss", "kiss"),
    ("shout", "shout"),
    ("yell", "shout"),
)

# Fallback vanilla palettes (when Steam vanilla PNGs are unavailable)
_FALLBACK_PALETTES: dict[tuple[str, int], dict[str, RGB]] = {
    ("male", 1): {"forehead": (248, 224, 185), "cheek": (251, 226, 186), "lid": (173, 136, 109), "brow": (116, 79, 61), "ulip": (205, 171, 136), "llip": (226, 189, 151)},
    ("male", 2): {"forehead": (236, 198, 139), "cheek": (240, 202, 142), "lid": (164, 112, 77), "brow": (104, 68, 46), "ulip": (196, 144, 97), "llip": (219, 162, 109)},
    ("male", 3): {"forehead": (204, 165, 116), "cheek": (207, 168, 119), "lid": (148, 99, 60), "brow": (92, 59, 36), "ulip": (175, 130, 83), "llip": (190, 145, 96)},
    ("male", 4): {"forehead": (131, 92, 59), "cheek": (133, 94, 61), "lid": (75, 48, 30), "brow": (48, 28, 17), "ulip": (96, 65, 40), "llip": (111, 75, 46)},
    ("male", 5): {"forehead": (89, 65, 35), "cheek": (90, 66, 36), "lid": (52, 32, 17), "brow": (31, 16, 9), "ulip": (67, 44, 23), "llip": (76, 51, 27)},
    ("female", 1): {"forehead": (253, 227, 183), "cheek": (255, 229, 184), "lid": (217, 184, 150), "brow": (135, 96, 72), "ulip": (206, 166, 125), "llip": (240, 198, 154)},
    ("female", 2): {"forehead": (241, 200, 143), "cheek": (244, 203, 145), "lid": (199, 155, 114), "brow": (118, 79, 54), "ulip": (189, 135, 88), "llip": (226, 170, 115)},
    ("female", 3): {"forehead": (203, 164, 114), "cheek": (206, 166, 116), "lid": (177, 133, 88), "brow": (102, 68, 42), "ulip": (161, 111, 68), "llip": (190, 145, 97)},
    ("female", 4): {"forehead": (135, 93, 61), "cheek": (137, 94, 63), "lid": (100, 67, 44), "brow": (58, 36, 22), "ulip": (86, 55, 34), "llip": (114, 75, 48)},
    ("female", 5): {"forehead": (90, 63, 33), "cheek": (91, 64, 34), "lid": (67, 46, 25), "brow": (38, 22, 12), "ulip": (60, 38, 20), "llip": (78, 51, 27)},
}


def _clamp_u8(v: float) -> int:
    return 0 if v <= 0 else (255 if v >= 255 else int(round(v)))


def _lerp_rgb(a: RGB, b: RGB, t: float) -> RGB:
    t = max(0.0, min(1.0, t))
    return (
        _clamp_u8(a[0] + (b[0] - a[0]) * t),
        _clamp_u8(a[1] + (b[1] - a[1]) * t),
        _clamp_u8(a[2] + (b[2] - a[2]) * t),
    )


def _scale_rgb(c: RGB, factor: float) -> RGB:
    return (_clamp_u8(c[0] * factor), _clamp_u8(c[1] * factor), _clamp_u8(c[2] * factor))


# ---------------------------------------------------------------------------
# Pure-Python RGBA PNG Reader / Writer
# ---------------------------------------------------------------------------


def _png_chunk(tag: bytes, payload: bytes) -> bytes:
    crc = zlib.crc32(tag + payload) & 0xFFFFFFFF
    return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)


def encode_png_rgba(width: int, height: int, rgba: bytearray | bytes) -> bytes:
    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(rgba[y * stride : (y + 1) * stride])
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=9)
    return (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", idat)
        + _png_chunk(b"IEND", b"")
    )


def decode_png_rgba(path: Path) -> tuple[int, int, bytearray]:
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"Not a PNG file: {path}")
    pos = 8
    w = h = bit_depth = color_type = 0
    idat = bytearray()
    while pos < len(data):
        length = struct.unpack(">I", data[pos : pos + 4])[0]
        ctype = data[pos + 4 : pos + 8]
        chunk = data[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            w, h, bit_depth, color_type, *_ = struct.unpack(">IIBBBBB", chunk)
        elif ctype == b"IDAT":
            idat.extend(chunk)
        elif ctype == b"IEND":
            break
    if bit_depth != 8 or color_type not in (2, 6):
        raise ValueError(f"Unsupported PNG format (bd={bit_depth}, ct={color_type}) in {path}")

    bpp = 4 if color_type == 6 else 3
    stride = w * bpp
    raw = zlib.decompress(bytes(idat))
    recon = bytearray(h * stride)
    p = 0
    for y in range(h):
        ft = raw[p]
        p += 1
        rs = y * stride
        for x in range(stride):
            v = raw[p]
            p += 1
            a = recon[rs + x - bpp] if x >= bpp else 0
            b = recon[rs - stride + x] if y > 0 else 0
            c = recon[rs - stride + x - bpp] if (x >= bpp and y > 0) else 0
            if ft == 0:
                r = v
            elif ft == 1:
                r = (v + a) & 255
            elif ft == 2:
                r = (v + b) & 255
            elif ft == 3:
                r = (v + ((a + b) >> 1)) & 255
            elif ft == 4:
                pa = abs(b - c)
                pb = abs(a - c)
                pc = abs(a + b - 2 * c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                r = (v + pr) & 255
            else:
                raise ValueError(f"Unknown PNG filter {ft} in {path}")
            recon[rs + x] = r

    if bpp == 4:
        return w, h, recon

    out = bytearray(w * h * 4)
    for idx in range(w * h):
        si = idx * 3
        di = idx * 4
        out[di] = recon[si]
        out[di + 1] = recon[si + 1]
        out[di + 2] = recon[si + 2]
        out[di + 3] = 255
    return w, h, out


class RgbaImage:
    def __init__(self, width: int = 256, height: int = 256, buf: bytearray | None = None) -> None:
        self.w = width
        self.h = height
        self.buf = buf if buf is not None else bytearray(width * height * 4)

    def get_px(self, x: int, y: int) -> RGBA:
        x = max(0, min(self.w - 1, x))
        y = max(0, min(self.h - 1, y))
        i = (y * self.w + x) * 4
        return (self.buf[i], self.buf[i + 1], self.buf[i + 2], self.buf[i + 3])

    def set_px(self, x: int, y: int, color: RGB, alpha: int = 255) -> None:
        if x < 0 or x >= self.w or y < 0 or y >= self.h:
            return
        i = (y * self.w + x) * 4
        self.buf[i] = _clamp_u8(color[0])
        self.buf[i + 1] = _clamp_u8(color[1])
        self.buf[i + 2] = _clamp_u8(color[2])
        self.buf[i + 3] = _clamp_u8(alpha)

    def over_px(self, x: int, y: int, color: RGB, alpha: int = 255) -> None:
        """Porter-Duff source-over onto existing RGBA pixel."""
        if x < 0 or x >= self.w or y < 0 or y >= self.h or alpha <= 0:
            return
        i = (y * self.w + x) * 4
        sa = min(255, max(0, int(alpha))) / 255.0
        da = self.buf[i + 3] / 255.0
        out_a = sa + da * (1.0 - sa)
        if out_a <= 1e-6:
            return
        inv = da * (1.0 - sa)
        self.buf[i] = _clamp_u8((color[0] * sa + self.buf[i] * inv) / out_a)
        self.buf[i + 1] = _clamp_u8((color[1] * sa + self.buf[i + 1] * inv) / out_a)
        self.buf[i + 2] = _clamp_u8((color[2] * sa + self.buf[i + 2] * inv) / out_a)
        self.buf[i + 3] = _clamp_u8(out_a * 255.0)

    def blend_over(self, overlay: RgbaImage) -> RgbaImage:
        out = bytearray(self.buf)
        for i in range(0, len(out), 4):
            sa = overlay.buf[i + 3]
            if sa == 0:
                continue
            if sa == 255:
                out[i] = overlay.buf[i]
                out[i + 1] = overlay.buf[i + 1]
                out[i + 2] = overlay.buf[i + 2]
                out[i + 3] = 255
            else:
                a = sa / 255.0
                inv = 1.0 - a
                out[i] = _clamp_u8(overlay.buf[i] * a + out[i] * inv)
                out[i + 1] = _clamp_u8(overlay.buf[i + 1] * a + out[i + 1] * inv)
                out[i + 2] = _clamp_u8(overlay.buf[i + 2] * a + out[i + 2] * inv)
                out[i + 3] = _clamp_u8(sa + out[i + 3] * inv)
        return RgbaImage(self.w, self.h, out)

    def non_transparent_bbox(self) -> tuple[int, int, int, int, int] | None:
        xs: list[int] = []
        ys: list[int] = []
        for y in range(self.h):
            for x in range(self.w):
                if self.buf[(y * self.w + x) * 4 + 3] > 0:
                    xs.append(x)
                    ys.append(y)
        if not xs:
            return None
        return (min(xs), min(ys), max(xs), max(ys), len(xs))

    def save_png(self, path: Path) -> Path:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(encode_png_rgba(self.w, self.h, self.buf))
        return path


# ---------------------------------------------------------------------------
# Path Resolution & Indexing
# ---------------------------------------------------------------------------


def resolve_face_assets_root(cfg: StudioConfig | None = None) -> Path:
    repo_root = Path(__file__).resolve().parents[3]
    core_cand = repo_root / "Contents" / "mods" / "PsychopatzCore" / "common" / "media" / "textures" / "Body" / "PC_Faces"
    if (repo_root / "Contents" / "mods" / "PsychopatzCore").is_dir():
        return core_cand

    cfg = cfg or discover_config()
    if cfg.workshop_root:
        ws_cand = cfg.workshop_root / "psychopatzCore" / "Contents" / "mods" / "PsychopatzCore" / "common" / "media" / "textures" / "Body" / "PC_Faces"
        if (cfg.workshop_root / "psychopatzCore").is_dir():
            return ws_cand

    return (cfg.preview_dir.parent / "PC_Faces").resolve()


def normalize_body(body: str) -> str:
    return "female" if (body or "").strip().lower().startswith("f") else "male"


def normalize_tone(tone: int | str) -> int:
    try:
        t = int(tone)
    except (TypeError, ValueError):
        t = 1
    return max(1, min(5, t))


def normalize_layer_and_variant(
    layer: str | None = None,
    variant: str | None = None,
    legacy_kind: str | None = None,
) -> tuple[str, str]:
    """Normalize (layer, variant) with backward-compatibility for legacy `kind` query param."""
    if legacy_kind and not layer:
        k = legacy_kind.strip().lower().replace("-", "_")
        if k in ("blink", "eye", "eyes"):
            return ("blink", "blink")
        if k in ("squeeze", "wince"):
            return ("blink", "squeeze")
        if k in ("mouth_half", "half", "mouthhalf"):
            return ("mouth", "talk_half")
        if k in ("mouth_wide", "wide", "mouthwide", "open", "mouth"):
            return ("mouth", "talk_wide")
        if k in MOUTH_VARIANTS:
            return ("mouth", k)
        if k in UPPER_VARIANTS:
            return ("upper", k)
        raise ValueError(f"Unsupported face overlay kind: {legacy_kind!r}")

    lyr = (layer or "").strip().lower()
    if lyr not in LAYER_VARIANTS:
        raise ValueError(f"Unsupported face layer: {layer!r} (expected upper|blink|mouth)")
    var = (variant or "").strip().lower().replace("-", "_")
    # Convenience aliases
    if lyr == "mouth":
        if var == "half":
            var = "talk_half"
        elif var == "wide":
            var = "talk_wide"
        elif var == "closed":
            var = "neutral"
    if var not in LAYER_VARIANTS[lyr]:
        raise ValueError(f"Unsupported variant {variant!r} for layer {lyr!r}")
    return (lyr, var)


def get_face_overlay_path(
    body: str,
    tone: int | str,
    layer: str,
    variant: str,
    cfg: StudioConfig | None = None,
    output_root: Path | None = None,
) -> Path:
    b = normalize_body(body)
    t = normalize_tone(tone)
    lyr, var = normalize_layer_and_variant(layer=layer, variant=variant)
    root = output_root or resolve_face_assets_root(cfg)
    gdir = "F" if b == "female" else "M"
    return root / gdir / _LAYER_DIR_MAP[lyr] / f"{var}_{t}.png"


def get_base_texture_index(layer: str, variant: str, tone: int) -> int:
    """Deterministic 0-based ClothingItem <m_BaseTextures> index: variant_idx * 5 + (tone - 1)."""
    lyr, var = normalize_layer_and_variant(layer=layer, variant=variant)
    t = normalize_tone(tone)
    idx = LAYER_VARIANTS[lyr].index(var)
    return idx * 5 + (t - 1)


def get_vanilla_body_texture_path(
    body: str,
    tone: int | str = 1,
    skin: str = "human",
    cfg: StudioConfig | None = None,
) -> Path | None:
    cfg = cfg or discover_config()
    if not cfg.pz_media_dir:
        return None
    b = normalize_body(body)
    t = normalize_tone(tone)
    sk = (skin or "human").strip().lower()
    if sk == "zombie":
        fname = f"F_ZedBody0{t}.png" if b == "female" else f"M_ZedBody0{t}.png"
    else:
        fname = f"FemaleBody0{t}.png" if b == "female" else f"MaleBody0{t}.png"
    cand = cfg.pz_media_dir / "textures" / "Body" / fname
    return cand if cand.is_file() else None


# ---------------------------------------------------------------------------
# Tone-Adaptive Contrast-Safe Face Palette Extraction
# ---------------------------------------------------------------------------


@dataclass(frozen=True)
class FacePalette:
    tone: int
    forehead: RGB
    cheek: RGB
    chin: RGB
    lid_upper: RGB
    lid_lower: RGB
    socket_shade: RGB
    brow_main: RGB
    brow_soft: RGB
    lash: RGB
    crease: RGB
    sclera: RGB
    pupil: RGB
    blush: RGB
    tear: RGB
    upper_lip: RGB
    lower_lip: RGB
    lip_line: RGB
    mouth_dark: RGB
    mouth_deep: RGB
    teeth: RGB
    tongue: RGB
    kiss_lip: RGB


def _avg_rgb(img: RgbaImage, coords: list[tuple[int, int]]) -> RGB:
    r = g = b = 0
    for x, y in coords:
        px = img.get_px(x, y)
        r += px[0]
        g += px[1]
        b += px[2]
    n = max(1, len(coords))
    return (_clamp_u8(r / n), _clamp_u8(g / n), _clamp_u8(b / n))


def extract_face_palette(body: str, tone: int, base_img: RgbaImage | None) -> FacePalette:
    b = normalize_body(body)
    t = normalize_tone(tone)

    if base_img is not None:
        forehead = _avg_rgb(base_img, [(125, 28), (126, 28), (128, 28), (130, 28)])
        cheek = _avg_rgb(base_img, [(120, 39), (121, 40), (134, 40), (135, 39)])
        chin = _avg_rgb(base_img, [(125, 50), (127, 50), (128, 50), (130, 50)])
        lid_sample = _avg_rgb(base_img, [(121, 32), (122, 32), (133, 32), (134, 32)])
        under_eye = _avg_rgb(base_img, [(121, 36), (122, 36), (133, 36), (134, 36)])
        brow_sample = _avg_rgb(base_img, [(121, 31), (122, 31), (133, 31), (134, 31)])
        ulip_y = 45 if b == "female" else 46
        llip_y = 47 if b == "female" else 48
        ulip = _avg_rgb(base_img, [(126, ulip_y), (127, ulip_y), (128, ulip_y), (129, ulip_y)])
        llip = _avg_rgb(base_img, [(126, llip_y), (127, llip_y), (128, llip_y), (129, llip_y)])
    else:
        fb = _FALLBACK_PALETTES[(b, t)]
        forehead = fb["forehead"]
        cheek = fb["cheek"]
        chin = cheek
        lid_sample = fb["lid"]
        under_eye = _lerp_rgb(cheek, lid_sample, 0.25)
        brow_sample = fb["brow"]
        ulip = fb["ulip"]
        llip = fb["llip"]

    lum = (0.299 * cheek[0] + 0.587 * cheek[1] + 0.114 * cheek[2]) / 255.0
    dark_tone_boost = max(0.0, (0.55 - lum) / 0.55)  # 0 on light tones, ~0.55 on tone 5

    lid_upper = _lerp_rgb(lid_sample, cheek, 0.36 if b == "male" else 0.44)
    lid_lower = _lerp_rgb(under_eye, cheek, 0.52)
    socket_shade = _lerp_rgb(cheek, lid_sample, 0.55)

    # Bold contrast-floored brows so all 12 expressions read clearly on tones 1..5
    brow_raw = _lerp_rgb(brow_sample, (44, 28, 20), 0.42 if b == "male" else 0.34)
    brow_main = _scale_rgb(brow_raw, 0.68 if t <= 3 else 0.48)
    brow_soft = _lerp_rgb(brow_main, forehead, 0.42)

    lash = _scale_rgb(brow_main, 0.65)
    crease = _scale_rgb(_lerp_rgb(lid_sample, brow_main, 0.45), 0.62 if t <= 3 else 0.45)

    # Crisp sclera & pupil for afraid / wide-eyed expressions (clearly visible on tone 5 too)
    sclera = _lerp_rgb((242, 240, 236), cheek, 0.10)
    pupil = (12, 9, 9)

    # Warm cheek blush (scaled so it glows gently on tone 1 and stays richly warm on tone 5)
    blush = _lerp_rgb(cheek, (218, 92, 96) if t <= 3 else (176, 68, 66), 0.40 + 0.14 * dark_tone_boost)

    # Cool glistening tear sheen for sad / sobbing
    tear = _lerp_rgb((196, 224, 245), cheek, 0.25 if t <= 3 else 0.35)

    # Expressive lips & mouth interior with contrast floor for darker tones
    upper_lip = _lerp_rgb(ulip, (148, 72, 68), 0.24 if b == "female" else 0.14)
    lower_lip = _lerp_rgb(llip, (176, 102, 92), 0.22 if b == "female" else 0.12)
    lip_line = _scale_rgb(_lerp_rgb(upper_lip, (52, 22, 22), 0.55), 0.72 if t <= 3 else 0.52)
    kiss_lip = _lerp_rgb(upper_lip, (188, 82, 88), 0.36 if b == "female" else 0.22)

    cav_scale = 0.52 + 0.48 * lum
    mouth_dark = (_clamp_u8(56 * cav_scale), _clamp_u8(18 * cav_scale), _clamp_u8(20 * cav_scale))
    mouth_deep = (_clamp_u8(26 * cav_scale), _clamp_u8(8 * cav_scale), _clamp_u8(11 * cav_scale))
    teeth = _lerp_rgb((236, 228, 214), cheek, 0.14)
    tongue = _lerp_rgb((152, 64, 66), mouth_dark, 0.26)

    return FacePalette(
        tone=t,
        forehead=forehead,
        cheek=cheek,
        chin=chin,
        lid_upper=lid_upper,
        lid_lower=lid_lower,
        socket_shade=socket_shade,
        brow_main=brow_main,
        brow_soft=brow_soft,
        lash=lash,
        crease=crease,
        sclera=sclera,
        pupil=pupil,
        blush=blush,
        tear=tear,
        upper_lip=upper_lip,
        lower_lip=lower_lip,
        lip_line=lip_line,
        mouth_dark=mouth_dark,
        mouth_deep=mouth_deep,
        teeth=teeth,
        tongue=tongue,
        kiss_lip=kiss_lip,
    )


# ---------------------------------------------------------------------------
# Layer 1: Upper Face Overlays (13 variants — clears baked brow & paints emotion)
# ---------------------------------------------------------------------------


def _clear_brow_band(img: RgbaImage, pal: FacePalette, body: str) -> None:
    """Smoothly skin-cover vanilla baked brows (y=29..33) so new brow curves read cleanly."""
    # Blend forehead (y=29) down to lid_upper/cheek (y=33) across x=116..139
    for y in range(29, 34):
        t = (y - 29) / 4.0
        skin_y = _lerp_rgb(pal.forehead, _lerp_rgb(pal.cheek, pal.lid_upper, 0.28), t)
        for x in range(116, 140):
            # Soft horizontal feather at outer edges (116, 117, 138, 139) and inner bridge
            if x in (116, 139):
                a = 110 if y in (30, 31, 32) else 60
            elif x in (117, 138):
                a = 210 if y in (30, 31, 32) else 140
            elif y == 29:
                a = 155
            elif y == 33:
                # Preserve iris/eye area at y=33 softly while clearing low male inner brows
                a = 220 if body == "male" else 145
            else:
                a = 255
            img.set_px(x, y, skin_y, a)


def _draw_brow_curve(
    img: RgbaImage,
    pts: list[tuple[int, float]],
    pal: FacePalette,
    thickness: float = 1.1,
    alpha_main: int = 250,
) -> None:
    """Draw a smooth anti-aliased eyebrow across integer x columns with fractional y."""
    for x, yf in pts:
        yi = int(round(yf))
        frac = yf - yi
        img.over_px(x, yi, pal.brow_main, alpha_main)
        if thickness >= 1.0:
            # Subtle 2nd vertical pixel to survive 256x256 bilinear softening
            sec_y = yi + 1 if frac >= 0 else yi - 1
            sec_a = int(alpha_main * (0.42 + min(0.38, abs(frac) * 0.7) + (thickness - 1.0) * 0.45))
            img.over_px(x, sec_y, pal.brow_soft, min(230, sec_a))


def _mirror_pts(left_pts: list[tuple[int, float]]) -> list[tuple[int, float]]:
    return [(255 - x, y) for x, y in left_pts]


def _add_cheek_blush(img: RgbaImage, pal: FacePalette, strength: float = 1.0) -> None:
    """Soft rosy glow on both cheeks (x=117..122 and 133..138, y=37..40)."""
    for cx in (119.5, 135.5):
        for y in range(37, 41):
            for x in range(116, 140):
                dx = (x - cx) / 3.2
                dy = (y - 38.4) / 1.8
                d2 = dx * dx + dy * dy
                if d2 < 1.0:
                    a = int(155 * strength * (1.0 - d2))
                    img.over_px(x, y, pal.blush, a)


def _add_half_lids(img: RgbaImage, pal: FacePalette, y_lash: int = 34, side: str = "both", heavy: bool = False) -> None:
    """Paint lowered upper eyelids covering the upper half of the eye."""
    sides = []
    if side in ("both", "left"):
        sides.append(range(120, 126))
    if side in ("both", "right"):
        sides.append(range(130, 136))
    for xs in sides:
        for x in xs:
            img.over_px(x, 33, pal.lid_upper, 245)
            if heavy:
                img.over_px(x, 34, pal.lid_upper, 235)
                img.over_px(x, 34, pal.lash, 165 if 121 <= x <= 124 or 131 <= x <= 134 else 90)
            else:
                img.over_px(x, y_lash - 1, pal.lid_upper, 230)
                img.over_px(x, y_lash, pal.lash, 210 if 121 <= x <= 124 or 131 <= x <= 134 else 110)


def _add_lower_squint(img: RgbaImage, pal: FacePalette, strength: float = 1.0) -> None:
    """Raise lower eyelid cheek slightly (for happy smile crinkle / disgust squint)."""
    for xs in (range(120, 126), range(130, 136)):
        for x in xs:
            edge = x in (120, 125, 130, 135)
            img.over_px(x, 35, pal.lid_lower, int((155 if edge else 230) * strength))
            img.over_px(x, 36, pal.socket_shade, int((80 if edge else 135) * strength))


def paint_upper_overlay(body: str, variant: str, pal: FacePalette) -> RgbaImage:
    """Paint one of the 13 Upper Face overlays (y=29..41, brows + eyes + cheeks)."""
    img = RgbaImage(256, 256)
    b = normalize_body(body)
    thick = 1.25 if b == "male" else 0.95
    _clear_brow_band(img, pal, b)

    if variant == "calm":
        # Relaxed level brows — removes MaleBody's baked scowl completely
        left = [(118, 31.3), (119, 31.0), (120, 30.8), (121, 30.7), (122, 30.7), (123, 30.8), (124, 30.9), (125, 31.1)]
        _draw_brow_curve(img, left, pal, thickness=thick, alpha_main=235)
        _draw_brow_curve(img, _mirror_pts(left), pal, thickness=thick, alpha_main=235)

    elif variant == "happy":
        # Cheerfully arched lifted brows + warm lower-lid smile crinkle + subtle rosy cheeks
        left = [(118, 31.0), (119, 30.4), (120, 30.0), (121, 29.8), (122, 29.9), (123, 30.1), (124, 30.4), (125, 30.8)]
        _draw_brow_curve(img, left, pal, thickness=thick, alpha_main=240)
        _draw_brow_curve(img, _mirror_pts(left), pal, thickness=thick, alpha_main=240)
        _add_lower_squint(img, pal, strength=0.85)
        _add_cheek_blush(img, pal, strength=0.65)

    elif variant == "grateful":
        # Warm soft slightly upturned inner brows + gentle eyes + warm cheek glow
        left = [(118, 31.3), (119, 30.8), (120, 30.5), (121, 30.3), (122, 30.2), (123, 30.1), (124, 30.0), (125, 30.2)]
        _draw_brow_curve(img, left, pal, thickness=thick, alpha_main=230)
        _draw_brow_curve(img, _mirror_pts(left), pal, thickness=thick, alpha_main=230)
        _add_lower_squint(img, pal, strength=0.60)
        _add_cheek_blush(img, pal, strength=0.80)

    elif variant == "flirty":
        # Sultry half-lidded eyes + cocked playful right brow + clear rosy blush
        left = [(118, 31.3), (119, 31.0), (120, 30.8), (121, 30.8), (122, 30.8), (123, 30.9), (124, 31.1), (125, 31.2)]
        right = [(137, 30.8), (136, 30.2), (135, 29.8), (134, 29.6), (133, 29.7), (132, 30.0), (131, 30.4), (130, 30.7)]
        _draw_brow_curve(img, left, pal, thickness=thick, alpha_main=240)
        _draw_brow_curve(img, right, pal, thickness=thick, alpha_main=245)
        _add_half_lids(img, pal, y_lash=34, side="both", heavy=False)
        _add_cheek_blush(img, pal, strength=1.05)

    elif variant == "proud":
        # High confident arched brows + crisp steady gaze
        left = [(118, 30.8), (119, 30.3), (120, 30.0), (121, 29.9), (122, 30.0), (123, 30.2), (124, 30.5), (125, 30.8)]
        _draw_brow_curve(img, left, pal, thickness=thick + 0.1, alpha_main=245)
        _draw_brow_curve(img, _mirror_pts(left), pal, thickness=thick + 0.1, alpha_main=245)
        # Subtle confident lid highlight
        for x in (121, 122, 123, 132, 133, 134):
            img.over_px(x, 32, pal.forehead, 120)

    elif variant == "sad":
        # Steeply upturned inner brows (/ \) + drooping outer lids + glistening tear sheen
        left = [(118, 32.3), (119, 32.0), (120, 31.7), (121, 31.3), (122, 30.8), (123, 30.4), (124, 30.0), (125, 29.8)]
        _draw_brow_curve(img, left, pal, thickness=thick, alpha_main=245)
        _draw_brow_curve(img, _mirror_pts(left), pal, thickness=thick, alpha_main=245)
        # Heavy sad outer upper-lid droop
        for x in (119, 120, 121, 134, 135, 136):
            img.over_px(x, 33, pal.lid_upper, 210)
            img.over_px(x, 34, pal.socket_shade, 110)
        # Subtle cool tear sheen below inner eyes (y=36..38)
        for tx in (122, 123, 132, 133):
            img.over_px(tx, 36, pal.tear, 180)
            img.over_px(tx, 37, pal.tear, 125)
        img.over_px(123, 38, pal.tear, 85)
        img.over_px(132, 38, pal.tear, 85)

    elif variant == "afraid":
        # High raised arched brows + wide-eyed visible bright sclera around compact dark pupils
        left = [(118, 30.4), (119, 29.8), (120, 29.4), (121, 29.2), (122, 29.2), (123, 29.4), (124, 29.7), (125, 30.1)]
        _draw_brow_curve(img, left, pal, thickness=thick, alpha_main=245)
        _draw_brow_curve(img, _mirror_pts(left), pal, thickness=thick, alpha_main=245)
        # Wide white sclera surrounding small sharp dark pupils (instantly reads as terror)
        for cx in (122, 133):
            for x in range(cx - 2, cx + 3):
                img.set_px(x, 33, pal.sclera, 200 if abs(x - cx) <= 1 else 130)
                img.set_px(x, 34, pal.sclera, 250 if abs(x - cx) <= 1 else 210)
                img.set_px(x, 35, pal.sclera, 215 if abs(x - cx) <= 1 else 135)
            # Crisp dark upper eye rim
            for x in range(cx - 2, cx + 3):
                img.over_px(x, 32, pal.crease, 175 if abs(x - cx) <= 1 else 110)
            # Compact tense centered pupil
            img.set_px(cx, 34, pal.pupil, 255)
            img.over_px(cx + (1 if cx == 122 else -1), 34, pal.pupil, 140)
            img.over_px(cx, 35, pal.pupil, 135)

    elif variant == "guilty":
        # Pinched upturned inner brows + sheepish heavy lids + embarrassed cheek blush
        left = [(118, 31.8), (119, 31.5), (120, 31.3), (121, 31.0), (122, 30.6), (123, 30.3), (124, 30.1), (125, 30.0)]
        _draw_brow_curve(img, left, pal, thickness=thick, alpha_main=235)
        _draw_brow_curve(img, _mirror_pts(left), pal, thickness=thick, alpha_main=235)
        _add_half_lids(img, pal, y_lash=34, side="both", heavy=False)
        _add_cheek_blush(img, pal, strength=0.95)

    elif variant == "annoyed":
        # Low flat unimpressed brows + deadpan half-closed flat eyelids
        left = [(118, 31.6), (119, 31.6), (120, 31.7), (121, 31.7), (122, 31.8), (123, 31.9), (124, 32.0), (125, 32.1)]
        _draw_brow_curve(img, left, pal, thickness=thick + 0.1, alpha_main=250)
        _draw_brow_curve(img, _mirror_pts(left), pal, thickness=thick + 0.1, alpha_main=250)
        _add_half_lids(img, pal, y_lash=34, side="both", heavy=True)

    elif variant == "angry":
        # Steep fierce V-slanted brows (\ /) + furrowed glabella crease + dark glare shadow
        left = [(117, 30.2), (118, 30.4), (119, 30.7), (120, 31.1), (121, 31.5), (122, 31.9), (123, 32.3), (124, 32.7), (125, 33.0), (126, 33.2)]
        _draw_brow_curve(img, left, pal, thickness=thick + 0.25, alpha_main=255)
        _draw_brow_curve(img, _mirror_pts(left), pal, thickness=thick + 0.25, alpha_main=255)
        # Subtle furrowed frown creases between brows (x=126..129, y=31..33)
        for y in (31, 32, 33):
            img.over_px(126, y, pal.socket_shade, 140)
            img.over_px(129, y, pal.socket_shade, 140)
            img.over_px(127, y, pal.socket_shade, 95)
            img.over_px(128, y, pal.socket_shade, 95)
        # Sharp angry brow shadow right above eyes
        for x in (120, 121, 122, 123, 124, 131, 132, 133, 134, 135):
            img.over_px(x, 33, pal.crease, 155)

    elif variant == "disgust":
        # Scrunched uneven brow + squinted eyes + soft natural skin-shaded bridge pinch (no harsh bars)
        left = [(118, 31.3), (119, 31.4), (120, 31.6), (121, 31.8), (122, 32.1), (123, 32.4), (124, 32.7), (125, 32.9)]
        right = [(137, 30.5), (136, 30.8), (135, 31.2), (134, 31.6), (133, 32.0), (132, 32.4), (131, 32.7), (130, 32.8)]
        _draw_brow_curve(img, left, pal, thickness=thick + 0.15, alpha_main=250)
        _draw_brow_curve(img, right, pal, thickness=thick + 0.15, alpha_main=250)
        _add_lower_squint(img, pal, strength=1.0)
        # Subtle squinted upper-outer lid tension
        for x in (120, 121, 122, 133, 134, 135):
            img.over_px(x, 33, pal.lid_upper, 195)
        # Very subtle warm skin-shadow pinch right between inner brows (y=32..34)
        img.over_px(127, 33, pal.socket_shade, 105)
        img.over_px(128, 33, pal.socket_shade, 105)
        img.over_px(127, 34, pal.socket_shade, 75)
        img.over_px(128, 34, pal.socket_shade, 75)
        # Soft scrunched cheek-side shadow beside the upper nose (never across the bridge)
        img.over_px(124, 38, pal.socket_shade, 85)
        img.over_px(131, 38, pal.socket_shade, 85)
        img.over_px(125, 39, pal.socket_shade, 65)
        img.over_px(130, 39, pal.socket_shade, 65)

    elif variant == "suspicious":
        # Classic asymmetrical skeptical look: left brow lowered & squinted, right brow arched high!
        left = [(118, 31.8), (119, 31.9), (120, 32.0), (121, 32.1), (122, 32.2), (123, 32.3), (124, 32.4), (125, 32.5)]
        right = [(137, 30.6), (136, 30.0), (135, 29.5), (134, 29.2), (133, 29.2), (132, 29.6), (131, 30.2), (130, 30.8)]
        _draw_brow_curve(img, left, pal, thickness=thick + 0.15, alpha_main=255)
        _draw_brow_curve(img, right, pal, thickness=thick + 0.1, alpha_main=255)
        _add_half_lids(img, pal, y_lash=34, side="left", heavy=True)
        # Subtle wide-alert highlight under the raised right brow
        for x in (131, 132, 133, 134):
            img.over_px(x, 31, pal.forehead, 145)

    elif variant == "drowsy":
        # Heavy drooping sleepy upper lids + low flat brows + tired under-eye shadows
        left = [(118, 31.8), (119, 31.6), (120, 31.5), (121, 31.5), (122, 31.6), (123, 31.7), (124, 31.9), (125, 32.0)]
        _draw_brow_curve(img, left, pal, thickness=thick, alpha_main=225)
        _draw_brow_curve(img, _mirror_pts(left), pal, thickness=thick, alpha_main=225)
        _add_half_lids(img, pal, y_lash=34, side="both", heavy=True)
        for xs in (range(120, 125), range(131, 136)):
            for x in xs:
                img.over_px(x, 36, pal.socket_shade, 165)

    return img


# ---------------------------------------------------------------------------
# Layer 2: Eye-Closure Overlays (2 variants — strictly y=33..36, preserves brows!)
# ---------------------------------------------------------------------------


def paint_blink_overlay(body: str, variant: str, pal: FacePalette) -> RgbaImage:
    """Paint relaxed `blink` or tight `squeeze` (> < wince) eye closure."""
    img = RgbaImage(256, 256)
    b = normalize_body(body)

    eye_pairs = (
        (119, 120, 121, 122, 123, 124, 125, 126),
        (136, 135, 134, 133, 132, 131, 130, 129),
    )

    if variant == "blink":
        for xs in eye_pairs:
            # y=33: closed upper eyelid skin cover
            for idx, x in enumerate(xs):
                if idx == 0:
                    img.set_px(x, 33, pal.lid_upper, 115)
                elif idx == 7:
                    img.set_px(x, 33, pal.lid_upper, 130)
                else:
                    col = _lerp_rgb(pal.lid_upper, pal.cheek, 0.14 if 2 <= idx <= 5 else 0.0)
                    img.set_px(x, 33, col, 248)
            # y=34: opaque cover over dark pupil pixels
            for idx, x in enumerate(xs):
                if idx == 0:
                    img.set_px(x, 34, pal.lid_lower, 165)
                elif idx == 7:
                    img.set_px(x, 34, pal.lid_lower, 185)
                else:
                    img.set_px(x, 34, _lerp_rgb(pal.lid_upper, pal.lid_lower, 0.45), 255)
            # y=35: crisp closed lash/crease curve
            for idx, x in enumerate(xs):
                if idx == 0:
                    img.set_px(x, 35, pal.lid_lower, 120)
                elif idx in (1, 6):
                    img.set_px(x, 35, _lerp_rgb(pal.lash, pal.lid_lower, 0.30), 225)
                elif 2 <= idx <= 5:
                    img.set_px(x, 35, pal.lash, 255)
                else:
                    img.set_px(x, 35, pal.lid_lower, 145)
            # y=36: soft lower feather
            for idx in (2, 3, 4, 5):
                img.set_px(xs[idx], 36, pal.lid_lower, 90)
    else:
        # `squeeze`: tight wincing > < eyes (sneeze, pain, sob, laugh, cough, gag)
        for xs in eye_pairs:
            # Skin cover across full eye socket y=33..35
            for y in (33, 34, 35):
                skin = pal.lid_upper if y == 33 else pal.lid_lower
                for idx, x in enumerate(xs):
                    a = 150 if idx in (0, 7) else 255
                    img.set_px(x, y, skin, a)
            # Bold chevron (> on left eye, < on right eye): pinches to y=34 at inner idx=5..6
            # Upper arm: (idx=1,y=33) -> (idx=3,y=33) -> (idx=5,y=34)
            # Lower arm: (idx=1,y=35) -> (idx=3,y=35) -> (idx=5,y=34)
            img.over_px(xs[1], 33, pal.crease, 210)
            img.over_px(xs[2], 33, pal.lash, 240)
            img.over_px(xs[3], 33, pal.lash, 250)
            img.over_px(xs[4], 34, pal.lash, 255)
            img.over_px(xs[5], 34, pal.lash, 255)
            img.over_px(xs[6], 34, pal.crease, 215)
            img.over_px(xs[1], 35, pal.crease, 200)
            img.over_px(xs[2], 35, pal.lash, 235)
            img.over_px(xs[3], 35, pal.lash, 250)
            # Subtle crow's-feet crinkle at outer edge
            img.over_px(xs[0], 34, pal.crease, 130 if b == "male" else 110)

    return img


# ---------------------------------------------------------------------------
# Layer 3: Mouth Overlays (20 variants — clears vanilla mouth & paints clean shape)
# ---------------------------------------------------------------------------


def _clear_mouth_patch(img: RgbaImage, pal: FacePalette) -> None:
    """Skin-clear the vanilla flat/scowling mouth (x=123..132, y=45..49) cleanly."""
    for y in range(45, 50):
        t = (y - 45) / 4.0
        skin = _lerp_rgb(pal.cheek, pal.chin, t)
        for x in range(123, 133):
            if x in (123, 132):
                a = 155 if 46 <= y <= 48 else 80
            elif y in (45, 49):
                a = 195
            else:
                a = 255
            img.set_px(x, y, skin, a)


def paint_mouth_overlay(body: str, variant: str, pal: FacePalette) -> RgbaImage:
    """Paint one of the 20 Mouth overlays (resting, emotive speaking, or reflex)."""
    img = RgbaImage(256, 256)
    b = normalize_body(body)
    _clear_mouth_patch(img, pal)
    # Center y reference (Female mouth sits ~0.5px higher, keep consistent legible rows)
    y0 = 46 if b == "female" else 46

    if variant == "neutral":
        # Soft relaxed natural closed lips
        for x in range(125, 131):
            img.over_px(x, y0, pal.upper_lip, 200 if 126 <= x <= 129 else 135)
            img.over_px(x, y0 + 1, pal.lip_line, 210 if 126 <= x <= 129 else 140)
            img.over_px(x, y0 + 2, pal.lower_lip, 185 if 126 <= x <= 129 else 110)

    elif variant == "smile":
        # Clear upturned warm smile: corners up at y=46, gentle dip across y=47
        img.over_px(124, 46, pal.lip_line, 215)
        img.over_px(131, 46, pal.lip_line, 215)
        img.over_px(125, 46, pal.upper_lip, 225)
        img.over_px(130, 46, pal.upper_lip, 225)
        for x in (126, 127, 128, 129):
            img.over_px(x, 46, pal.upper_lip, 215)
            img.over_px(x, 47, pal.lip_line, 245)
            img.over_px(x, 48, pal.lower_lip, 225)
        img.over_px(125, 47, pal.lip_line, 230)
        img.over_px(130, 47, pal.lip_line, 230)
        # Subtle warm smile dimples
        img.over_px(123, 46, pal.crease, 125)
        img.over_px(132, 46, pal.crease, 125)

    elif variant == "smirk":
        # Confident asymmetrical lift (right side x=130..131 raised to y=45..46)
        img.over_px(125, 47, pal.lip_line, 210)
        img.over_px(126, 47, pal.lip_line, 240)
        img.over_px(127, 47, pal.lip_line, 245)
        img.over_px(128, 47, pal.lip_line, 245)
        img.over_px(129, 46, pal.lip_line, 240)
        img.over_px(130, 46, pal.lip_line, 245)
        img.over_px(131, 45, pal.lip_line, 215)
        for x in (126, 127, 128, 129):
            img.over_px(x, 46, pal.upper_lip, 175)
            img.over_px(x, 48, pal.lower_lip, 195)
        img.over_px(130, 47, pal.lower_lip, 185)

    elif variant == "frown":
        # Sad/worried downturned arc: center high at y=46, corners pulled down to y=48
        for x in (126, 127, 128, 129):
            img.over_px(x, 45, pal.upper_lip, 185)
            img.over_px(x, 46, pal.lip_line, 245)
            img.over_px(x, 47, pal.lower_lip, 210)
        img.over_px(125, 47, pal.lip_line, 240)
        img.over_px(130, 47, pal.lip_line, 240)
        img.over_px(124, 48, pal.lip_line, 225)
        img.over_px(131, 48, pal.lip_line, 225)
        img.over_px(125, 48, pal.crease, 130)
        img.over_px(130, 48, pal.crease, 130)

    elif variant == "tense_o":
        # Worried tense small parted oval (resting afraid)
        for x in (126, 127, 128, 129):
            img.over_px(x, 45, pal.upper_lip, 210)
            img.over_px(x, 48, pal.lower_lip, 215)
        img.over_px(125, 46, pal.upper_lip, 185)
        img.over_px(130, 46, pal.upper_lip, 185)
        img.over_px(125, 47, pal.lip_line, 210)
        img.over_px(130, 47, pal.lip_line, 210)
        for x in (126, 127, 128, 129):
            img.set_px(x, 46, pal.mouth_dark, 240 if x in (126, 129) else 255)
            img.set_px(x, 47, pal.mouth_deep, 245 if x in (126, 129) else 255)

    elif variant == "scowl":
        # Stern heavy pressed downturn (angry / annoyed resting)
        for x in (125, 126, 127, 128, 129, 130):
            img.over_px(x, 46, pal.lip_line, 255 if 126 <= x <= 129 else 210)
            img.over_px(x, 47, pal.crease, 175 if 126 <= x <= 129 else 235)
        img.over_px(124, 47, pal.lip_line, 245)
        img.over_px(131, 47, pal.lip_line, 245)
        img.over_px(124, 48, pal.crease, 185)
        img.over_px(131, 48, pal.crease, 185)
        for x in (126, 127, 128, 129):
            img.over_px(x, 48, pal.lower_lip, 215)

    elif variant == "sneer":
        # Disgusted asymmetrical upper-lip curl showing tiny tooth glint on right side
        img.over_px(124, 48, pal.lip_line, 215)
        img.over_px(125, 47, pal.lip_line, 245)
        img.over_px(126, 47, pal.lip_line, 245)
        img.over_px(127, 46, pal.lip_line, 250)
        img.over_px(128, 45, pal.upper_lip, 235)
        img.over_px(129, 45, pal.upper_lip, 245)
        img.over_px(130, 45, pal.lip_line, 230)
        img.over_px(131, 46, pal.lip_line, 225)
        # Tiny bared tooth glint under curled right upper lip
        img.set_px(128, 46, pal.teeth, 235)
        img.set_px(129, 46, pal.teeth, 245)
        img.set_px(130, 46, pal.mouth_dark, 235)
        for x in (127, 128, 129, 130):
            img.over_px(x, 47, pal.lower_lip, 230)

    elif variant == "flat":
        # Tight skeptical straight pressed line (suspicious resting)
        for x in range(124, 132):
            img.over_px(x, 47, pal.lip_line, 250 if 125 <= x <= 130 else 190)
        for x in range(126, 130):
            img.over_px(x, 46, pal.upper_lip, 175)
            img.over_px(x, 48, pal.lower_lip, 185)

    elif variant == "talk_half":
        # Natural mid-syllable parted speaking mouth
        for x in (125, 126, 127, 128, 129, 130):
            img.over_px(x, 46, pal.upper_lip, 235 if 126 <= x <= 129 else 175)
            img.over_px(x, 48, pal.lower_lip, 230 if 126 <= x <= 129 else 165)
        img.set_px(125, 47, pal.mouth_dark, 225)
        for x in (126, 127, 128, 129):
            img.set_px(x, 47, pal.mouth_deep, 255)
        img.set_px(130, 47, pal.mouth_dark, 225)
        img.over_px(127, 46, pal.teeth, 110)
        img.over_px(128, 46, pal.teeth, 110)

    elif variant == "talk_wide":
        # Standard open vowel mouth with upper teeth & warm tongue
        for x in (125, 126, 127, 128, 129, 130):
            img.over_px(x, 45, pal.upper_lip, 235 if 126 <= x <= 129 else 160)
            img.over_px(x, 49, pal.lower_lip, 235 if 126 <= x <= 129 else 155)
        img.set_px(124, 46, pal.mouth_dark, 175)
        img.set_px(125, 46, pal.mouth_dark, 245)
        img.set_px(126, 46, _lerp_rgb(pal.teeth, pal.mouth_dark, 0.20), 255)
        img.set_px(127, 46, pal.teeth, 255)
        img.set_px(128, 46, pal.teeth, 255)
        img.set_px(129, 46, _lerp_rgb(pal.teeth, pal.mouth_dark, 0.20), 255)
        img.set_px(130, 46, pal.mouth_dark, 245)
        img.set_px(131, 46, pal.mouth_dark, 175)
        img.set_px(124, 47, pal.mouth_dark, 225)
        for x in range(125, 131):
            img.set_px(x, 47, pal.mouth_deep, 255)
        img.set_px(131, 47, pal.mouth_dark, 225)
        img.set_px(125, 48, pal.mouth_dark, 240)
        img.set_px(126, 48, pal.mouth_deep, 255)
        img.set_px(127, 48, pal.tongue, 255)
        img.set_px(128, 48, pal.tongue, 255)
        img.set_px(129, 48, pal.mouth_deep, 255)
        img.set_px(130, 48, pal.mouth_dark, 240)

    elif variant == "smile_open":
        # Cheerful laughing / happy open speaking mouth (upturned corners + bright teeth arch)
        img.over_px(123, 45, pal.crease, 140)
        img.over_px(132, 45, pal.crease, 140)
        img.set_px(124, 46, pal.mouth_dark, 230)
        img.set_px(131, 46, pal.mouth_dark, 230)
        for x in range(125, 131):
            img.over_px(x, 45, pal.upper_lip, 230 if 126 <= x <= 129 else 180)
            img.set_px(x, 46, pal.teeth if 126 <= x <= 129 else _lerp_rgb(pal.teeth, pal.mouth_dark, 0.28), 255)
            img.set_px(x, 47, pal.mouth_deep if 126 <= x <= 129 else pal.mouth_dark, 255)
        for x in (126, 127, 128, 129):
            img.set_px(x, 48, pal.tongue if x in (127, 128) else pal.mouth_dark, 245)
            img.over_px(x, 49, pal.lower_lip, 235)
        img.over_px(125, 48, pal.lower_lip, 210)
        img.over_px(130, 48, pal.lower_lip, 210)

    elif variant == "frown_open":
        # Sad / fearful downturned open mouth (center high at y=46, corners drooping to y=48)
        for x in (126, 127, 128, 129):
            img.over_px(x, 45, pal.upper_lip, 230)
            img.set_px(x, 46, pal.mouth_deep, 255)
            img.set_px(x, 47, pal.mouth_dark, 255)
            img.over_px(x, 48, pal.lower_lip, 220)
        img.set_px(125, 47, pal.mouth_deep, 245)
        img.set_px(130, 47, pal.mouth_deep, 245)
        img.set_px(124, 48, pal.mouth_dark, 235)
        img.set_px(131, 48, pal.mouth_dark, 235)
        img.over_px(125, 48, pal.mouth_dark, 240)
        img.over_px(130, 48, pal.mouth_dark, 240)
        img.over_px(125, 49, pal.lower_lip, 185)
        img.over_px(130, 49, pal.lower_lip, 185)

    elif variant == "grit_open":
        # Angry / pain / shiver clenched bared teeth bar
        for x in range(124, 132):
            img.over_px(x, 45, pal.lip_line, 235 if 125 <= x <= 130 else 170)
            img.over_px(x, 49, pal.lip_line, 235 if 125 <= x <= 130 else 170)
        img.set_px(124, 46, pal.mouth_dark, 235)
        img.set_px(131, 46, pal.mouth_dark, 235)
        img.set_px(124, 47, pal.mouth_dark, 245)
        img.set_px(131, 47, pal.mouth_dark, 245)
        img.set_px(124, 48, pal.mouth_dark, 220)
        img.set_px(131, 48, pal.mouth_dark, 220)
        for x in range(125, 131):
            img.set_px(x, 46, pal.teeth, 255)
            img.set_px(x, 47, _lerp_rgb(pal.teeth, pal.mouth_dark, 0.36), 255)
            img.set_px(x, 48, _lerp_rgb(pal.teeth, pal.mouth_dark, 0.14), 255)

    elif variant == "yawn":
        # Tall dropped-jaw yawning oval (y=44..50)
        for x in (126, 127, 128, 129):
            img.over_px(x, 44, pal.upper_lip, 225)
            img.over_px(x, 50, pal.lower_lip, 235)
        for y in (45, 46, 47, 48, 49):
            wide_row = y in (46, 47, 48)
            xs = range(125, 131) if wide_row else range(126, 130)
            for x in xs:
                is_edge = x in (min(xs), max(xs))
                if y == 49 and not is_edge:
                    col = pal.tongue
                elif y == 45 and not is_edge:
                    col = _lerp_rgb(pal.teeth, pal.mouth_dark, 0.45)
                else:
                    col = pal.mouth_dark if is_edge else pal.mouth_deep
                img.set_px(x, y, col, 255)

    elif variant == "sneeze":
        # Explosive "ACHOO!" grimace — retracted upper lip, wide burst opening
        for x in range(124, 132):
            img.over_px(x, 44, pal.crease, 175 if 125 <= x <= 130 else 110)
            img.over_px(x, 45, pal.upper_lip, 240 if 125 <= x <= 130 else 170)
        for x in range(124, 132):
            img.set_px(x, 46, pal.teeth if 125 <= x <= 130 else pal.mouth_dark, 255)
            img.set_px(x, 47, pal.mouth_deep if 125 <= x <= 130 else pal.mouth_dark, 255)
            img.set_px(x, 48, pal.tongue if 126 <= x <= 129 else pal.mouth_dark, 255)
        for x in range(125, 131):
            img.over_px(x, 49, pal.lower_lip, 240)

    elif variant == "cough":
        # Compact tense round coughing O
        for x in (126, 127, 128, 129):
            img.over_px(x, 45, pal.upper_lip, 230)
            img.over_px(x, 49, pal.lower_lip, 230)
        img.set_px(125, 46, pal.lip_line, 215)
        img.set_px(130, 46, pal.lip_line, 215)
        img.set_px(125, 47, pal.mouth_dark, 230)
        img.set_px(130, 47, pal.mouth_dark, 230)
        img.set_px(125, 48, pal.lip_line, 215)
        img.set_px(130, 48, pal.lip_line, 215)
        for x in (126, 127, 128, 129):
            img.set_px(x, 46, pal.mouth_dark if x in (126, 129) else pal.mouth_deep, 255)
            img.set_px(x, 47, pal.mouth_deep, 255)
            img.set_px(x, 48, pal.mouth_dark if x in (126, 129) else pal.tongue, 255)

    elif variant == "shout":
        # Wide fierce roaring shout (y=44..50, x=123..132)
        for x in range(124, 132):
            img.over_px(x, 44, pal.upper_lip, 235 if 125 <= x <= 130 else 155)
            img.over_px(x, 50, pal.lower_lip, 240 if 125 <= x <= 130 else 155)
        for y in (45, 46, 47, 48, 49):
            for x in range(124, 132):
                edge = x in (124, 131)
                if y == 45 and not edge:
                    col = pal.teeth
                elif y == 49 and not edge:
                    col = _lerp_rgb(pal.teeth, pal.mouth_dark, 0.25)
                elif y == 48 and 126 <= x <= 129:
                    col = pal.tongue
                else:
                    col = pal.mouth_dark if edge else pal.mouth_deep
                img.set_px(x, y, col, 240 if edge else 255)
        img.over_px(123, 46, pal.crease, 165)
        img.over_px(123, 47, pal.crease, 185)
        img.over_px(132, 46, pal.crease, 165)
        img.over_px(132, 47, pal.crease, 185)

    elif variant == "gasp":
        # Surprised startled vertical oval O
        for x in (126, 127, 128, 129):
            img.over_px(x, 44, pal.upper_lip, 210)
            img.over_px(x, 50, pal.lower_lip, 215)
        for y in (45, 46, 47, 48, 49):
            xs = range(125, 131) if y in (46, 47, 48) else range(126, 130)
            for x in xs:
                edge = x in (min(xs), max(xs))
                col = pal.mouth_dark if edge else pal.mouth_deep
                img.set_px(x, y, col, 235 if edge else 255)

    elif variant == "kiss":
        # Puckered pursed kiss lips centered tightly (x=125..130, y=45..49)
        img.over_px(126, 45, pal.kiss_lip, 225)
        img.over_px(129, 45, pal.kiss_lip, 225)
        img.over_px(127, 46, pal.kiss_lip, 245)
        img.over_px(128, 46, pal.kiss_lip, 245)
        for x in (125, 126, 129, 130):
            img.over_px(x, 46, pal.kiss_lip, 245 if x in (126, 129) else 175)
        img.set_px(126, 47, pal.lip_line, 240)
        img.set_px(127, 47, pal.mouth_dark, 255)
        img.set_px(128, 47, pal.mouth_dark, 255)
        img.set_px(129, 47, pal.lip_line, 240)
        for x in (126, 127, 128, 129):
            img.over_px(x, 48, pal.kiss_lip, 250)
        img.over_px(127, 49, pal.lower_lip, 180)
        img.over_px(128, 49, pal.lower_lip, 180)

    elif variant == "gag":
        # Wide distressed downturned gag/revulsion mouth with prominent tongue
        for x in (126, 127, 128, 129):
            img.over_px(x, 44, pal.upper_lip, 225)
        for x in range(125, 131):
            img.set_px(x, 45, pal.mouth_dark if x in (125, 130) else pal.mouth_deep, 255)
            img.set_px(x, 46, pal.mouth_deep, 255)
        for x in range(124, 132):
            img.set_px(x, 47, pal.mouth_dark if x in (124, 131) else pal.mouth_deep, 255)
            img.set_px(x, 48, pal.tongue if 126 <= x <= 129 else pal.mouth_dark, 255)
            img.set_px(x, 49, pal.tongue if x in (127, 128) else pal.lower_lip, 235 if 125 <= x <= 130 else 160)
        for x in (126, 127, 128, 129):
            img.over_px(x, 50, pal.lower_lip, 220)

    elif variant == "vis_o":
        # Phoneme O / U / W + smoking exhale / drinking sip: compact rounded O
        for x in (126, 127, 128, 129):
            img.over_px(x, 45, pal.upper_lip, 235 if x in (127, 128) else 185)
            img.over_px(x, 49, pal.lower_lip, 240 if x in (127, 128) else 185)
        img.over_px(125, 46, pal.upper_lip, 185)
        img.over_px(130, 46, pal.upper_lip, 185)
        img.over_px(125, 47, pal.lip_line, 210)
        img.over_px(130, 47, pal.lip_line, 210)
        img.over_px(125, 48, pal.lower_lip, 185)
        img.over_px(130, 48, pal.lower_lip, 185)
        for x in (126, 127, 128, 129):
            edge = x in (126, 129)
            img.set_px(x, 46, pal.mouth_dark if edge else pal.mouth_deep, 245 if edge else 255)
            img.set_px(x, 47, pal.mouth_deep, 255)
            img.set_px(x, 48, pal.mouth_dark if edge else pal.tongue, 240 if edge else 255)

    elif variant == "vis_e":
        # Phoneme E / I / Y: stretched horizontal grin showing crisp upper teeth slit
        img.over_px(123, 47, pal.crease, 130)
        img.over_px(132, 47, pal.crease, 130)
        for x in range(124, 132):
            img.over_px(x, 46, pal.upper_lip, 235 if 125 <= x <= 130 else 165)
            img.over_px(x, 48, pal.lower_lip, 230 if 125 <= x <= 130 else 165)
        img.set_px(124, 47, pal.mouth_dark, 225)
        img.set_px(131, 47, pal.mouth_dark, 225)
        for x in range(125, 131):
            img.set_px(x, 47, pal.teeth if 126 <= x <= 129 else _lerp_rgb(pal.teeth, pal.mouth_dark, 0.35), 255)

    elif variant == "vis_fv":
        # Phoneme F / V: upper teeth tucked lightly over curled lower lip
        for x in range(125, 131):
            img.over_px(x, 45, pal.upper_lip, 225 if 126 <= x <= 129 else 165)
        img.set_px(125, 46, pal.mouth_dark, 210)
        img.set_px(130, 46, pal.mouth_dark, 210)
        for x in (126, 127, 128, 129):
            img.set_px(x, 46, pal.teeth, 255)
            img.over_px(x, 47, pal.lip_line, 245)
            img.over_px(x, 48, pal.lower_lip, 245)
        img.over_px(125, 47, pal.lip_line, 215)
        img.over_px(130, 47, pal.lip_line, 215)

    elif variant == "vis_m":
        # Phoneme M / B / P + chew close / swallow: firmly pressed bilabial lips
        for x in range(124, 132):
            img.over_px(x, 47, pal.lip_line, 255 if 125 <= x <= 130 else 185)
        for x in range(125, 131):
            img.over_px(x, 46, pal.upper_lip, 215 if 126 <= x <= 129 else 145)
            img.over_px(x, 48, pal.lower_lip, 220 if 126 <= x <= 129 else 145)

    elif variant == "chew":
        # Eating chew contour: slightly shifted puffy closed mouth with jaw crease
        for x in range(125, 132):
            img.over_px(x, 46, pal.upper_lip, 220 if 126 <= x <= 130 else 155)
            img.over_px(x, 47, pal.lip_line, 245 if 126 <= x <= 130 else 175)
            img.over_px(x, 48, pal.lower_lip, 235 if 126 <= x <= 130 else 160)
        # Subtle full cheek/jaw dimple on right side during munch
        img.over_px(131, 46, pal.crease, 145)
        img.over_px(132, 47, pal.crease, 155)
        img.over_px(131, 48, pal.crease, 135)
        img.over_px(124, 47, pal.crease, 110)

    return img


# ---------------------------------------------------------------------------
# High-Level Generation, Catalog & QA Contact Sheet
# ---------------------------------------------------------------------------


def generate_face_overlay_image(
    body: str,
    tone: int,
    layer: str,
    variant: str,
    cfg: StudioConfig | None = None,
) -> RgbaImage:
    b = normalize_body(body)
    t = normalize_tone(tone)
    lyr, var = normalize_layer_and_variant(layer=layer, variant=variant)
    base_path = get_vanilla_body_texture_path(b, t, "human", cfg=cfg)
    base_img: RgbaImage | None = None
    if base_path is not None:
        w, h, buf = decode_png_rgba(base_path)
        base_img = RgbaImage(w, h, buf)
    pal = extract_face_palette(b, t, base_img)
    if lyr == "upper":
        return paint_upper_overlay(b, var, pal)
    if lyr == "blink":
        return paint_blink_overlay(b, var, pal)
    return paint_mouth_overlay(b, var, pal)


def generate_all_face_overlays(
    cfg: StudioConfig | None = None,
    output_root: Path | None = None,
) -> dict[str, Any]:
    """Generate all 350 original 256x256 3-layer facial overlay PNGs into PC_Faces."""
    cfg = cfg or discover_config()
    root = output_root or resolve_face_assets_root(cfg)
    written_count = 0
    layer_counts = {"upper": 0, "blink": 0, "mouth": 0}
    sampled_vanilla = False

    for body in VALID_BODIES:
        for tone in VALID_TONES:
            base_path = get_vanilla_body_texture_path(body, tone, "human", cfg=cfg)
            base_img: RgbaImage | None = None
            if base_path is not None:
                sampled_vanilla = True
                w, h, buf = decode_png_rgba(base_path)
                base_img = RgbaImage(w, h, buf)
            pal = extract_face_palette(body, tone, base_img)

            for var in UPPER_VARIANTS:
                out_path = get_face_overlay_path(body, tone, "upper", var, cfg=cfg, output_root=root)
                paint_upper_overlay(body, var, pal).save_png(out_path)
                written_count += 1
                layer_counts["upper"] += 1

            for var in BLINK_VARIANTS:
                out_path = get_face_overlay_path(body, tone, "blink", var, cfg=cfg, output_root=root)
                paint_blink_overlay(body, var, pal).save_png(out_path)
                written_count += 1
                layer_counts["blink"] += 1

            for var in MOUTH_VARIANTS:
                out_path = get_face_overlay_path(body, tone, "mouth", var, cfg=cfg, output_root=root)
                paint_mouth_overlay(body, var, pal).save_png(out_path)
                written_count += 1
                layer_counts["mouth"] += 1

    return {
        "ok": True,
        "output_root": str(root),
        "count": written_count,
        "sampled_vanilla": sampled_vanilla,
        "layer_counts": layer_counts,
        "per_gender_xml_counts": {
            "upper": len(UPPER_VARIANTS) * len(VALID_TONES),
            "blink": len(BLINK_VARIANTS) * len(VALID_TONES),
            "mouth": len(MOUTH_VARIANTS) * len(VALID_TONES),
        },
    }


_FACE_GUID_NAMESPACE = uuid.UUID("c7f19284-51a0-4e3b-9b24-1a8c3e70d411")

_CLOTHING_ITEM_SPECS: tuple[tuple[str, str, str, str, str], ...] = (
    ("PC_M_FaceUpper", "male", "upper", "PsychopatzCore:FaceUpper", "MaleBody"),
    ("PC_F_FaceUpper", "female", "upper", "PsychopatzCore:FaceUpper", "FemaleBody"),
    ("PC_M_FaceBlink", "male", "blink", "PsychopatzCore:FaceBlink", "MaleBody"),
    ("PC_F_FaceBlink", "female", "blink", "PsychopatzCore:FaceBlink", "FemaleBody"),
    ("PC_M_FaceMouth", "male", "mouth", "PsychopatzCore:FaceMouth", "MaleBody"),
    ("PC_F_FaceMouth", "female", "mouth", "PsychopatzCore:FaceMouth", "FemaleBody"),
)


def deterministic_clothing_guid(item_name: str) -> str:
    return str(uuid.uuid5(_FACE_GUID_NAMESPACE, f"PsychopatzCore:{item_name}"))


def resolve_core_version_media_dir(cfg: StudioConfig | None = None, version: str = "42.23") -> Path:
    repo_root = Path(__file__).resolve().parents[3]
    cand = repo_root / "Contents" / "mods" / "PsychopatzCore" / version / "media"
    if cand.is_dir():
        return cand
    cfg = cfg or discover_config()
    if cfg.workshop_root:
        ws_cand = cfg.workshop_root / "psychopatzCore" / "Contents" / "mods" / "PsychopatzCore" / version / "media"
        if ws_cand.is_dir():
            return ws_cand
    return cand


def export_mod_facial_assets(
    cfg: StudioConfig | None = None,
    version_media_dir: Path | None = None,
) -> dict[str, Any]:
    """Export the 6 Build 42 ClothingItem XMLs, fileGuidTable.xml, and PC_FacialExpressions.txt."""
    cfg = cfg or discover_config()
    media_dir = version_media_dir or resolve_core_version_media_dir(cfg)
    clothing_dir = media_dir / "clothing" / "clothingItems"
    scripts_dir = media_dir / "scripts" / "PsychopatzCore"
    clothing_dir.mkdir(parents=True, exist_ok=True)
    scripts_dir.mkdir(parents=True, exist_ok=True)

    written_xmls: list[dict[str, Any]] = []
    guid_entries: list[str] = []
    script_items: list[str] = []

    for item_name, body, layer, body_loc, display_cat in _CLOTHING_ITEM_SPECS:
        guid = deterministic_clothing_guid(item_name)
        gdir = "F" if body == "female" else "M"
        ldir = _LAYER_DIR_MAP[layer]
        variants = LAYER_VARIANTS[layer]
        tex_lines: list[str] = []
        for var in variants:
            for tone in VALID_TONES:
                tex_lines.append(f"\t<m_BaseTextures>Body/PC_Faces/{gdir}/{ldir}/{var}_{tone}</m_BaseTextures>")

        assert len(tex_lines) <= 127, f"{item_name} exceeds ItemVisual signed-byte limit (127): {len(tex_lines)}"

        xml_body = (
            '<?xml version="1.0" encoding="utf-8"?>\n'
            "<clothingItem>\n"
            "\t<m_MaleModel></m_MaleModel>\n"
            "\t<m_FemaleModel></m_FemaleModel>\n"
            f"\t<m_GUID>{guid}</m_GUID>\n"
            "\t<m_Static>false</m_Static>\n"
            "\t<m_AllowRandomHue>false</m_AllowRandomHue>\n"
            "\t<m_AllowRandomTint>false</m_AllowRandomTint>\n"
            "\t<m_AttachBone></m_AttachBone>\n"
            + "\n".join(tex_lines)
            + "\n</clothingItem>\n"
        )
        xml_path = clothing_dir / f"{item_name}.xml"
        xml_path.write_text(xml_body, encoding="utf-8")
        written_xmls.append({
            "item": item_name,
            "guid": guid,
            "layer": layer,
            "body": body,
            "texture_count": len(tex_lines),
            "path": str(xml_path),
        })

        guid_entries.append(
            "\t<files>\n"
            f"\t\t<path>media/clothing/clothingItems/{item_name}.xml</path>\n"
            f"\t\t<guid>{guid}</guid>\n"
            "\t</files>"
        )

        script_items.append(
            f"\titem {item_name}\n"
            "\t{\n"
            f"\t\tDisplayCategory = {display_cat},\n"
            "\t\tItemType = base:clothing,\n"
            f"\t\tClothingItem = {item_name},\n"
            f"\t\tBodyLocation = {body_loc},\n"
            "\t\thidden = true,\n"
            "\t\tWeight = 0,\n"
            "\t}"
        )

    guid_table_xml = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<fileGuidTable>\n"
        + "\n".join(guid_entries)
        + "\n</fileGuidTable>\n"
    )
    guid_table_path = media_dir / "fileGuidTable.xml"
    guid_table_path.write_text(guid_table_xml, encoding="utf-8")

    script_txt = "module Base\n{\n" + "\n\n".join(script_items) + "\n}\n"
    script_path = scripts_dir / "PC_FacialExpressions.txt"
    script_path.write_text(script_txt, encoding="utf-8")

    return {
        "ok": True,
        "media_dir": str(media_dir),
        "clothing_xmls": written_xmls,
        "file_guid_table": str(guid_table_path),
        "script_file": str(script_path),
    }


def list_face_assets_status(
    cfg: StudioConfig | None = None,
    output_root: Path | None = None,
) -> dict[str, Any]:
    cfg = cfg or discover_config()
    root = output_root or resolve_face_assets_root(cfg)
    present = 0
    total = 0
    missing: list[str] = []
    for body in VALID_BODIES:
        for tone in VALID_TONES:
            for lyr, variants in LAYER_VARIANTS.items():
                for var in variants:
                    total += 1
                    p = get_face_overlay_path(body, tone, lyr, var, cfg=cfg, output_root=root)
                    if p.is_file():
                        present += 1
                    elif len(missing) < 12:
                        missing.append(str(p))
    return {
        "ok": present == total,
        "output_root": str(root),
        "total_expected": total,
        "present": present,
        "missing_count": total - present,
        "missing": missing,
        "tones": list(VALID_TONES),
        "layers": {k: list(v) for k, v in LAYER_VARIANTS.items()},
    }


def get_face_catalog(cfg: StudioConfig | None = None) -> dict[str, Any]:
    """Return full declarative catalog of feelings, reflexes, activities, layers, and asset status."""
    return {
        "feelings": list(CANONICAL_FEELINGS),
        "reflexes": list(REFLEX_SEQUENCES),
        "activities": list(ACTIVITY_SEQUENCES),
        "intensities": ["mild", "moderate", "strong"],
        "layers": {
            "upper": list(UPPER_VARIANTS),
            "blink": list(BLINK_VARIANTS),
            "mouth": list(MOUTH_VARIANTS),
        },
        "tones": list(VALID_TONES),
        "status": list_face_assets_status(cfg=cfg),
    }


def render_face_qa_sheet(
    output_path: Path,
    cfg: StudioConfig | None = None,
    face_root: Path | None = None,
    scale: int = 5,
    tone: int = 1,
) -> Path:
    """Render a zoomed 2D QA atlas of all 12 Feelings + 12 Reflexes for Male & Female."""
    cfg = cfg or discover_config()
    root = face_root or resolve_face_assets_root(cfg)
    t = normalize_tone(tone)
    x0, y0, cw, ch = 114, 27, 28, 28
    cell_w = cw * scale
    cell_h = ch * scale
    pad = 5

    # 12 columns across, 4 rows: Male Feelings, Female Feelings, Male Reflexes, Female Reflexes
    cols = 12
    rows = 4
    sheet_w = pad + cols * (cell_w + pad)
    sheet_h = pad + rows * (cell_h + pad)
    sheet = RgbaImage(sheet_w, sheet_h)
    for i in range(0, len(sheet.buf), 4):
        sheet.buf[i], sheet.buf[i + 1], sheet.buf[i + 2], sheet.buf[i + 3] = 18, 22, 30, 255

    def load_or_gen(body: str, layer: str, var: str) -> RgbaImage:
        p = get_face_overlay_path(body, t, layer, var, cfg=cfg, output_root=root)
        if p.is_file():
            ow, oh, obuf = decode_png_rgba(p)
            return RgbaImage(ow, oh, obuf)
        return generate_face_overlay_image(body, t, layer, var, cfg=cfg)

    def load_base(body: str) -> RgbaImage:
        bp = get_vanilla_body_texture_path(body, t, "human", cfg=cfg)
        if bp is not None:
            bw, bh, bbuf = decode_png_rgba(bp)
            return RgbaImage(bw, bh, bbuf)
        pal = extract_face_palette(body, t, None)
        img = RgbaImage(256, 256)
        for y in range(y0, y0 + ch):
            for x in range(x0, x0 + cw):
                img.set_px(x, y, pal.cheek, 255)
        return img

    bases = {b: load_base(b) for b in VALID_BODIES}

    specs_by_row: list[tuple[str, list[tuple[str, str | None, str]]]] = [
        ("male", [(f["upper"], None, f["resting_mouth"]) for f in CANONICAL_FEELINGS]),
        ("female", [(f["upper"], None, f["resting_mouth"]) for f in CANONICAL_FEELINGS]),
        (
            "male",
            [
                (
                    r["beats"][min(1, len(r["beats"]) - 1)]["upper"],
                    r["beats"][min(1, len(r["beats"]) - 1)]["blink"],
                    r["beats"][min(1, len(r["beats"]) - 1)]["mouth"],
                )
                for r in REFLEX_SEQUENCES
            ],
        ),
        (
            "female",
            [
                (
                    r["beats"][min(1, len(r["beats"]) - 1)]["upper"],
                    r["beats"][min(1, len(r["beats"]) - 1)]["blink"],
                    r["beats"][min(1, len(r["beats"]) - 1)]["mouth"],
                )
                for r in REFLEX_SEQUENCES
            ],
        ),
    ]

    for row_idx, (body, cells) in enumerate(specs_by_row):
        base_img = bases[body]
        for col_idx, (up, blk, mth) in enumerate(cells):
            comp = base_img.blend_over(load_or_gen(body, "upper", up))
            if blk:
                comp = comp.blend_over(load_or_gen(body, "blink", blk))
            if mth:
                comp = comp.blend_over(load_or_gen(body, "mouth", mth))
            ox = pad + col_idx * (cell_w + pad)
            oy = pad + row_idx * (cell_h + pad)
            for sy in range(ch):
                for sx in range(cw):
                    r_ch, g_ch, b_ch, _a = comp.get_px(x0 + sx, y0 + sy)
                    for dy in range(scale):
                        for dx in range(scale):
                            sheet.set_px(ox + sx * scale + dx, oy + sy * scale + dy, (r_ch, g_ch, b_ch), 255)

    return sheet.save_png(output_path)


# ---------------------------------------------------------------------------
# Emotive Word-by-Word Speech Cadence Engine (1:1 contract with Lua & Frontend)
# ---------------------------------------------------------------------------

_STAGE_SPLIT_RE = re.compile(r"(\*[^*]+\*)")
_TOKEN_RE = re.compile(r"\S+")
_MIN_VISEME_DWELL_MS = 75.0
_PRIMARY_VOWEL_SHAPES = {
    "vis_o", "vis_e", "talk_wide", "smile_open", "frown_open", "shout", "gasp", "gag", "grit_open",
}


def _detect_stage_reflex(seg_text: str) -> str | None:
    low = (seg_text or "").lower()
    for needle, reflex_id in STAGE_REFLEX_HINTS:
        if needle in low:
            return reflex_id
    return None


def _extract_word_visemes(
    core: str,
    is_exclaim: bool,
    f_spec: dict[str, Any],
    inten: str,
) -> list[str]:
    """Extract 1..3 readable Preston-Blair / Source-style visemes with emotive vowel tinting."""
    low = core.lower()
    if not low:
        return [f_spec["resting_mouth"]]
    wide_mouth = f_spec["strong_wide"] if (inten == "strong" or is_exclaim) else f_spec["speak_wide"]
    half_mouth = f_spec["speak_half"]
    family = f_spec.get("family", "baseline")
    feeling = f_spec.get("id", "calm")

    # Emotive vowel tinting: happy/grateful smile on E/A, angry grits on E/consonants
    e_shape = "grit_open" if feeling in ("angry", "annoyed", "disgust") else ("smile_open" if family == "positive" and inten == "strong" else "vis_e")
    a_shape = wide_mouth
    o_shape = "gasp" if (feeling == "afraid" and inten == "strong") else "vis_o"

    raw: list[str] = []
    i = 0
    n = len(low)
    while i < n:
        ch = low[i]
        dig = low[i : i + 2]
        v: str | None = None
        step = 1
        if dig in ("ph",):
            v = "vis_fv"
            step = 2
        elif dig in ("oo", "ou", "ow"):
            v = o_shape
            step = 2
        elif dig in ("ee", "ea", "ie", "ei"):
            v = e_shape
            step = 2
        elif dig in ("th", "sh", "ch"):
            v = half_mouth
            step = 2
        elif ch in ("m", "b", "p"):
            v = "vis_m"
        elif ch in ("f", "v"):
            v = "vis_fv"
        elif ch in ("o", "u", "w"):
            v = o_shape
        elif ch in ("e", "i", "y"):
            # Skip silent trailing 'e' on multi-letter words
            if ch == "e" and i == n - 1 and n > 2:
                v = None
            else:
                v = e_shape
        elif ch == "a":
            v = a_shape
        else:
            v = half_mouth
        if v and (not raw or raw[-1] != v):
            raw.append(v)
        i += step

    if not raw:
        return [half_mouth]
    if len(raw) <= 3:
        return raw
    # Pick visually distinct anchor shapes: onset + primary vowel peak + closing shape
    vowels = {a_shape, o_shape, e_shape, "vis_o", "vis_e", "talk_wide", "smile_open", "frown_open", "shout", "gasp"}
    mid = next((x for x in raw[1:-1] if x in vowels), raw[len(raw) // 2])
    picked = [raw[0]]
    if mid != picked[-1]:
        picked.append(mid)
    if raw[-1] != picked[-1]:
        picked.append(raw[-1])
    return picked[:3]


def build_speech_cadence(
    text: str,
    words_per_sec: float = 15.0,
    feeling: str = "calm",
    intensity: str = "moderate",
) -> dict[str, Any]:
    """Build deterministic word-by-word reveal tokens + 7-viseme emotive lip-sync beats.

    - `*stage directions*` stream smoothly while holding the feeling's `resting_mouth`
      and emit an optional `reflex` cue (`*coughs*` -> `"cough"`, `*yawns*` -> `"yawn"`).
    - Spoken words map English graphemes to O/E/FV/M/A visemes with emotive vowel tinting
      and a 100ms minimum dwell so textures never flicker.
    - Trailing punctuation settles briefly on the feeling's `resting_mouth`.
    """
    wps = max(4.0, min(40.0, float(words_per_sec or 15.0)))
    base_word_ms = 1000.0 / wps
    f_spec = FEELING_MAP.get((feeling or "calm").strip().lower(), FEELING_MAP["calm"])
    inten = (intensity or "moderate").strip().lower()
    rest_mouth = f_spec["resting_mouth"]

    tokens: list[dict[str, Any]] = []
    t_ms = 0.0

    for seg in _STAGE_SPLIT_RE.split(text or ""):
        if not seg:
            continue
        is_stage = len(seg) >= 2 and seg.startswith("*") and seg.endswith("*") and not seg.startswith("**")
        seg_reflex = _detect_stage_reflex(seg) if is_stage else None
        seg_first_token = True
        for m in _TOKEN_RE.finditer(seg):
            word = m.group(0)
            core = re.sub(r"[^A-Za-z0-9']", "", word)
            length_factor = max(0.75, min(1.85, 0.65 + len(core) * 0.11))
            word_ms = base_word_ms * length_factor

            pause_ms = 0.0
            if word.endswith(("...", "…")):
                pause_ms = max(240.0, base_word_ms * 2.8)
            elif word.endswith((".", "!", "?")):
                pause_ms = max(210.0, base_word_ms * 2.4)
            elif word.endswith((",", ";", ":")):
                pause_ms = max(120.0, base_word_ms * 1.45)

            beats: list[dict[str, Any]] = []
            if is_stage or not core:
                beats.append({"t_ms": round(t_ms, 1), "mouth": rest_mouth})
            else:
                visemes = _extract_word_visemes(core, word.endswith("!"), f_spec, inten)
                if len(core) <= 2 or word_ms < _MIN_VISEME_DWELL_MS:
                    max_slots = 1
                else:
                    max_slots = max(2, min(len(visemes), int(round(word_ms / 55.0))))
                max_slots = max(1, min(len(visemes), max_slots))
                if max_slots >= len(visemes):
                    chosen = visemes
                elif max_slots == 1:
                    # On very short 1-slot words, pick the primary vowel peak (e.g. "We" -> vis_e, "Oh" -> vis_o)
                    vowel_hit = next((v for v in visemes if v in _PRIMARY_VOWEL_SHAPES and (v != "vis_o" or not core.lower().startswith("w"))), None)
                    chosen = [vowel_hit or visemes[0]]
                else:
                    chosen = visemes[:max_slots]
                slot_ms = word_ms / max(1, len(chosen))
                for s, m_shape in enumerate(chosen):
                    beats.append({"t_ms": round(t_ms + s * slot_ms, 1), "mouth": m_shape})
                if pause_ms > 0.0:
                    beats.append({"t_ms": round(t_ms + word_ms, 1), "mouth": rest_mouth})

            tok_reflex = seg_reflex if (is_stage and seg_first_token and seg_reflex) else None
            seg_first_token = False

            tokens.append({
                "text": word,
                "stage": is_stage,
                "reflex": tok_reflex,
                "start_ms": round(t_ms, 1),
                "end_ms": round(t_ms + word_ms + pause_ms, 1),
                "speak_end_ms": round(t_ms + word_ms, 1),
                "pause_ms": round(pause_ms, 1),
                "beats": beats,
            })
            t_ms += word_ms + pause_ms

    return {
        "text": text or "",
        "feeling": f_spec["id"],
        "intensity": inten,
        "resting_mouth": rest_mouth,
        "words_per_sec": wps,
        "total_duration_ms": round(t_ms, 1),
        "tokens": tokens,
    }
