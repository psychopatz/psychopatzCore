#!/usr/bin/env python3
"""EN-only collision-checked synonym mining tool (OEWN CC-BY 4.0 + Moby Public Domain).

Reads offline OEWN & Moby survival synset extracts, applies:
  1. Pure ASCII + 1993 Knox Country era blocklist
  2. Cross-domain collision check against all 13 input lexicons (*_en.json)
  3. PZ survival guard check
  4. CLINC150 1,000-query OOS collision filter (rejects high-OOD-risk tokens)

Never writes into Contents/mods/ directly — outputs a curated candidate report
for human/agent review before folding into lexicons/intents/surface packs.
"""
from __future__ import annotations

import argparse
from collections import Counter
import json
import re
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = REPO_ROOT / "tools"
LEX_DIR = TOOLS_DIR / "nlp_datasets" / "lexicons"
UPSTREAM_DIR = LEX_DIR / "upstream"
CLINC_OOS_PATH = UPSTREAM_DIR / "clinc150_oos.json"
MOBY_PATH = UPSTREAM_DIR / "moby_survival_extract.json"
OEWN_PATH = UPSTREAM_DIR / "oewn_survival_synsets.json"

if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from compile_affect_lexicon import ERA_1993_BLOCKLIST, NEUTRAL_OOD_BLOCKLIST  # noqa: E402
from compile_lexicon import PZ_SURVIVAL_GUARDS  # noqa: E402

SEED_TO_DOMAIN = {
    "bandage": "medical_and_wounds",
    "bleeding": "medical_and_wounds",
    "wound": "medical_and_wounds",
    "fracture": "medical_and_wounds",
    "splint": "medical_and_wounds",
    "stitch": "medical_and_wounds",
    "disinfect": "medical_and_wounds",
    "painkiller": "medical_and_wounds",
    "bruise": "medical_and_wounds",
    "infection": "medical_and_wounds",
    "fever": "medical_and_wounds",
    "burn": "medical_and_wounds",
    "retreat": "tactics_and_vehicles",
    "flank": "tactics_and_vehicles",
    "stealth": "tactics_and_vehicles",
    "regroup": "tactics_and_vehicles",
    "ambush": "tactics_and_vehicles",
    "patrol": "tactics_and_vehicles",
    "barricade": "tactics_and_vehicles",
    "car": "tactics_and_vehicles",
    "truck": "tactics_and_vehicles",
    "trunk": "tactics_and_vehicles",
    "vehicle": "tactics_and_vehicles",
    "convoy": "tactics_and_vehicles",
    "barter": "trade_and_economy",
    "bargain": "trade_and_economy",
    "discount": "trade_and_economy",
    "expensive": "trade_and_economy",
    "scarce": "trade_and_economy",
    "stock": "trade_and_economy",
    "price": "trade_and_economy",
    "caravan": "trade_and_economy",
    "swindle": "trade_and_economy",
    "haggle": "trade_and_economy",
    "merchandise": "trade_and_economy",
    "starving": "survival_slang",
    "exhausted": "survival_slang",
    "freezing": "survival_slang",
    "drenched": "survival_slang",
    "downpour": "survival_slang",
    "rations": "survival_slang",
    "ammunition": "survival_slang",
    "shelter": "survival_slang",
    "terrified": "emotions_and_states",
    "anxious": "emotions_and_states",
    "furious": "emotions_and_states",
    "heartbroken": "emotions_and_states",
    "relieved": "emotions_and_states",
    "hopeful": "emotions_and_states",
    "paranoid": "emotions_and_states",
    "weary": "emotions_and_states",
    "spooked": "emotions_and_states",
}

PHRASE_RE = re.compile(r"^[a-z][a-z\- ]{2,24}[a-z]$")


def load_existing_aliases() -> dict[str, set[str]]:
    """Map every alias/canonical across all 13 *_en.json input lexicons to its domains."""
    alias_domains: dict[str, set[str]] = {}
    for fp in sorted(LEX_DIR.glob("*_en.json")):
        doc = json.loads(fp.read_text(encoding="utf-8"))
        dom = str(doc.get("domain") or fp.stem)
        for e in doc.get("entries") or []:
            terms = [str(e.get("canonical") or "").lower().strip()]
            terms.extend(str(a).lower().strip() for a in (e.get("aliases") or []))
            for t in terms:
                if t:
                    alias_domains.setdefault(t, set()).add(dom)
    return alias_domains


