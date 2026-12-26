"""Static + live 1st-person perspective and [Tag] contract auditor for convo_sandbox.

Scans player-facing choice sources across PsychopatzCore, ProjectHoomans, and
DynamicTrading and enforces:
  1. Spoken buttons render in 1st-person voice (no 3rd-person narrator/meta verbs).
  2. Optional [Tag] intent cues use only the approved whitelist and pair with
     1st-person speech.
  3. Pure UI controls are explicitly separated as ui_utility.
"""
from __future__ import annotations

import json
from pathlib import Path
import re
from typing import Any, Optional

ALLOWED_TAGS = {
    "Bluff",
    "Truth",
    "Calm",
    "Back off",
    "Warn",
    "Intimidate",
    "Haggle",
    "Apologize",
    "Firm",
    "Dismiss",
    "Refuse",
    "Spare",
    "Pay",
    "Quiet",
    "Careful",
    "Offer",
}

ALLOWED_TAGS_LOWER = {t.lower(): t for t in ALLOWED_TAGS}

# Pure UI utility labels that are navigation/tool controls rather than speech.
UTILITY_EXACT = {
    "back",
    "cancel",
    "close",
    "view dossier",
    "show debug text",
    "back to topics",
    "start conversation again",
    "more topics...",
    "talk again about",
    "goodbye",
    "set territory",
}

# Patterns that reliably signal 3rd-person / narrator / meta button copy on spoken choices.
THIRD_PERSON_PREFIX_RE = re.compile(
    r"^(?:"
    r"ask (?:about|who|what|where|when|why|how|if|whether|for|their|them|to)\b|"
    r"tell (?:them|him|her|everyone|the )\b|"
    r"say (?:you're|your|that you)\b|"
    r"thank (?:them|him|her)\b|"
    r"check in (?:with|on)\b|"
    r"remind (?:them|him|her)\b|"
    r"order (?:them|the )\b|"
    r"cover (?:them|him|her)\b|"
    r"press (?:them|for)\b|"
    r"confront \b|"
    r"warn (?:them|him|her|aggressive)\b|"
    r"acknowledge (?:lethal|the )\b|"
    r"verify (?:bite|the )\b|"
    r"rotate (?:them|to)\b|"
    r"look to nearby\b|"
    r"keep the squad\b|"
    r"keep them focused\b|"
    r"hold formation\b|"
    r"set quarantine\b|"
    r"invite (?:to|them)\b|"
    r"confirm (?:disband|the run|it firsthand)\b|"
    r"lie about\b|"
    r"don't tell your name\b|"
    r"give a fake\b|"
    r"part ways\b|"
    r"open trading\b|"
    r"trade with\b|"
    r"double down\b|"
    r"hold your ground\b|"
    r"swap notes\b|"
    r"step back and\b|"
    r"agree to\b|"
    r"agree - |"
    r"set a hard boundary\b|"
    r"turn away and\b|"
    r"pay the toll\b|"
    r"back out of\b|"
    r"intimidate - |"
    r"refuse - |"
    r"step in - |"
    r"not your fight\b|"
    r"spare them\b|"
    r"put those tips\b|"
    r"share an old-world\b|"
    r"push back - |"
    r"tactical angle\b|"
    r"reassure - |"
    r"pitch in together\b|"
    r"admit it rattled\b|"
    r"lower weapon\b|"
    r"swap road intel\b|"
    r"bail out and\b|"
    r"grab essentials\b|"
    r"hold the doorway\b|"
    r"break out before\b|"
    r"check everyone\b|"
    r"sweep the (?:yard|perimeter)\b|"
    r"reflect warmly\b|"
    r"promise to build\b|"
    r"trade (?:an old-world|honest|local road|right now)\b|"
    r"stay practical\b|"
    r"respect their work\b|"
    r"haggle firmly\b|"
    r"call out their\b|"
    r"walk it back\b|"
    r"drop the argument\b|"
    r"offer to supply\b|"
    r"fortify here\b|"
    r"pack up and\b|"
    r"split what we\b|"
    r"check packs\b|"
    r"run it back\b|"
    r"drop it off\b|"
    r"hold onto it\b|"
    r"cut the chatter\b|"
    r"wait for a quieter\b|"
    r"click \b|select \b|choose \b"
    r")",
    re.IGNORECASE,
)

