#!/usr/bin/env python3
"""Offline playtest-to-dataset missed-utterance clusterer for PsychopatzCore & DynamicTrading.

Reads real PZ console.txt logs, JSON/JSONL dumps from MissedUtteranceCollector,
or plain line-delimited chat logs, normalizes and filters 1993 Knox Country
anachronisms, clusters recurring missed phrasings, and emits ready-to-paste
candidate entries for trader_intents.json, social_intents.json, and
trade_commerce_slots_en.json. Stdlib-only Python 3.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

ERA_ANACHRONISMS = {
    "smartphone", "iphone", "android", "wifi", "bluetooth", "internet", "website",
    "email", "crypto", "bitcoin", "drone", "uber", "amazon", "google", "app",
    "tiktok", "youtube", "gps", "usb", "venmo", "paypal", "tesla",
}

STOP_WORDS = {
    "a", "an", "the", "i", "you", "your", "my", "me", "to", "for", "of", "in",
    "on", "at", "is", "are", "do", "got", "have", "any", "some", "can", "could",
    "please", "hey", "hi", "um", "uh", "like", "just",
}

TRADER_HINTS = {
    "buy", "sell", "trade", "barter", "price", "cost", "much", "cash", "bucks",
    "stock", "pack", "discount", "cheaper", "deal", "hold", "save", "source",
    "fresh", "spoiled", "condition", "refill", "liter", "cooler", "ad", "broadcast",
    "swap", "offer", "pay", "paying", "want", "need", "more", "else", "rest",
}

MISSED_LINE_RE = re.compile(
    r"(?:MissedUtterance|TRADER_UNHANDLED|ASK_CLARIFICATION).*?"
    r"(?:text=|utterance=|raw=)['\"]?([^'\"\n\r|]+)",
    re.IGNORECASE,
)


def normalize_text(raw: str) -> str:
    s = re.sub(r"[^a-z0-9'\s-]", " ", raw.lower())
    s = re.sub(r"\s+", " ", s).strip()
    return s


def has_anachronism(norm: str) -> bool:
    tokens = set(re.findall(r"[a-z0-9]+", norm))
    return bool(tokens & ERA_ANACHRONISMS)


def signature_tokens(norm: str) -> tuple[str, ...]:
    toks = [t for t in re.findall(r"[a-z0-9]+", norm) if len(t) >= 2 and t not in STOP_WORDS]
    return tuple(sorted(set(toks))[:4])


def parse_input_records(paths: list[Path]) -> list[dict[str, str]]:
    records: list[dict[str, str]] = []
    for path in paths:
        raw_content = path.read_text(encoding="utf-8", errors="replace")
        stripped = raw_content.strip()
        if not stripped:
            continue
        # 1. JSON array or object with entries
        if stripped.startswith("[") or stripped.startswith("{"):
            try:
                parsed = json.loads(stripped)
                items = parsed if isinstance(parsed, list) else parsed.get("entries", [])
                if isinstance(items, list) and items:
                    for it in items:
                        if isinstance(it, dict) and it.get("text"):
                            records.append({
                                "text": str(it["text"]),
                                "role": str(it.get("role", "unknown")),
                                "channel": str(it.get("channel", "unknown")),
                                "branch": str(it.get("branch", "UNKNOWN")),
                            })
                    continue
            except json.JSONDecodeError:
                pass
        # 2. Line-by-line JSONL, console.txt log lines, or plain phrases
        for line in raw_content.splitlines():
            s = line.strip()
            if not s:
                continue
            if s.startswith("{") and s.endswith("}"):
                try:
                    obj = json.loads(s)
                    if isinstance(obj, dict) and obj.get("text"):
                        records.append({
                            "text": str(obj["text"]),
                            "role": str(obj.get("role", "unknown")),
                            "channel": str(obj.get("channel", "unknown")),
                            "branch": str(obj.get("branch", "UNKNOWN")),
                        })
                        continue
                except json.JSONDecodeError:
                    pass
            m = MISSED_LINE_RE.search(s)
            if m:
                records.append({"text": m.group(1).strip(), "role": "trader", "channel": "log", "branch": "TRADER_UNHANDLED"})
            elif not any(s.startswith(pfx) for pfx in ("LOG ", "WARN ", "ERROR ", "[", "STACK")):
                records.append({"text": s, "role": "unknown", "channel": "plain", "branch": "MISSED"})
    return records


def classify_target(tokens: tuple[str, ...], roles: Counter[str]) -> str:
    tok_set = set(tokens)
    if roles.get("trader", 0) > 0 or (tok_set & TRADER_HINTS):
        if len(tokens) == 1 and tokens[0] not in TRADER_HINTS:
            return "trade_commerce_slots_en.json"
        return "trader_intents.json"
    return "social_intents.json"


def cluster_records(records: list[dict[str, str]], min_count: int = 1) -> dict[str, Any]:
    buckets: dict[tuple[str, ...], list[dict[str, str]]] = defaultdict(list)
    skipped_era = 0
    for rec in records:
        norm = normalize_text(rec.get("text", ""))
        if len(norm) < 2:
            continue
        if has_anachronism(norm):
            skipped_era += 1
            continue
        sig = signature_tokens(norm) or (norm,)
        buckets[sig].append({**rec, "norm": norm})

    clusters: list[dict[str, Any]] = []
    for sig, rows in buckets.items():
        if len(rows) < min_count:
            continue
        phrase_counts = Counter(r["norm"] for r in rows)
        role_counts = Counter(r.get("role", "unknown") for r in rows)
        branch_counts = Counter(r.get("branch", "UNKNOWN") for r in rows)
        target = classify_target(sig, role_counts)
        examples = [p for p, _ in phrase_counts.most_common(6)]
        clusters.append({
            "signature": " ".join(sig),
            "count": len(rows),
            "suggestedTarget": target,
            "topBranch": branch_counts.most_common(1)[0][0] if branch_counts else "UNKNOWN",
            "examples": examples,
        })

    clusters.sort(key=lambda c: (-c["count"], c["signature"]))
    return {
        "totalRecords": len(records),
        "skippedAnachronisms": skipped_era,
        "clusterCount": len(clusters),
        "clusters": clusters,
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Cluster MissedUtteranceCollector / console.txt logs into dataset candidates.")
    ap.add_argument("inputs", nargs="+", type=Path, help="Input log/JSON/JSONL/text file(s)")
    ap.add_argument("--min-count", type=int, default=1, help="Minimum occurrences per cluster (default: 1)")
    ap.add_argument("--json", action="store_true", help="Emit machine-readable JSON")
    ap.add_argument("--limit", type=int, default=30, help="Max clusters to print (default: 30)")
    args = ap.parse_args(argv)

    missing = [p for p in args.inputs if not p.exists()]
    if missing:
        print(f"error: file(s) not found: {', '.join(str(m) for m in missing)}", file=sys.stderr)
        return 2

    recs = parse_input_records(args.inputs)
    report = cluster_records(recs, min_count=max(1, args.min_count))
    report["clusters"] = report["clusters"][: max(1, args.limit)]

    if args.json:
        print(json.dumps(report, indent=2))
        return 0

    print(
        f"Missed-Utterance Clusters: {report['clusterCount']} "
        f"(records={report['totalRecords']}, era_filtered={report['skippedAnachronisms']})"
    )
    for idx, c in enumerate(report["clusters"], 1):
        print(f"  {idx:2d}. [{c['count']:3d}x] -> {c['suggestedTarget']} ({c['topBranch']}) | sig='{c['signature']}'")
        for ex in c["examples"]:
            print(f"        - \"{ex}\"")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
