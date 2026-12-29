#!/usr/bin/env python3
"""Ingest saved local Semantic Telemetry or `--triage-misses --json` reports into
an intent dataset JSON. Deduplicates labeled sentences and appends them to
matching intent entries (supporting optional --bucket filtering such as
PARAPHRASE_GAP for unified miss-triage workflows).
"""
import argparse
import json
from pathlib import Path


def load_reports(path: Path):
    text = path.read_text(encoding="utf-8").strip()
    if not text:
        return []
    if text.startswith("["):
        return json.loads(text)
    if text.startswith("{"):
        try:
            obj = json.loads(text)
            if isinstance(obj, dict) and obj.get("mode") == "triage_misses" and isinstance(obj.get("items"), list):
                return obj["items"]
            return [obj]
        except json.JSONDecodeError:
            pass
    out = []
    for line in text.splitlines():
        line = line.strip()
        if line:
            obj = json.loads(line)
            if isinstance(obj, dict) and obj.get("mode") == "triage_misses" and isinstance(obj.get("items"), list):
                out.extend(obj["items"])
            else:
                out.append(obj)
    return out


def main():
    ap = argparse.ArgumentParser(description="Ingest semantic telemetry or --triage-misses JSON into an intent dataset.")
    ap.add_argument("--telemetry", required=True, help="Path to telemetry or --triage-misses .json/.jsonl file")
    ap.add_argument("--dataset", required=True, help="Path to intent dataset JSON file")
    ap.add_argument("--bucket", default=None, help="Optional triage bucket filter (e.g. PARAPHRASE_GAP)")
    ap.add_argument("--default-intent", default=None, help="Fallback intent ID for unlabeled PARAPHRASE_GAP items")
    args = ap.parse_args()

    t_path = Path(args.telemetry)
    d_path = Path(args.dataset)
    dataset = json.loads(d_path.read_text(encoding="utf-8"))
    by_id = {str(e["id"]).upper(): e for e in dataset.get("intents", [])}
    by_action = {str(e.get("action") or "").upper(): e for e in dataset.get("intents", []) if e.get("action")}

    added = 0
    skipped_bucket = 0
    for rep in load_reports(t_path):
        if args.bucket and str(rep.get("bucket") or "") != args.bucket:
            skipped_bucket += 1
            continue
        sentence = str(rep.get("sentence") or rep.get("rawText") or rep.get("text") or "").strip()
        label = str(
            rep.get("selectedSemantic")
            or rep.get("expectedAction")
            or rep.get("intentId")
            or args.default_intent
            or ""
        ).strip().upper()
        if not sentence or not label:
            continue
        target = by_id.get(label) or by_action.get(label)
        if not target:
            continue
        existing = {s.lower().strip() for s in target.get("examples", [])}
        if sentence.lower() not in existing:
            target.setdefault("examples", []).append(sentence)
            added += 1

    if added > 0:
        d_path.write_text(json.dumps(dataset, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"[ingest_telemetry] Added {added} new example(s) to {d_path} (filtered_out={skipped_bucket})")


if __name__ == "__main__":
    raise SystemExit(main())