# Category / menu nouns that are meta-headers instead of spoken lines.
META_CATEGORY_EXACT = {
    "ask about...",
    "greeting",
    "personal",
    "relationship",
    "work / orders",
    "give gift",
    "trade with merchant",
    "ask about the merchant",
}

TAG_PREFIX_RE = re.compile(r"^\[([^\]]+)\]\s*(.*)$")


def normalize_repo_filter(repo: Optional[str]) -> Optional[str]:
    if not repo:
        return None
    s = repo.strip().lower()
    if s in ("", "all", "*"):
        return None
    if s in ("core", "psychopatzcore"):
        return "PsychopatzCore"
    if s in ("hoomans", "ph", "projecthoomans"):
        return "ProjectHoomans"
    if s in ("dt", "dtcommon", "dynamictrading"):
        return "DynamicTrading"
    return repo


def classify_choice_text(text: str, kind: str = "spoken") -> dict[str, Any]:
    """Classify a single choice display string against the 1st-person + [Tag] contract."""
    raw = str(text or "").strip()
    if not raw:
        return {"status": "error", "code": "empty_label", "text": raw}
    if kind in ("ui_utility", "story_cancel", "reopen"):
        return {"status": "ok", "code": "ui_utility", "text": raw}

    low = raw.lower()
    if low in UTILITY_EXACT:
        return {"status": "info", "code": "utility_candidate", "text": raw}

    tag_used = None
    body = raw
    m = TAG_PREFIX_RE.match(raw)
    if m:
        tag_raw = m.group(1).strip()
        body = m.group(2).strip()
        canonical = ALLOWED_TAGS_LOWER.get(tag_raw.lower())
        if not canonical:
            return {
                "status": "error",
                "code": "invalid_tag",
                "tag": tag_raw,
                "text": raw,
            }
        tag_used = canonical
        if not body:
            return {
                "status": "error",
                "code": "tag_without_speech",
                "tag": tag_raw,
                "text": raw,
            }

    body_low = body.lower()
    if body_low in META_CATEGORY_EXACT or THIRD_PERSON_PREFIX_RE.search(body):
        return {
            "status": "error",
            "code": "third_person_or_meta",
            "tag": tag_used,
            "text": raw,
        }

    # Catch narrator-style " - " dash instructions with 3rd-person pronouns ("them/their").
    if re.search(r"\b(?:them|their|themselves)\b", body_low) and " - " in body:
        return {
            "status": "error",
            "code": "third_person_dash_summary",
            "tag": tag_used,
            "text": raw,
        }

    return {"status": "ok", "code": "first_person", "tag": tag_used, "text": raw}


def _scan_json_ui(path: Path, owner: str, repo_root: Path) -> list[dict[str, Any]]:
    findings: list[dict[str, Any]] = []
    if not path.is_file():
        return findings
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [{
            "owner": owner,
            "source": str(path.relative_to(repo_root)),
            "key": "<json>",
            "code": "json_parse_error",
            "text": str(exc),
        }]
    rel = str(path.relative_to(repo_root))
    for k, v in sorted(data.items()):
        if not isinstance(v, str):
            continue
        kl = k.lower()
        # Only audit player-clickable choice/suggestion/category labels (skip debugger/panel/tooltip/status strings).
        is_choice_key = (
            ("_label" in kl or ".label" in kl or "_category_" in kl or "_choice_" in kl)
            and "_debugger_" not in kl
            and "_group_" not in kl
            and ".group." not in kl
            and "_tooltip" not in kl
            and ".tooltip" not in kl
            and "_title" not in kl
            and ".title" not in kl
            and "_panel_" not in kl
            and "_setting" not in kl
            and "_status_" not in kl
            and "_locked_" not in kl
            and "showdebugtext" not in kl
            and "viewdossier" not in kl
            and "back_label" not in kl
            and "back.label" not in kl
        )
        if not is_choice_key:
            continue
        res = classify_choice_text(v, "spoken")
        if res["status"] == "error":
            findings.append({
                "owner": owner,
                "source": rel,
                "key": k,
                "code": res["code"],
                "text": v,
                "tag": res.get("tag"),
            })
    return findings


