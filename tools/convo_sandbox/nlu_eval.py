"""Held-out NLU evaluation & confusion matrix runner for convo_sandbox.

Evaluates suites under tools/convo_sandbox/eval_suites/*.json through the live
Lua 5.1 sandbox worker (PsychopatzSemantic + DialoguePolicy + TopicRegistry).
Supports filtering by --repo (core|hoomans|dt|all) and --suite (<tag>|all).
"""
from __future__ import annotations

from collections import Counter, defaultdict
import json
from pathlib import Path
from typing import Any, Optional

from ui_perspective_audit import normalize_repo_filter


def _actual_label(res: dict[str, Any]) -> str:
    tr = res.get("trace") or {}
    parse = res.get("parse") or tr.get("parse") or {}
    action = parse.get("action")
    intent = parse.get("intent") or tr.get("intent")
    branch = tr.get("branch") or "UNKNOWN"
    conf = float(parse.get("confidence") or 0.0)
    if conf <= 0.0 and branch == "ASK_CLARIFICATION":
        return "NO_MATCH"
    if action:
        return f"{intent}:{action}"
    if parse.get("subject"):
        return f"{intent}:{parse['subject']}"
    return str(intent or branch)


def load_eval_cases(
    suites_dir: Path,
    explicit_path: Optional[str] = None,
    repo_filter: Optional[str] = None,
    suite_filter: Optional[str] = None,
) -> list[dict[str, Any]]:
    norm_owner = normalize_repo_filter(repo_filter)
    norm_suite = (suite_filter or "").strip().lower()
    if norm_suite in ("", "all", "*"):
        norm_suite = ""

    if explicit_path:
        p = Path(explicit_path)
        files = [p] if p.is_file() else sorted(p.glob("*.json")) if p.is_dir() else []
    else:
        files = sorted(suites_dir.glob("*.json")) if suites_dir.is_dir() else []

    cases: list[dict[str, Any]] = []
    for fp in files:
        data = json.loads(fp.read_text(encoding="utf-8"))
        file_owner = normalize_repo_filter(data.get("owner")) if isinstance(data, dict) else None
        raw_cases = data.get("cases", []) if isinstance(data, dict) else data
        for idx, c in enumerate(raw_cases):
            if not isinstance(c, dict):
                continue
            owner = normalize_repo_filter(c.get("owner")) or file_owner or "ProjectHoomans"
            category = str(c.get("category") or "general").lower()
            if norm_owner and owner != norm_owner:
                continue
            if norm_suite and norm_suite not in (category, fp.stem.lower()):
                continue
            entry = dict(c)
            entry["_owner"] = owner
            entry["_suite"] = fp.stem
            entry["_name"] = str(c.get("name") or f"{fp.stem}[{idx}]")
            entry["_category"] = category
            cases.append(entry)
    return cases