def load_clinc_oos_counts() -> Counter[str]:
    counts: Counter[str] = Counter()
    if not CLINC_OOS_PATH.exists():
        return counts
    data = json.loads(CLINC_OOS_PATH.read_text(encoding="utf-8"))
    for q in data.get("queries") or []:
        low = str(q).lower()
        toks = set(re.findall(r"[a-z]{3,}", low))
        for t in toks:
            counts[t] += 1
        words = re.findall(r"[a-z]+", low)
        for i in range(len(words) - 1):
            counts[f"{words[i]} {words[i+1]}"] += 1
    return counts


def mine_candidates(
    sources: list[tuple[str, Path]],
    domain_filter: str = "all",
    max_ood_hits: int = 1,
) -> dict[str, Any]:
    existing = load_existing_aliases()
    oos_counts = load_clinc_oos_counts()
    rejected: Counter[str] = Counter()
    by_domain: dict[str, dict[str, list[dict[str, Any]]]] = {}
    seen_global: set[str] = set()

    for src_name, src_path in sources:
        if not src_path.exists():
            continue
        doc = json.loads(src_path.read_text(encoding="utf-8"))
        synsets = doc.get("synsets") or {}
        for head, raw_list in sorted(synsets.items()):
            head_l = str(head).strip().lower()
            target_dom = SEED_TO_DOMAIN.get(head_l, "general")
            if domain_filter != "all" and target_dom != domain_filter:
                continue
            for raw in raw_list:
                cand = str(raw).strip().lower()
                if not cand or cand == head_l:
                    continue
                if any(ord(c) > 127 for c in cand) or not PHRASE_RE.match(cand):
                    rejected["invalid_format"] += 1
                    continue
                toks = cand.split()
                if len(toks) > 3:
                    rejected["too_long"] += 1
                    continue
                if any(t in ERA_1993_BLOCKLIST for t in toks) or cand in ERA_1993_BLOCKLIST:
                    rejected["era_1993_blocked"] += 1
                    continue
                if cand in NEUTRAL_OOD_BLOCKLIST or cand in PZ_SURVIVAL_GUARDS:
                    rejected["neutral_or_guard"] += 1
                    continue
                if cand in existing:
                    if target_dom in existing[cand]:
                        rejected["already_present"] += 1
                    else:
                        rejected["cross_domain_collision"] += 1
                    continue
                ood_hits = oos_counts.get(cand, 0)
                if len(toks) == 1 and ood_hits > max_ood_hits:
                    rejected["clinc_ood_collision"] += 1
                    continue
                if cand in seen_global:
                    continue
                seen_global.add(cand)
                by_domain.setdefault(target_dom, {}).setdefault(head_l, []).append({
                    "alias": cand,
                    "source": src_name,
                    "clincOosHits": ood_hits,
                })

    total_kept = sum(len(v) for heads in by_domain.values() for v in heads.values())
    return {
        "lang": "EN",
        "totalCandidates": total_kept,
        "rejectedCounts": dict(rejected.most_common()),
        "domains": by_domain,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Mine collision-free 1993 EN synonym candidates (OEWN + Moby).")
    ap.add_argument("--domain", default="all", help="filter by target lexicon domain or 'all'")
    ap.add_argument("--max-ood-hits", type=int, default=1, help="max allowed CLINC150 OOS occurrences (default: 1)")
    ap.add_argument("--json", action="store_true", help="emit JSON report")
    args = ap.parse_args()

    sources = [("OEWN_CCBY4", OEWN_PATH), ("Moby_PD", MOBY_PATH)]
    report = mine_candidates(sources, domain_filter=args.domain, max_ood_hits=args.max_ood_hits)
    if args.json:
        print(json.dumps(report, indent=2))
        return 0

    print(
        f"EN Synonym Mining Report (OEWN CC-BY 4.0 + Moby Public Domain): "
        f"{report['totalCandidates']} collision-free candidates | rejected={report['rejectedCounts']}"
    )
    for dom, heads in sorted(report["domains"].items()):
        cnt = sum(len(v) for v in heads.values())
        print(f"\n[{dom}] ({cnt} candidates)")
        for head, items in sorted(heads.items()):
            sample = ", ".join(it["alias"] for it in items[:10])
            print(f"  {head:16s} -> {sample}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
