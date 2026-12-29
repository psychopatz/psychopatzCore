#!/usr/bin/env python3
"""Compile JSON intent datasets into compact Kahlua2-safe Lua tables for
PsychopatzCore.ConvoEngine.NLU.IntentClassifier, with:
  * --all multi-pack discovery (Core/PH/DT base datasets + en/packs/*.json)
  * --check byte-for-byte freshness, pure-ASCII, 1993 era-leak & gibberish gates
  * automatic <= 600-entry sharding (*_Part1.lua, *_Part2.lua + thin loader)
  * auto-generated LoadPacks_EN.lua per owning mod
"""
import argparse
import json
import math
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
CORE_REPO = HERE.parent
WORKSHOP = CORE_REPO.parent

DEFAULT_SHARD_LIMIT = 600

ERA_LEAK_TERMS = {
    "smartphone", "iphone", "android", "wifi", "wi-fi", "internet", "tiktok",
    "instagram", "facebook", "twitter", "uber", "lyft", "bitcoin", "crypto",
    "covid", "pandemic", "lockdown", "netflix", "spotify", "google", "youtube",
    "bluetooth", "selfie", "hashtag", "podcast", "venmo", "paypal", "amazon",
    "zoom", "slack", "discord", "whatsapp", "snapchat", "alexa", "siri", "gps",
}

OWNER_PACK_ROOTS = {
    "PsychopatzCore": (
        CORE_REPO / "Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/Definitions/Intents/Packs",
        "PsychopatzCore/Definitions/Intents/Packs",
    ),
    "ProjectHoomans": (
        WORKSHOP / "ProjectHoomans/Contents/mods/ProjectHoomans/common/media/lua/shared/PNC/ConvoEngine/Intents/Packs",
        "PNC/ConvoEngine/Intents/Packs",
    ),
    "DynamicTrading": (
        WORKSHOP / "DynamicTrading/Contents/mods/DTCommon/42.23/media/lua/shared/DTCommon/Conversation/Packs",
        "DTCommon/Conversation/Packs",
    ),
}


def normalize_phrase(text: str) -> str:
    s = str(text or "").lower()
    s = re.sub(r"['’`]", "", s)
    s = re.sub(r"[^a-z0-9\s]", " ", s)
    s = re.sub(r"\s+", " ", s).strip()
    return s


def extract_features(norm_text: str) -> Counter:
    counts = Counter()
    if not norm_text:
        return counts
    words = norm_text.split()
    for w in words:
        counts[f"w:{w}"] += 1
        padded = f"^{w}$"
        if len(padded) >= 3:
            for i in range(len(padded) - 2):
                counts[f"g:{padded[i:i+3]}"] += 1
    for i in range(len(words) - 1):
        counts[f"b:{words[i]}_{words[i+1]}"] += 1
    return counts