def run_nlu_eval(
    client: Any,
    npc_id: str,
    suites_dir: Path,
    explicit_path: Optional[str] = None,
    repo_filter: Optional[str] = None,
    suite_filter: Optional[str] = None,
) -> dict[str, Any]:
    cases = load_eval_cases(suites_dir, explicit_path, repo_filter, suite_filter)
    passed = 0
    failed = 0
    by_category: dict[str, dict[str, int]] = defaultdict(lambda: {"passed": 0, "failed": 0})
    confusion: Counter[tuple[str, str]] = Counter()
    failures: list[dict[str, Any]] = []
    ood_total = 0
    ood_fps = 0

    for c in cases:
        client.send({"cmd": "RESET"})
        for path, val in (c.get("sets") or {}).items():
            val_str = "true" if val is True else "false" if val is False else str(val)
            client.send({"cmd": "SET", "npcId": npc_id, "path": path, "value": val_str})

        req = {
            "cmd": "EVAL_NLU",
            "npcId": npc_id,
            "text": str(c.get("text") or ""),
            "setupTurns": c.get("setupTurns") or [],
            "overrides": c.get("overrides") or None,
            "auditContext": True,
            "reset": True,
        }
        res = client.send(req).get("result") or {}
        tr = res.get("trace") or {}
        parse = res.get("parse") or tr.get("parse") or {}
        got_intent = parse.get("intent")
        got_action = parse.get("action")
        got_subject = parse.get("subject")
        got_branch = tr.get("branch")
        got_conf = float(parse.get("confidence") or 0.0)
        got_label = _actual_label(res)
        expected_label = str(
            c.get("expectLabel")
            or (
                "NO_MATCH" if c.get("expectNoMatch")
                else f"{c.get('expectIntent')}:{c.get('expectAction')}" if c.get("expectAction")
                else f"{c.get('expectIntent')}:{c.get('expectSubject')}" if c.get("expectSubject")
                else c.get("expectIntent") or c.get("expectBranch") or "?"
            )
        )

        errs: list[str] = []
        if c.get("expectNoMatch"):
            ood_total += 1
            if got_conf > 0.0 or got_branch != "ASK_CLARIFICATION":
                ood_fps += 1
                errs.append(f"expected no_match, got {got_label} (conf={got_conf:.2f}, branch={got_branch})")
        else:
            if c.get("expectIntent") and got_intent != c["expectIntent"]:
                errs.append(f"intent={got_intent!r} != {c['expectIntent']!r}")
            if "expectAction" in c and got_action != c["expectAction"]:
                errs.append(f"action={got_action!r} != {c['expectAction']!r}")
            if c.get("expectSubject") and got_subject != c["expectSubject"]:
                errs.append(f"subject={got_subject!r} != {c['expectSubject']!r}")
            if c.get("expectBranch") and got_branch != c["expectBranch"]:
                errs.append(f"branch={got_branch!r} != {c['expectBranch']!r}")
            elif got_branch == "ASK_CLARIFICATION" and c.get("expectBranch") != "ASK_CLARIFICATION":
                errs.append(
                    f"unexpected ASK_CLARIFICATION (conf={got_conf:.2f}, pattern={parse.get('patternID')!r})"
                )
            if c.get("forbidBranch") and got_branch == c["forbidBranch"]:
                errs.append(f"forbidden branch={got_branch!r}")
            if c.get("forbidAction") and got_action == c["forbidAction"]:
                errs.append(f"forbidden action={got_action!r}")

        confusion[(expected_label, got_label)] += 1
        cat = c["_category"]
        if errs:
            failed += 1
            by_category[cat]["failed"] += 1
            failures.append({
                "name": c["_name"],
                "owner": c["_owner"],
                "category": cat,
                "text": c.get("text"),
                "expected": expected_label,
                "actual": got_label,
                "branch": got_branch,
                "confidence": round(got_conf, 3),
                "patternID": parse.get("patternID"),
                "reply": res.get("reply"),
                "errors": errs,
            })
        else:
            passed += 1
            by_category[cat]["passed"] += 1

    total = passed + failed
    acc = round((passed / total) * 100.0, 1) if total > 0 else 100.0
    conf_rows = [
        {"expected": exp, "actual": act, "count": cnt}
        for (exp, act), cnt in sorted(confusion.items(), key=lambda kv: (-kv[1], kv[0]))
        if exp != act
    ]
    return {
        "total": total,
        "passed": passed,
        "failed": failed,
        "accuracyPct": acc,
        "oodTotal": ood_total,
        "oodFalsePositives": ood_fps,
        "byCategory": dict(sorted(by_category.items())),
        "confusionErrors": conf_rows,
        "failures": failures,
    }


def format_nlu_eval_text(report: dict[str, Any]) -> str:
    lines = [
        f"NLU Eval: {report['passed']}/{report['total']} passed ({report['accuracyPct']}%) | "
        f"OOD false positives: {report['oodFalsePositives']}/{report['oodTotal']}",
    ]
    for cat, stats in report.get("byCategory", {}).items():
        tot = stats["passed"] + stats["failed"]
        lines.append(f"  [{cat:16s}] {stats['passed']:2d}/{tot:2d} passed")
    if report.get("confusionErrors"):
        lines.append("Confusion Matrix (mismatches):")
        for row in report["confusionErrors"][:20]:
            lines.append(f"  expected={row['expected']:26s} -> actual={row['actual']:26s} (x{row['count']})")
    if report.get("failures"):
        lines.append("Failures:")
        for f in report["failures"][:25]:
            lines.append(
                f"  FAIL {f['name']:28s} [{f['category']}] {f['text']!r} -> "
                f"{f['actual']} ({f['branch']}, {int(round(f['confidence']*100))}%) | {'; '.join(f['errors'])}"
            )
    return "\n".join(lines)