def _scan_lua_choices(path: Path, owner: str, repo_root: Path, mode: str) -> list[dict[str, Any]]:
    findings: list[dict[str, Any]] = []
    if not path.is_file():
        return findings
    rel = str(path.relative_to(repo_root))
    lines = path.read_text(encoding="utf-8", errors="ignore").splitlines()
    for idx, line in enumerate(lines, 1):
        # Skip comments
        stripped = line.strip()
        if stripped.startswith("--"):
            continue
        if mode == "story":
            pattern = re.compile(r'\blabel\s*=\s*"([^"]+)"')
        elif mode == "register_ui":
            pattern = re.compile(r'\["labelFallback"\]\s*=\s*"([^"]+)"|\blabelFallback\s*=\s*"([^"]+)"')
        else:
            pattern = re.compile(r'\b(?:label|labelFallback)\s*=\s*"([^"]+)"')
        for m in pattern.finditer(line):
            val = next((g for g in m.groups() if g is not None), "")
            if not val:
                continue
            # Skip known explicit UI utilities in RootChoices
            if val.strip().lower() in UTILITY_EXACT:
                continue
            res = classify_choice_text(val, "spoken")
            if res["status"] == "error":
                findings.append({
                    "owner": owner,
                    "source": f"{rel}:{idx}",
                    "key": mode,
                    "code": res["code"],
                    "text": val,
                    "tag": res.get("tag"),
                })
    return findings