def lua_escape(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def check_era_and_ascii(data: dict, strict_ascii: bool = False) -> list[str]:
    issues = []
    for entry in data.get("intents", []):
        eid = str(entry.get("id") or "?")
        for raw_p in entry.get("examples", []):
            p = str(raw_p or "")
            if strict_ascii and any(ord(ch) >= 128 for ch in p):
                issues.append(f"non_ascii in {eid}: {p!r}")
            words = set(normalize_phrase(p).split())
            leaks = sorted(words & ERA_LEAK_TERMS)
            if leaks:
                issues.append(f"era_leak({','.join(leaks)}) in {eid}: {p!r}")
    return issues


def compile_dataset(data: dict, max_features_per_intent: int = 180):
    intents_raw = data.get("intents", [])
    exact = {}
    doc_freq = Counter()
    intent_phrases = {}
    intent_meta = {}

    for entry in intents_raw:
        key = str(entry["id"]).strip()
        meta = {
            "id": key,
            "intent": entry.get("intent", "REQUEST"),
            "speechAct": entry.get("speechAct", entry.get("intent", "REQUEST")),
            "action": entry.get("action"),
            "topic": entry.get("topic"),
        }
        intent_meta[key] = meta
        phrases = []
        seen = set()
        for raw_p in entry.get("examples", []):
            np = normalize_phrase(raw_p)
            if np and np not in seen:
                seen.add(np)
                phrases.append(np)
                if np not in exact:
                    exact[np] = key
        intent_phrases[key] = phrases
        class_feats = set()
        for p in phrases:
            class_feats.update(extract_features(p).keys())
        for fk in class_feats:
            doc_freq[fk] += 1

    num_classes = max(1, len(intent_phrases))
    idf = {}
    for fk, df in doc_freq.items():
        idf[fk] = round(math.log((num_classes + 1.0) / (df + 0.5)) + 0.5, 4)

    compiled_intents = {}
    kept_idf = {}
    for key, phrases in intent_phrases.items():
        agg = defaultdict(float)
        for p in phrases:
            feats = extract_features(p)
            for fk, tf in feats.items():
                agg[fk] += (1.0 + math.log(tf)) * idf[fk]
        n = max(1, len(phrases))
        scored = sorted(
            ((fk, val / n) for fk, val in agg.items()),
            key=lambda kv: kv[1],
            reverse=True,
        )[:max_features_per_intent]
        vec = {fk: round(val, 4) for fk, val in scored}
        norm = round(math.sqrt(sum(v * v for v in vec.values())), 4)
        for fk in vec:
            kept_idf[fk] = idf[fk]
        compiled_intents[key] = {**intent_meta[key], "vec": vec, "norm": norm}

    return exact, kept_idf, compiled_intents, intent_phrases


def run_benchmark(idf: dict, compiled_intents: dict, intent_phrases: dict):
    """Evaluate prototype cosine similarity on every phrase + gibberish probes."""
    total, correct = 0, 0
    for expected_key, phrases in intent_phrases.items():
        for p in phrases:
            total += 1
            feats = extract_features(p)
            q_vec = {fk: (1.0 + math.log(tf)) * idf[fk] for fk, tf in feats.items() if fk in idf}
            q_norm = math.sqrt(sum(v * v for v in q_vec.values()))
            best_k, best_s = None, 0.0
            if q_norm > 0:
                for k, spec in compiled_intents.items():
                    dot = sum(qw * spec["vec"].get(fk, 0.0) for fk, qw in q_vec.items())
                    sim = dot / (q_norm * spec["norm"]) if spec["norm"] > 0 else 0.0
                    if sim > best_s:
                        best_s, best_k = sim, k
            if best_k == expected_key:
                correct += 1

    gibberish = [
        "asdf qwerty zxcv",
        "purple elephant saxophone",
        "quantum banana carburetor",
        "blorp snazzle flibber",
    ]
    gibberish_fps = 0
    for g in gibberish:
        feats = extract_features(normalize_phrase(g))
        q_vec = {fk: (1.0 + math.log(tf)) * idf[fk] for fk, tf in feats.items() if fk in idf}
        q_norm = math.sqrt(sum(v * v for v in q_vec.values()))
        scores = []
        if q_norm > 0:
            for k, spec in compiled_intents.items():
                dot = sum(qw * spec["vec"].get(fk, 0.0) for fk, qw in q_vec.items())
                sim = dot / (q_norm * spec["norm"]) if spec["norm"] > 0 else 0.0
                scores.append(sim)
        scores.sort(reverse=True)
        top = scores[0] if scores else 0.0
        second = scores[1] if len(scores) > 1 else 0.0
        if top >= 0.28 and (top - second) >= 0.09 and (second <= 0.0 or (top / second) >= 1.35):
            gibberish_fps += 1
    return correct, total, gibberish_fps, len(gibberish)


def _render_intent_entries(entries: list[dict], indent: str = "        ") -> list[str]:
    lines = []
    i2 = indent + "    "
    i3 = i2 + "    "
    for entry in entries:
        key = str(entry["id"]).strip()
        intent = entry.get("intent", "REQUEST")
        speech_act = entry.get("speechAct", intent)
        lines.append(f"{indent}{{")
        lines.append(f'{i2}id = "{lua_escape(key)}",')
        lines.append(f'{i2}intent = "{lua_escape(intent)}",')
        lines.append(f'{i2}speechAct = "{lua_escape(speech_act)}",')
        if entry.get("action"):
            lines.append(f'{i2}action = "{lua_escape(str(entry["action"]))}",')
        if entry.get("topic"):
            lines.append(f'{i2}topic = "{lua_escape(str(entry["topic"]))}",')
        if entry.get("subject"):
            lines.append(f'{i2}subject = "{lua_escape(str(entry["subject"]))}",')
        if isinstance(entry.get("capabilitiesRequired"), list) and entry["capabilitiesRequired"]:
            caps_str = ", ".join(f'"{lua_escape(str(c).lower())}"' for c in entry["capabilitiesRequired"])
            lines.append(f"{i2}capabilitiesRequired = {{ {caps_str} }},")
        if isinstance(entry.get("modes"), list) and entry["modes"]:
            modes_str = ", ".join(f'"{lua_escape(str(m).lower())}"' for m in entry["modes"])
            lines.append(f"{i2}modes = {{ {modes_str} }},")
        if isinstance(entry.get("socialContext"), dict):
            lines.append(f"{i2}socialContext = {{")
            for sk, sv in entry["socialContext"].items():
                if isinstance(sv, bool):
                    lines.append(f'{i3}{sk} = {"true" if sv else "false"},')
                elif isinstance(sv, (int, float)):
                    lines.append(f"{i3}{sk} = {sv},")
                else:
                    lines.append(f'{i3}{sk} = "{lua_escape(str(sv))}",')
            lines.append(f"{i2}}},")
        lines.append(f"{i2}examples = {{")
        seen = set()
        for raw_p in entry.get("examples", []):
            p = str(raw_p or "").strip()
            np = normalize_phrase(p)
            if np and np not in seen:
                seen.add(np)
                lines.append(f'{i3}"{lua_escape(p)}",')
        lines.append(f"{i2}}},")
        lines.append(f"{indent}}},")
    return lines


def _render_pack_metadata_lines(data: dict) -> list[str]:
    out = []
    if data.get("owner"):
        out.append(f'    owner = "{lua_escape(str(data["owner"]))}",')
    if isinstance(data.get("capabilitiesRequired"), list) and data["capabilitiesRequired"]:
        caps_str = ", ".join(f'"{lua_escape(str(c).lower())}"' for c in data["capabilitiesRequired"])
        out.append(f"    capabilitiesRequired = {{ {caps_str} }},")
    if isinstance(data.get("modes"), list) and data["modes"]:
        modes_str = ", ".join(f'"{lua_escape(str(m).lower())}"' for m in data["modes"])
        out.append(f"    modes = {{ {modes_str} }},")
    return out


def render_lua(pack_id: str, data: dict, safe_guard: bool = False) -> str:
    """Emit a compact, Kahlua2-safe single-file Lua phrase dataset."""
    guard = (
        "if PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.IntentClassifier then"
        if safe_guard
        else "if PsychopatzCore and PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.IntentClassifier then"
    )
    lines = [
        "-- Intent phrase dataset for ConvoEngine / PsychopatzCore.ConvoEngine.NLU.IntentClassifier.",
        "-- Synced from companion_intents.json via compile_intent_dataset.py (no pre-exploded weight bloat).",
        "",
        "local dataset = {",
        f'    packID = "{lua_escape(pack_id)}",',
    ]
    lines.extend(_render_pack_metadata_lines(data))
    lines.append("    intents = {")
    lines.extend(_render_intent_entries(data.get("intents", [])))
    lines.extend([
        "    },",
        "}",
        "",
        guard,
        f'    PsychopatzCore.ConvoEngine.NLU.IntentClassifier.RegisterDataset("{lua_escape(pack_id)}", dataset)',
        "end",
        "",
        "return dataset",
        "",
    ])
    return "\n".join(lines)


def split_into_shards(intents: list[dict], max_entries: int) -> list[list[dict]]:
    """Partition intents into deterministic shards of <= max_entries phrases each."""
    shards: list[list[dict]] = []
    cur: list[dict] = []
    cur_count = 0
    for entry in intents:
        ex_count = max(1, len(entry.get("examples", [])))
        if cur and (cur_count + ex_count) > max_entries:
            shards.append(cur)
            cur = []
            cur_count = 0
        cur.append(entry)
        cur_count += ex_count
    if cur:
        shards.append(cur)
    return shards


def render_sharded_lua(
    pack_id: str, data: dict, out_path: Path, require_prefix: str, max_entries: int, safe_guard: bool = False
) -> dict[Path, str]:
    """Emit *_Part1.lua, *_Part2.lua, ... + thin loader <Stem>.lua when > max_entries phrases."""
    intents = data.get("intents", [])
    total_phrases = sum(len(e.get("examples", [])) for e in intents)
    if total_phrases <= max_entries:
        return {out_path: render_lua(pack_id, data, safe_guard=safe_guard)}

    shards = split_into_shards(intents, max_entries)
    files: dict[Path, str] = {}
    stem = out_path.stem
    part_requires = []
    for idx, part_intents in enumerate(shards, start=1):
        part_name = f"{stem}_Part{idx}"
        part_path = out_path.parent / f"{part_name}.lua"
        part_req = f"{require_prefix}/{part_name}" if require_prefix else part_name
        part_requires.append(part_req)
        p_lines = [
            f"-- Auto-sharded intent dataset part {idx}/{len(shards)} for {pack_id}.",
            "-- Generated by compile_intent_dataset.py (<= " + str(max_entries) + " entries/shard).",
            "",
            "return {",
            "    intents = {",
        ]
        p_lines.extend(_render_intent_entries(part_intents))
        p_lines.extend(["    },", "}", ""])
        files[part_path] = "\n".join(p_lines)

    loader_lines = [
        f"-- Thin sharded intent dataset loader for {pack_id} ({len(shards)} parts).",
        "-- Generated by compile_intent_dataset.py (auto-sharded <= " + str(max_entries) + " entries/shard).",
        "",
        "local merged = {}",
        "local parts = {",
    ]
    for req in part_requires:
        loader_lines.append(f'    require "{lua_escape(req)}",')
    loader_lines.extend([
        "}",
        "for p = 1, #parts do",
        "    local list = type(parts[p]) == \"table\" and parts[p].intents or nil",
        "    if type(list) == \"table\" then",
        "        for i = 1, #list do merged[#merged + 1] = list[i] end",
        "    end",
        "end",
        "",
        "local dataset = {",
        f'    packID = "{lua_escape(pack_id)}",',
    ])
    loader_lines.extend(_render_pack_metadata_lines(data))
    loader_lines.extend([
        "    intents = merged,",
        "}",
        "",
        "if PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.IntentClassifier then",
        f'    PsychopatzCore.ConvoEngine.NLU.IntentClassifier.RegisterDataset("{lua_escape(pack_id)}", dataset)',
        "end",
        "",
        "return dataset",
        "",
    ])
    files[out_path] = "\n".join(loader_lines)
    return files


def render_pack_loader(owner: str, require_prefix: str, module_names: list[str]) -> str:
    lines = [
        f"-- Auto-generated loader for {owner} EN modular intent packs (E7B).",
        "-- Generated by compile_intent_dataset.py --all; do not edit by hand.",
        "",
        'local okCls, Classifier = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIntentClassifier")',
        "local function loadPack(modPath)",
        "    local ok, ds = pcall(require, modPath)",
        "    if ok and type(ds) == \"table\" and ds.packID and okCls and type(Classifier) == \"table\"",
        "        and type(Classifier.RegisterDataset) == \"function\"",
        "        and (type(Classifier.Datasets) ~= \"table\" or not Classifier.Datasets[ds.packID])",
        "    then",
        "        Classifier.RegisterDataset(ds.packID, ds)",
        "    end",
        "end",
        "",
    ]
    for mod in sorted(module_names):
        lines.append(f'loadPack("{lua_escape(require_prefix)}/{lua_escape(mod)}")')
    lines.extend(["", "return true", ""])
    return "\n".join(lines)


def infer_require_prefix(out_path: Path) -> str:
    parts = out_path.parent.parts
    for i, part in enumerate(parts):
        if part in ("shared", "client", "server") and i > 0 and parts[i - 1] == "lua":
            return "/".join(parts[i + 1:])
    return ""


def discover_all_targets() -> tuple[list[dict], dict[str, list[str]]]:
    targets = [
        {
            "pack_id": "core.social_intents.en",
            "input": CORE_REPO / "tools/nlp_datasets/en/social_intents.json",
            "output": CORE_REPO / "Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/Definitions/Intents/SocialIntents_EN.lua",
            "strict_ascii": False,
            "is_pack": False,
        },
        {
            "pack_id": "pnc.companion.en",
            "input": WORKSHOP / "ProjectHoomans/tools/nlp_datasets/en/companion_intents.json",
            "output": WORKSHOP / "ProjectHoomans/Contents/mods/ProjectHoomans/common/media/lua/shared/PNC/ConvoEngine/Intents/IntentDataset_EN.lua",
            "strict_ascii": False,
            "is_pack": False,
        },
        {
            "pack_id": "dt_trader_en",
            "input": WORKSHOP / "DynamicTrading/tools/nlp_datasets/en/trader_intents.json",
            "output": WORKSHOP / "DynamicTrading/Contents/mods/DTCommon/42.23/media/lua/shared/DTCommon/Conversation/IntentDataset_EN.lua",
            "strict_ascii": False,
            "is_pack": False,
        },
    ]
    packs_by_owner: dict[str, list[str]] = defaultdict(list)
    packs_dir = CORE_REPO / "tools/nlp_datasets/en/packs"
    if packs_dir.is_dir():
        for jp in sorted(packs_dir.glob("*.json")):
            data = json.loads(jp.read_text(encoding="utf-8"))
            owner = str(data.get("owner") or "PsychopatzCore")
            if owner not in OWNER_PACK_ROOTS:
                raise SystemExit(f"Unknown pack owner {owner!r} in {jp}")
            out_dir, _req_prefix = OWNER_PACK_ROOTS[owner]
            mod_name = str(data.get("moduleName") or jp.stem)
            pack_id = str(data.get("packID") or f"{owner.lower()}.{jp.stem}")
            packs_by_owner[owner].append(mod_name)
            targets.append({
                "pack_id": pack_id,
                "input": jp,
                "output": out_dir / f"{mod_name}.lua",
                "strict_ascii": True,
                "is_pack": True,
            })
    return targets, packs_by_owner


def process_target(target: dict, shard_limit: int, check_only: bool) -> tuple[bool, str]:
    in_path: Path = target["input"]
    out_path: Path = target["output"]
    pack_id: str = target["pack_id"]
    if not in_path.is_file():
        return False, f"MISSING input: {in_path}"
    data = json.loads(in_path.read_text(encoding="utf-8"))
    issues = check_era_and_ascii(data, strict_ascii=target.get("strict_ascii", False))
    if issues:
        return False, f"FAIL {pack_id}: " + "; ".join(issues[:5])

    exact, idf, compiled_intents, intent_phrases = compile_dataset(data)
    correct, total, g_fp, g_total = run_benchmark(idf, compiled_intents, intent_phrases)
    if g_fp > 0:
        return False, f"FAIL {pack_id}: gibberish FPs {g_fp}/{g_total}"

    req_prefix = infer_require_prefix(out_path)
    rendered_map = render_sharded_lua(
        pack_id, data, out_path, req_prefix, shard_limit, safe_guard=target.get("is_pack", False)
    )

    stale = []
    for path, content in sorted(rendered_map.items()):
        if check_only:
            if not path.is_file() or path.read_text(encoding="utf-8") != content:
                stale.append(str(path))
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")

    if stale:
        return False, f"STALE {pack_id}: {', '.join(stale)}"
    acc = (100.0 * correct / total) if total else 100.0
    shard_note = f", {len(rendered_map)-1} shards" if len(rendered_map) > 1 else ""
    verb = "checked" if check_only else "compiled"
    return True, f"OK ({verb} {out_path.name}: {len(compiled_intents)} intents, {len(exact)} phrases{shard_note}, bench={correct}/{total} {acc:.1f}%, gib={g_fp}/{g_total})"


def main():
    ap = argparse.ArgumentParser(description="Compile & benchmark intent JSON datasets to compact Kahlua2-safe Lua.")
    ap.add_argument("--input", help="Path to single intent JSON file")
    ap.add_argument("--output", help="Path to output Lua file")
    ap.add_argument("--pack-id", default="default_en", help="Dataset pack ID (single-file mode)")
    ap.add_argument("--all", action="store_true", help="Compile/check all Core/PH/DT base datasets and en/packs/*.json")
    ap.add_argument("--check", action="store_true", help="Verify generated Lua files match JSON sources without writing")
    ap.add_argument("--max-entries-per-shard", type=int, default=DEFAULT_SHARD_LIMIT, help="Max phrases per Lua shard (default 600)")
    args = ap.parse_args()

    shard_limit = max(20, int(args.max_entries_per_shard))

    if args.all:
        targets, packs_by_owner = discover_all_targets()
        failures = 0
        for t in targets:
            ok, msg = process_target(t, shard_limit, args.check)
            print(msg)
            if not ok:
                failures += 1
        for owner, mod_names in sorted(packs_by_owner.items()):
            out_dir, req_prefix = OWNER_PACK_ROOTS[owner]
            loader_path = out_dir / "LoadPacks_EN.lua"
            loader_content = render_pack_loader(owner, req_prefix, mod_names)
            if args.check:
                if not loader_path.is_file() or loader_path.read_text(encoding="utf-8") != loader_content:
                    print(f"STALE loader: {loader_path}")
                    failures += 1
                else:
                    print(f"OK (checked {owner}/LoadPacks_EN.lua: {len(mod_names)} packs)")
            else:
                loader_path.parent.mkdir(parents=True, exist_ok=True)
                loader_path.write_text(loader_content, encoding="utf-8")
                print(f"OK (compiled {owner}/LoadPacks_EN.lua: {len(mod_names)} packs)")
        if failures:
            raise SystemExit(1)
        return

    if not args.input or not args.output:
        ap.error("--input and --output are required unless --all is specified")

    ok, msg = process_target(
        {"pack_id": args.pack_id, "input": Path(args.input), "output": Path(args.output), "strict_ascii": False},
        shard_limit,
        args.check,
    )
    print(msg)
    if not ok:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