def run_static_ui_audit(workshop_root: Path, repo_filter: Optional[str] = None) -> dict[str, Any]:
    """Scan all 3 repos' static player-facing choice definitions."""
    norm_owner = normalize_repo_filter(repo_filter)
    findings: list[dict[str, Any]] = []
    scanned_files = 0

    def want(owner: str) -> bool:
        return norm_owner is None or norm_owner == owner

    # 1. PsychopatzCore
    if want("PsychopatzCore"):
        core = workshop_root / "psychopatzCore" / "Contents" / "mods" / "PsychopatzCore"
        for p in [core / "common" / "media" / "translation" / "EN" / "Conversation" / "UI.json"]:
            if p.is_file():
                scanned_files += 1
                findings.extend(_scan_json_ui(p, "PsychopatzCore", workshop_root))
        for p in sorted((core / "common" / "media" / "lua" / "shared" / "PsychopatzCore" / "ConvoEngine" / "UI").rglob("*.lua")):
            scanned_files += 1
            findings.extend(_scan_lua_choices(p, "PsychopatzCore", workshop_root, "register_ui"))
        for p in sorted((core / "common" / "media" / "lua" / "shared" / "PsychopatzCore" / "Dialogue" / "Stories").rglob("*.lua")):
            scanned_files += 1
            findings.extend(_scan_lua_choices(p, "PsychopatzCore", workshop_root, "story"))

    # 2. ProjectHoomans
    if want("ProjectHoomans"):
        ph = workshop_root / "ProjectHoomans" / "Contents" / "mods" / "ProjectHoomans"
        for p in [
            ph / "common" / "media" / "translation" / "EN" / "Conversation" / "UI.json",
            ph / "common" / "media" / "translation" / "EN" / "Conversation" / "Text" / "UI_PNC_Conversation.json",
        ]:
            if p.is_file():
                scanned_files += 1
                findings.extend(_scan_json_ui(p, "ProjectHoomans", workshop_root))
        for p in sorted((ph / "common" / "media" / "lua" / "shared" / "PNC" / "ConvoEngine" / "UI").rglob("*.lua")):
            scanned_files += 1
            findings.extend(_scan_lua_choices(p, "ProjectHoomans", workshop_root, "register_ui"))
        for p in sorted((ph / "common" / "media" / "lua" / "shared" / "PNC" / "Dialogue" / "Stories").rglob("*.lua")):
            scanned_files += 1
            findings.extend(_scan_lua_choices(p, "ProjectHoomans", workshop_root, "story"))
        for rel_glob in [
            "42.23/media/lua/shared/PNC/ConvoEngine/Topics/*.lua",
            "42.23/media/lua/shared/PNC/ConvoEngine/Suggestions/*.lua",
            "42.23/media/lua/shared/PNC/ConvoEngine/Dialogue/ResponseCatalog_PoolOffers.lua",
            "42.23/media/lua/shared/PNC/ConvoEngine/Dialogue/InjuryTriageOffers.lua",
            "42.23/media/lua/shared/PNC/ConvoEngine/PNC_CoreSemanticPack.lua",
        ]:
            for p in sorted(ph.glob(rel_glob)):
                scanned_files += 1
                findings.extend(_scan_lua_choices(p, "ProjectHoomans", workshop_root, "lua"))

    # 3. DynamicTrading
    if want("DynamicTrading"):
        dt = workshop_root / "DynamicTrading" / "Contents" / "mods" / "DTCommon"
        for p in sorted((dt / "common" / "media" / "lua" / "shared" / "DTCommon" / "Dialogue" / "Stories").rglob("*.lua")):
            scanned_files += 1
            findings.extend(_scan_lua_choices(p, "DynamicTrading", workshop_root, "story"))
        for rel_glob in [
            "42.23/media/lua/shared/DTCommon/Conversation/Topics/*.lua",
            "42.23/media/lua/client/DTCommon/Conversation/DTCommon_TraderConvoChoices.lua",
            "42.23/media/lua/client/DTCommon/Conversation/DTCommon_TraderConvoPolicy.lua",
        ]:
            for p in sorted(dt.glob(rel_glob)):
                scanned_files += 1
                findings.extend(_scan_lua_choices(p, "DynamicTrading", workshop_root, "lua"))

    by_owner: dict[str, int] = {}
    by_code: dict[str, int] = {}
    by_file: dict[str, int] = {}
    for f in findings:
        by_owner[f["owner"]] = by_owner.get(f["owner"], 0) + 1
        by_code[f["code"]] = by_code.get(f["code"], 0) + 1
        base = f["source"].split(":", 1)[0]
        by_file[base] = by_file.get(base, 0) + 1

    top_files = sorted(by_file.items(), key=lambda kv: (-kv[1], kv[0]))[:20]
    return {
        "ownerFilter": norm_owner,
        "scannedFiles": scanned_files,
        "findingCount": len(findings),
        "byOwner": by_owner,
        "byCode": by_code,
        "topFiles": [{"file": k, "count": v} for k, v in top_files],
        "findings": findings,
    }


def audit_live_choices(choices: list[dict[str, Any]], context_tag: str = "") -> list[dict[str, Any]]:
    """Audit live rendered choice rows returned by sandbox_worker.lua."""
    issues: list[dict[str, Any]] = []
    for ch in choices or []:
        kind = str(ch.get("kind") or "spoken")
        lbl = str(ch.get("label") or "")
        utt = str(ch.get("utterance") or "")
        res = classify_choice_text(lbl, kind)
        if res["status"] == "error":
            issues.append({
                "context": context_tag,
                "id": ch.get("id"),
                "source": ch.get("source"),
                "kind": kind,
                "code": res["code"],
                "label": lbl,
                "utterance": utt,
            })
        elif utt and lbl and utt.strip().lower() != lbl.strip().lower() and kind not in ("ui_utility", "story_cancel", "reopen", "farewell"):
            # Flag label != spoken utterance drift when label is not a tagged version of utterance
            stripped_lbl = TAG_PREFIX_RE.sub(r"\2", lbl).strip().lower()
            if stripped_lbl != utt.strip().lower():
                issues.append({
                    "context": context_tag,
                    "id": ch.get("id"),
                    "source": ch.get("source"),
                    "kind": kind,
                    "code": "label_utterance_mismatch",
                    "label": lbl,
                    "utterance": utt,
                })
    return issues
