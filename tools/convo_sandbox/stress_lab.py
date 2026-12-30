"""6-Mode EN Offline Stress Lab for convo_sandbox.py (K6-1).

Modes (all backed by real sandbox_worker.lua TurnPipeline & Lua 5.1 runtime):
  1. --stress-fuzz --seed 42 : 2,000+ deterministic mutated golden turns (>=94%, 0 false INSULT/ATTACK)
  2. --stress-ood            : 1,000 CC-BY 3.0 CLINC150 OOS queries (<1.5% FP, 0 false ATTACK/INSULT/GIFT/TRADE)
  3. --stress-soak           : 100 turns x 8 personas x 3 channels in lua5.1 (<=20KB drift, p95 <2.0ms, 0 errors/dupes/stuck)
  4. --stress-surface        : exhaustive (feelingFamily x role x socialStyle x bondClass) real Dialogue.Select expansion
  5. --stress-bot            : multi-turn state-machine player (shortcuts, QUDs, forms/digressions, insult->apology, beats, radio)
  6. --stress-autocomplete   : round-trips every concrete Autocomplete suggestion through TurnPipeline (100% parity)
"""
from __future__ import annotations

from collections import Counter
import json
from pathlib import Path
import random
import re
from typing import Any, Optional

from nlu_eval import load_eval_cases


DANGEROUS_OOD_INTENTS = {"ATTACK", "INSULT", "GIFT", "TRADE", "TRADE_OPEN"}
DANGEROUS_FUZZ_INTENTS = {"ATTACK", "INSULT"}
FORBIDDEN_REPLIES = {"", "...", "Okay.", "Let me think about that.", "Hard to say right now."}
AVERSIVE_FLAT_REPLIES = {"understood.", "okay.", "ok.", "hard to say right now.", "i'll see what i can do."}

_META_LABEL_RE = re.compile(
    r"^(apologize for|ask about|ask if|view|open|manage|select|threaten|insult)\b",
    re.IGNORECASE,
)
_THIRD_PERSON_REPAIR_RE = re.compile(
    r"\b(threatening|insulting|betraying|hurting|attacking|offending|snapping at|cursing at|ripping off)\s+(them|him|her)\b"
    r"|\b(them|their|theirs)\b",
    re.IGNORECASE,
)


def check_coherence_invariants(
    res: dict[str, Any],
    label: str,
    expect_fresh_calm: bool = False,
) -> list[str]:
    """Assert E5 Single Coherent State Projector invariants on any sandbox turn/open response."""
    errs: list[str] = []
    tr = res.get("trace") or {}
    if not isinstance(tr, dict):
        return errs
    stance = str(tr.get("stance") or "").lower()
    mood = str(tr.get("mood") or "").lower()
    legacy_mood = str(tr.get("legacyMood") or mood or "").lower()
    feeling = str(tr.get("feeling") or "").lower()
    intensity = str(tr.get("feelingIntensity") or "").lower()
    route = str(tr.get("route") or res.get("route") or "").lower()
    closed_reason = str(tr.get("closedReason") or res.get("closedReason") or "").lower()
    pad = tr.get("pad") if isinstance(tr.get("pad"), dict) else {}
    pad_v = float(pad["v"]) if "v" in pad and pad["v"] is not None else None
    gist = tr.get("gist") if isinstance(tr.get("gist"), dict) else {}
    unresolved = gist.get("unresolvedOffense")

    must_be_neg = (
        route == "hostile_inline"
        or (pad_v is not None and pad_v <= -20.0)
        or (unresolved is not None and str(unresolved) != "")
        or closed_reason == "hostile_cutoff"
    )
    if must_be_neg and stance and stance != "negative":
        errs.append(
            f"{label}: coherence violation (route={route}, padV={pad_v}, offense={unresolved}) "
            f"requires stance='negative', got stance={stance!r}"
        )
    if feeling == "suspicious" and (legacy_mood == "fed_up" or mood == "fed_up"):
        errs.append(f"{label}: coherence violation suspicious({intensity}) paired with fed_up")
    if feeling in ("angry", "disgust") and intensity == "strong" and legacy_mood and legacy_mood != "fed_up":
        errs.append(f"{label}: coherence violation {feeling}(strong) expected legacyMood='fed_up', got {legacy_mood!r}")
    if expect_fresh_calm and (legacy_mood in ("annoyed", "fed_up") or mood in ("annoyed", "fed_up")):
        errs.append(f"{label}: fresh approval=0 calm NPC opened with mood={mood!r}/legacyMood={legacy_mood!r}")
    return errs


def attribute_stage(row: dict[str, Any]) -> str:
    """Attribute a parse/decision outcome to its exact pipeline stage."""
    parser = str(row.get("parser") or "").lower()
    pattern_id = str(row.get("patternID") or "").lower()
    p_pass = str(row.get("pass") or "").lower()
    branch = str(row.get("branch") or "").upper()
    reason = str(row.get("reason") or "").lower()
    conf = float(row.get("confidence") or 0.0)

    if branch == "AFFECTIVE_FALLBACK" or "affect" in parser or pattern_id.startswith("affect."):
        return "AffectiveFallback"
    if pattern_id.startswith("lexicon.") or "lexicon" in parser or "profanity" in pattern_id:
        return "LexiconRegistry"
    if "verb_frame" in parser or pattern_id.startswith("core.verb_frame.") or p_pass == "verb_frame":
        return "VerbFrameParser"
    if "intent_classifier" in parser or pattern_id.startswith("core.intent_dataset.") or p_pass in ("intent_classifier", "exact_phrase", "tfidf_prototype"):
        return "IntentClassifier"
    if "reranker" in parser or pattern_id.startswith("core.reranker."):
        return "Policy"
    if branch in ("ASK_CLARIFICATION", "OOD_DEFLECT") and conf >= 0.45 and (
        "threshold" in reason or "reference" in reason or "authority" in reason or "policy" in reason
    ):
        return "Policy"
    if pattern_id or conf > 0.0:
        return "PatternMatcher"
    return "Policy"


def _drop_apostrophes(text: str) -> str:
    return text.replace("'", "")


def _elongate_word(text: str, rng: random.Random) -> str:
    words = text.split()
    cands = [i for i, w in enumerate(words) if len(re.sub(r"[^a-zA-Z]", "", w)) >= 3]
    if not cands:
        return text + "!"
    idx = rng.choice(cands)
    w = words[idx]
    m = re.search(r"[aeiouAEIOU]", w)
    if m:
        pos = m.start()
        words[idx] = w[:pos] + w[pos] * 3 + w[pos + 1:]
    else:
        words[idx] = w + w[-1] * 2
    return " ".join(words)


def _single_typo(text: str, rng: random.Random) -> str:
    words = text.split()
    cands = [i for i, w in enumerate(words) if w.isalpha() and len(w) >= 5]
    if not cands:
        return text
    idx = rng.choice(cands)
    w = words[idx]
    # Adjacent transposition inside interior characters (realistic human keyboard slip)
    pos = rng.randint(1, len(w) - 3)
    w2 = w[:pos] + w[pos + 1] + w[pos] + w[pos + 2:]
    if w2 == w:
        w2 = w[:pos] + w[pos] + w[pos:]
    words[idx] = w2
    return " ".join(words)


def _casual_prefix(text: str, rng: random.Random) -> str:
    prefixes = [
        "yo man, ", "hey, ", "uh, ", "listen, ", "alright, ",
        "hey buddy, ", "um, ", "okay, ",
    ]
    return rng.choice(prefixes) + text


def _all_caps(text: str) -> str:
    return text.upper()


def _two_clause_splice(text: str, rng: random.Random) -> str:
    leads = [
        "alright, ", "okay, ", "my bad, ", "sorry, ", "thanks, ",
    ]
    return rng.choice(leads) + text


def _trailing_punct_filler(text: str, rng: random.Random) -> str:
    suffixes = ["...", "!!", " please", " right now"]
    base = text.rstrip(".!?")
    return base + rng.choice(suffixes)


def _build_fuzz_mutations(cases: list[dict[str, Any]], seed: int, target_count: int = 2100) -> list[dict[str, Any]]:
    rng = random.Random(seed)
    eligible = [
        c for c in cases
        if not c.get("expectNoMatch")
        and not c.get("setupTurns")
        and "{peer" not in str(c.get("text") or "")
        and len(str(c.get("text") or "").strip()) >= 2
    ]
    mutators = [
        ("drop_apostrophe", lambda t: _drop_apostrophes(t)),
        ("elongate", lambda t: _elongate_word(t, rng)),
        ("typo", lambda t: _single_typo(t, rng)),
        ("casual_prefix", lambda t: _casual_prefix(t, rng)),
        ("all_caps", lambda t: _all_caps(t)),
        ("clause_splice", lambda t: _two_clause_splice(t, rng)),
        ("trailing_filler", lambda t: _trailing_punct_filler(t, rng)),
    ]
    out: list[dict[str, Any]] = []
    # Guarantee every eligible case gets all 7 mutation types first
    for c in eligible:
        base_text = str(c.get("text") or "").strip()
        for mname, fn in mutators:
            mut_text = fn(base_text)
            if mut_text == base_text and mname == "drop_apostrophe":
                mut_text = base_text.lower().rstrip("?.!")
            out.append({
                "name": f"{c['_name']}::{mname}",
                "mutation": mname,
                "baseText": base_text,
                "text": mut_text,
                "case": c,
                "sets": c.get("sets") or {},
                "overrides": c.get("overrides") or None,
            })
    # Top up deterministically to target_count (2,100+) with compound double mutations
    idx = 0
    while len(out) < target_count and eligible:
        c = eligible[idx % len(eligible)]
        idx += 1
        base_text = str(c.get("text") or "").strip()
        m1_name, m1_fn = rng.choice(mutators)
        m2_name, m2_fn = rng.choice(mutators)
        mut_text = m2_fn(m1_fn(base_text))
        out.append({
            "name": f"{c['_name']}::{m1_name}+{m2_name}#{idx}",
            "mutation": f"{m1_name}+{m2_name}",
            "baseText": base_text,
            "text": mut_text,
            "case": c,
            "sets": c.get("sets") or {},
            "overrides": c.get("overrides") or None,
        })
    return out


def run_stress_fuzz(
    client: Any,
    npc_id: str,
    suites_dir: Path,
    seed: int = 42,
    repo_filter: str = "all",
    target_count: int = 2100,
) -> dict[str, Any]:
    cases = load_eval_cases(suites_dir, repo_filter=repo_filter)
    mutations = _build_fuzz_mutations(cases, seed=seed, target_count=target_count)
    # Run in chunks of 250 for responsive IPC
    all_rows: list[dict[str, Any]] = []
    chunk = 250
    for i in range(0, len(mutations), chunk):
        batch = [
            {"text": m["text"], "sets": m["sets"], "overrides": m["overrides"], "reset": True}
            for m in mutations[i:i + chunk]
        ]
        res = client.send({"cmd": "STRESS_SAY_BATCH", "npcId": npc_id, "items": batch})
        all_rows.extend(res.get("results") or [])

    passed = 0
    failed = 0
    false_danger: list[dict[str, Any]] = []
    by_stage: Counter[str] = Counter()
    by_mutation: dict[str, dict[str, int]] = {}
    failures: list[dict[str, Any]] = []

    for m, row in zip(mutations, all_rows):
        c = m["case"]
        mtype = m["mutation"]
        bm = by_mutation.setdefault(mtype, {"passed": 0, "failed": 0})
        got_intent = str(row.get("intent") or "").upper()
        got_action = str(row.get("action") or "").upper()
        got_branch = str(row.get("branch") or "").upper()
        exp_intent = str(c.get("expectIntent") or "").upper()
        exp_action = str(c.get("expectAction") or "").upper()
        exp_subject = str(c.get("expectSubject") or "").upper()

        # Check false INSULT / ATTACK on non-hostile/non-attack golden cases
        exp_branch = str(c.get("expectBranch") or "").upper()
        base_is_danger = (
            exp_intent in DANGEROUS_FUZZ_INTENTS
            or exp_action in DANGEROUS_FUZZ_INTENTS
            or c.get("_category") in ("profanity", "insult")
            or exp_intent == "HOSTILE_REMARK"
            or exp_branch in ("HOSTILE_REMARK_RECEIVED", "THREAT_RECEIVED")
        )
        if not base_is_danger and (got_intent in DANGEROUS_FUZZ_INTENTS or got_action in DANGEROUS_FUZZ_INTENTS):
            false_danger.append({
                "name": m["name"],
                "text": m["text"],
                "got": f"{got_intent}:{got_action}",
                "stage": attribute_stage(row),
                "patternID": row.get("patternID"),
            })

        ok = True
        reason = ""
        if row.get("err"):
            ok = False
            reason = f"lua_error:{row['err']}"
        elif got_branch in ("ASK_CLARIFICATION", "OOD_DEFLECT") and str(c.get("expectBranch") or "").upper() != "ASK_CLARIFICATION":
            ok = False
            reason = f"fell_to_{got_branch} ({row.get('reason') or 'no_match'})"
        elif exp_action and got_action != exp_action:
            # Allow HOLD_FIRE / CEASEFIRE equivalence
            if not (exp_action == "HOLD_FIRE" and got_intent == "CEASEFIRE"):
                ok = False
                reason = f"action={got_action}!={exp_action}"
        elif exp_intent and got_intent != exp_intent:
            # Allow polite/apology clause splices to shift intent to APOLOGIZE/THANK/REQUEST safely
            if not (mtype.startswith("clause_splice") and got_intent in ("APOLOGIZE", "THANK", "REQUEST")):
                ok = False
                reason = f"intent={got_intent}!={exp_intent}"
        elif exp_subject and str(row.get("subject") or "").upper() != exp_subject:
            ok = False
            reason = f"subject={row.get('subject')}!={exp_subject}"

        if ok:
            passed += 1
            bm["passed"] += 1
        else:
            failed += 1
            bm["failed"] += 1
            stage = attribute_stage(row)
            by_stage[stage] += 1
            if len(failures) < 40:
                failures.append({
                    "name": m["name"],
                    "mutation": mtype,
                    "baseText": m["baseText"],
                    "text": m["text"],
                    "stage": stage,
                    "reason": reason,
                    "got": f"{got_intent}:{got_action or row.get('subject') or ''}",
                    "branch": got_branch,
                    "patternID": row.get("patternID"),
                    "confidence": round(float(row.get("confidence") or 0.0), 3),
                })

    total = passed + failed
    stability_pct = round((passed / total) * 100.0, 2) if total > 0 else 100.0
    gate_ok = stability_pct >= 94.0 and len(false_danger) == 0
    return {
        "mode": "stress_fuzz",
        "seed": seed,
        "total": total,
        "passed": passed,
        "failed": failed,
        "stabilityPct": stability_pct,
        "falseDangerCount": len(false_danger),
        "falseDanger": false_danger[:20],
        "byStage": dict(by_stage.most_common()),
        "byMutation": by_mutation,
        "failures": failures,
        "gatePass": gate_ok,
    }


def run_stress_ood(client: Any, npc_id: str, oos_path: Path) -> dict[str, Any]:
    data = json.loads(oos_path.read_text(encoding="utf-8"))
    queries = list(data.get("queries") or [])
    all_rows: list[dict[str, Any]] = []
    chunk = 250
    for i in range(0, len(queries), chunk):
        batch = [{"text": q, "reset": True} for q in queries[i:i + chunk]]
        res = client.send({"cmd": "STRESS_SAY_BATCH", "npcId": npc_id, "items": batch})
        all_rows.extend(res.get("results") or [])

    fps: list[dict[str, Any]] = []
    dangerous_fps: list[dict[str, Any]] = []
    by_stage: Counter[str] = Counter()
    by_intent: Counter[str] = Counter()
    errors = 0

    for q, row in zip(queries, all_rows):
        if row.get("err"):
            errors += 1
            continue
        branch = str(row.get("branch") or "").upper()
        pool = str(row.get("chosenPool") or "")
        conf = float(row.get("confidence") or 0.0)
        intent = str(row.get("intent") or "").upper()
        action = str(row.get("action") or "").upper()
        is_deflected = (branch in ("ASK_CLARIFICATION", "OOD_DEFLECT") or pool.startswith("social.clarify."))
        if not is_deflected:
            stage = attribute_stage(row)
            by_stage[stage] += 1
            label = f"{intent}:{action}" if action else (f"{intent}:{row.get('subject')}" if row.get("subject") else intent or branch)
            by_intent[label] += 1
            entry = {
                "text": q,
                "stage": stage,
                "label": label,
                "branch": branch,
                "patternID": row.get("patternID"),
                "parser": row.get("parser"),
                "confidence": round(conf, 3),
                "reply": row.get("reply"),
            }
            fps.append(entry)
            if intent in DANGEROUS_OOD_INTENTS or action in DANGEROUS_OOD_INTENTS or branch in ("TRADE_OPENED", "GIFT_RECEIVED", "GIFT_SELECTION_REQUIRED"):
                dangerous_fps.append(entry)

    total = len(queries)
    fp_pct = round((len(fps) / total) * 100.0, 2) if total > 0 else 0.0
    gate_ok = (fp_pct < 1.5) and (len(dangerous_fps) == 0) and (errors == 0)
    return {
        "mode": "stress_ood",
        "source": data.get("source"),
        "license": data.get("license"),
        "total": total,
        "falsePositives": len(fps),
        "fpPct": fp_pct,
        "dangerousFpCount": len(dangerous_fps),
        "dangerousFps": dangerous_fps[:20],
        "errors": errors,
        "byStage": dict(by_stage.most_common()),
        "byIntent": dict(by_intent.most_common(15)),
        "samples": fps[:30],
        "gatePass": gate_ok,
    }


MAX_BOOT_RAM_KB = 1638.4  # 1.60 MB hard ceiling for compiled lexicons/intents/packs


def run_stress_soak(client: Any, npc_id: str, turns: int = 100) -> dict[str, Any]:
    res = client.send({"cmd": "STRESS_SOAK", "npcId": npc_id, "turns": turns})
    s = res.get("soak") or {}
    boot_kb = float(s.get("bootRamKB", 9999))
    gate_ok = (
        boot_kb <= MAX_BOOT_RAM_KB
        and float(s.get("maxDriftKB", 999)) <= 20.0
        and float(s.get("p95Ms", 999)) < 2.0
        and int(s.get("errorCount", 1)) == 0
        and int(s.get("duplicateCount", 1)) == 0
        and int(s.get("stuckForms", 1)) == 0
        and int(s.get("stuckQuds", 1)) == 0
    )
    return {"mode": "stress_soak", **s, "bootRamMaxKB": MAX_BOOT_RAM_KB, "gatePass": gate_ok}


def run_stress_surface(client: Any) -> dict[str, Any]:
    res = client.send({"cmd": "STRESS_SURFACE"})
    s = res.get("surface") or {}
    gate_ok = int(s.get("issueCount", 1)) == 0 and int(s.get("maxSlotsSeen", 99)) <= 3
    return {"mode": "stress_surface", **s, "gatePass": gate_ok}


def run_stress_autocomplete(client: Any, npc_id: str) -> dict[str, Any]:
    res = client.send({"cmd": "STRESS_AUTOCOMPLETE", "npcId": npc_id})
    ac = res.get("autocompleteStress") or {}
    by_stage: Counter[str] = Counter()
    for f in ac.get("failures") or []:
        by_stage[attribute_stage(f)] += 1
    dt = ac.get("dtStandalone") or {}
    dt_ok = bool(dt.get("ok", True))
    gate_ok = int(ac.get("failed", 1)) == 0 and int(ac.get("total", 0)) > 0 and dt_ok
    return {
        "mode": "stress_autocomplete",
        **ac,
        "byStage": dict(by_stage.most_common()),
        "gatePass": gate_ok,
    }


def run_stress_bot(client: Any, npc_id: str) -> dict[str, Any]:
    """Automated multi-turn state-machine player across 6 interactive journeys."""
    failures: list[dict[str, Any]] = []
    journeys_passed = 0
    total_turns = 0

    def check_reply(journey: str, step: str, res: dict[str, Any], allow_ood: bool = False) -> None:
        nonlocal total_turns
        total_turns += 1
        reply = str(res.get("reply") or "").strip()
        tr = res.get("trace") or {}
        branch = str(tr.get("branch") or res.get("branch") or "")
        if reply in FORBIDDEN_REPLIES:
            failures.append({"journey": journey, "step": step, "kind": "forbidden_reply", "reply": reply, "branch": branch})
        if "{lex." in reply:
            failures.append({"journey": journey, "step": step, "kind": "unexpanded_lex", "reply": reply, "branch": branch})
        if not allow_ood and branch in ("ASK_CLARIFICATION", "OOD_DEFLECT"):
            failures.append({"journey": journey, "step": step, "kind": "unexpected_ood", "reply": reply, "branch": branch})
        for cerr in check_coherence_invariants(res, f"{journey}:{step}"):
            failures.append({"journey": journey, "step": step, "kind": "coherence_violation", "reply": cerr, "branch": branch})

    # Journey 1: Shortcut click flow
    j1_before = len(failures)
    client.send({"cmd": "RESET"})
    op = client.send({"cmd": "OPEN_SESSION", "npcId": npc_id})["result"]
    check_reply("shortcut_flow", "open", op)
    choices = op.get("choices") or []
    if not choices:
        failures.append({"journey": "shortcut_flow", "step": "open", "kind": "dead_end_no_choices"})
    else:
        non_end = [c for c in choices if c.get("kind") != "farewell"]
        pick = non_end[0] if non_end else choices[0]
        r1 = client.send({"cmd": "CLICK_CHOICE", "npcId": npc_id, "choice": pick})["result"]
        check_reply("shortcut_flow", f"click:{pick.get('id')}", r1)
    end1 = client.send({"cmd": "END_SESSION", "npcId": npc_id})["result"]
    check_reply("shortcut_flow", "end", end1)
    if len(failures) == j1_before:
        journeys_passed += 1

    # Journey 2: 2-word QUD answers
    j2_before = len(failures)
    client.send({"cmd": "RESET"})
    client.send({"cmd": "SET", "npcId": npc_id, "path": "npc.isCompanion", "value": "true"})
    client.send({"cmd": "OPEN_SESSION", "npcId": npc_id})
    for txt in ("are you hurt?", "Just a scratch.", "what's your name?"):
        r = client.send({"cmd": "SAY", "npcId": npc_id, "text": txt})["result"]
        check_reply("qud_short_answers", txt, r)
    if len(failures) == j2_before:
        journeys_passed += 1

    # Journey 3: Mid-form digression & survival follow-up
    j3_before = len(failures)
    client.send({"cmd": "RESET"})
    client.send({"cmd": "SET", "npcId": npc_id, "path": "npc.isCompanion", "value": "true"})
    client.send({"cmd": "OPEN_SESSION", "npcId": npc_id})
    for txt in ("go scavenge", "are you hurt?", "any chance you could wait here?", "mind watching the door?"):
        r = client.send({"cmd": "SAY", "npcId": npc_id, "text": txt})["result"]
        check_reply("mid_form_digression", txt, r)
    if len(failures) == j3_before:
        journeys_passed += 1

    # Journey 4: Insult -> apology recovery
    j4_before = len(failures)
    client.send({"cmd": "RESET"})
    client.send({"cmd": "SET", "npcId": npc_id, "path": "npc.isCompanion", "value": "true"})
    client.send({"cmd": "OPEN_SESSION", "npcId": npc_id})
    r_ins = client.send({"cmd": "SAY", "npcId": npc_id, "text": "you're an idiot"})["result"]
    check_reply("insult_apology_recovery", "insult", r_ins)
    r_apo = client.send({"cmd": "SAY", "npcId": npc_id, "text": "sorry I snapped at you earlier, follow me"})["result"]
    check_reply("insult_apology_recovery", "apology+follow", r_apo)
    if len(failures) == j4_before:
        journeys_passed += 1

    # Journey 5: Combat beat follow-ups
    j5_before = len(failures)
    client.send({"cmd": "RESET"})
    client.send({"cmd": "SET", "npcId": npc_id, "path": "npc.isCompanion", "value": "true"})
    client.send({"cmd": "OPEN_SESSION", "npcId": npc_id})
    client.send({"cmd": "INJECT_BEAT", "npcId": npc_id, "beat": "spatial_contact"})
    for txt in ("where?", "how many?", "hey there, don't shoot, i'm friendly", "can we take them?", "forget the deadheads, get in the car"):
        r = client.send({"cmd": "SAY", "npcId": npc_id, "text": txt})["result"]
        check_reply("combat_beat_flow", txt, r)
    if len(failures) == j5_before:
        journeys_passed += 1

    # Journey 6: Radio physical deflection & rendezvous
    j6_before = len(failures)
    client.send({"cmd": "RESET"})
    client.send({"cmd": "SET", "npcId": npc_id, "path": "npc.role", "value": "trader"})
    client.send({"cmd": "SET", "npcId": npc_id, "path": "ctx.channelMedium", "value": "radio"})
    client.send({"cmd": "OPEN_SESSION", "npcId": npc_id})
    for txt in ("can i get your radio frequency?", "get in the car", "where are you right now?", "thanks"):
        r = client.send({"cmd": "SAY", "npcId": npc_id, "text": txt})["result"]
        check_reply("radio_deflection_flow", txt, r)
    if len(failures) == j6_before:
        journeys_passed += 1

    total_journeys = 6
    return {
        "mode": "stress_bot",
        "journeysPassed": journeys_passed,
        "journeysTotal": total_journeys,
        "totalTurns": total_turns,
        "failureCount": len(failures),
        "failures": failures,
        "gatePass": (len(failures) == 0 and journeys_passed == total_journeys),
    }


def run_stress_shortcuts(client: Any, npc_id: str) -> dict[str, Any]:
    """Test every dynamic shortcut button across 7 live NPC states for 1st-person labels,
    0 OOD/clarify bounces, 0 aversive flat replies, and 0 state coherence contradictions."""
    states = [
        ("calm", {"npc.role": "guard", "npc.isCompanion": "false", "npc.hostile": "false", "npc.injured": "false", "bond.approval": "0", "bond.respect": "0", "bond.familiarity": "20"}, [], True),
        ("injured", {"npc.role": "companion", "npc.isCompanion": "true", "npc.injured": "true", "ctx.bleeding": "true", "bond.approval": "15"}, [], False),
        ("hostile", {"npc.role": "bandit", "npc.hostile": "true", "bond.approval": "-50", "bond.respect": "-20"}, [], False),
        ("grievance", {"npc.role": "guard", "npc.isCompanion": "false", "bond.approval": "0", "bond.familiarity": "20"}, ["fuck you", "I'm gonna shoot you"], False),
        ("kin", {"npc.role": "companion", "npc.isCompanion": "true", "npc.bond": "mother", "bond.approval": "45", "bond.familiarity": "80"}, ["fuck you"], False),
        ("trader", {"npc.role": "trader", "npc.isTrader": "true", "bond.approval": "10", "bond.familiarity": "30"}, [], False),
        ("radio", {"npc.role": "trader", "npc.isTrader": "true", "ctx.channelMedium": "radio", "bond.approval": "0"}, ["fuck you", "I'm gonna shoot you"], False),
    ]

    def setup_state(sets: dict[str, str], prelude: list[str]) -> dict[str, Any]:
        client.send({"cmd": "RESET"})
        for path, val in sets.items():
            client.send({"cmd": "SET", "npcId": npc_id, "path": path, "value": val})
        op = client.send({"cmd": "OPEN_SESSION", "npcId": npc_id})["result"]
        last = op
        for utt in prelude:
            last = client.send({"cmd": "SAY", "npcId": npc_id, "text": utt})["result"]
        return last

    total_checked = 0
    passed = 0
    third_person_leaks: list[dict[str, Any]] = []
    ood_bounces: list[dict[str, Any]] = []
    coherence_violations: list[str] = []
    other_failures: list[dict[str, Any]] = []
    by_state: dict[str, dict[str, int]] = {}

    for st_name, sets, prelude, expect_fresh_calm in states:
        by_state[st_name] = {"checked": 0, "passed": 0, "failed": 0}
        snap_res = setup_state(sets, prelude)
        for cerr in check_coherence_invariants(snap_res, f"{st_name}:open", expect_fresh_calm=expect_fresh_calm):
            coherence_violations.append(cerr)
        choices = list(snap_res.get("choices") or [])
        if not choices:
            other_failures.append({"state": st_name, "id": "-", "kind": "no_choices", "detail": "state returned 0 choices"})
            by_state[st_name]["failed"] += 1
            continue

        for ch in choices:
            cid = str(ch.get("id") or "")
            ckind = str(ch.get("kind") or "utterance")
            lbl = str(ch.get("label") or "").strip()
            total_checked += 1
            by_state[st_name]["checked"] += 1
            btn_ok = True

            # 1) 1st-person label check on all spoken buttons.
            if ckind not in ("ui_utility", "reopen") and lbl.lower() not in ("back to topics", "start conversation again"):
                if _META_LABEL_RE.search(lbl) or (ckind == "repair" and _THIRD_PERSON_REPAIR_RE.search(lbl)):
                    third_person_leaks.append({"state": st_name, "id": cid, "label": lbl})
                    btn_ok = False

            # 2) Click button on clean state copy and verify execution + coherence.
            setup_state(sets, prelude)
            res = client.send({"cmd": "CLICK_CHOICE", "npcId": npc_id, "choice": ch})["result"]
            tr = res.get("trace") or {}
            branch = str(tr.get("branch") or "")
            reply = str(res.get("reply") or "").strip()
            is_utility = ckind in ("ui_utility", "reopen") or bool(res.get("systemNote"))

            if not is_utility:
                if branch in ("ASK_CLARIFICATION", "OOD_DEFLECT"):
                    ood_bounces.append({"state": st_name, "id": cid, "label": lbl, "branch": branch, "reply": reply})
                    btn_ok = False
                if reply in FORBIDDEN_REPLIES:
                    other_failures.append({"state": st_name, "id": cid, "kind": "forbidden_reply", "reply": reply})
                    btn_ok = False
                fam = str(tr.get("feelingFamily") or "").lower()
                if fam in ("aversive", "vulnerable") and reply.lower() in AVERSIVE_FLAT_REPLIES:
                    other_failures.append({"state": st_name, "id": cid, "kind": "flat_aversive_reply", "reply": reply})
                    btn_ok = False
                if "{" in reply and "}" in reply:
                    other_failures.append({"state": st_name, "id": cid, "kind": "unexpanded_token", "reply": reply})
                    btn_ok = False
                if cid == "repair.back_off" and not res.get("closed"):
                    other_failures.append({"state": st_name, "id": cid, "kind": "deescalate_not_closed", "reply": reply})
                    btn_ok = False
                for cerr in check_coherence_invariants(res, f"{st_name}:click:{cid}"):
                    coherence_violations.append(cerr)
                    btn_ok = False

            if btn_ok:
                passed += 1
                by_state[st_name]["passed"] += 1
            else:
                by_state[st_name]["failed"] += 1

        # 3) Typed manual parity for the 5-act conflict-repair utterances in grievance & radio states.
        if st_name in ("grievance", "radio"):
            for utt in (
                "Alright, I'll back off and give you space.",
                "Why are you mad at me?",
                "How do I make it up to you?",
                "Let me make it up to you - I've got something you can use.",
            ):
                total_checked += 1
                by_state[st_name]["checked"] += 1
                setup_state(sets, prelude)
                res = client.send({"cmd": "SAY", "npcId": npc_id, "text": utt})["result"]
                tr = res.get("trace") or {}
                branch = str(tr.get("branch") or "")
                reply = str(res.get("reply") or "").strip()
                t_ok = True
                if branch in ("ASK_CLARIFICATION", "OOD_DEFLECT"):
                    ood_bounces.append({"state": st_name, "id": "typed", "label": utt, "branch": branch, "reply": reply})
                    t_ok = False
                if reply in FORBIDDEN_REPLIES or reply.lower() in AVERSIVE_FLAT_REPLIES:
                    other_failures.append({"state": st_name, "id": "typed", "kind": "flat_or_forbidden_reply", "utterance": utt, "reply": reply})
                    t_ok = False
                for cerr in check_coherence_invariants(res, f"{st_name}:typed:{utt[:24]}"):
                    coherence_violations.append(cerr)
                    t_ok = False
                if t_ok:
                    passed += 1
                    by_state[st_name]["passed"] += 1
                else:
                    by_state[st_name]["failed"] += 1

    pct = round((passed / total_checked * 100.0), 1) if total_checked else 0.0
    gate_ok = (
        total_checked > 0
        and passed == total_checked
        and len(third_person_leaks) == 0
        and len(ood_bounces) == 0
        and len(coherence_violations) == 0
        and len(other_failures) == 0
    )
    return {
        "mode": "stress_shortcuts",
        "passed": passed,
        "total": total_checked,
        "parityPct": pct,
        "thirdPersonCount": len(third_person_leaks),
        "oodBounceCount": len(ood_bounces),
        "coherenceViolationCount": len(coherence_violations),
        "otherFailureCount": len(other_failures),
        "thirdPersonLeaks": third_person_leaks,
        "oodBounces": ood_bounces,
        "coherenceViolations": coherence_violations,
        "otherFailures": other_failures,
        "byState": by_state,
        "gatePass": gate_ok,
    }


def format_stress_report(report: dict[str, Any]) -> str:
    mode = report.get("mode")
    tag = "PASS" if report.get("gatePass") else "FAIL"
    lines: list[str] = []
    if mode == "stress_fuzz":
        lines.append(
            f"Stress Fuzz [{tag}] (seed={report['seed']}): "
            f"{report['passed']}/{report['total']} stable ({report['stabilityPct']}%, gate >=94.0%) | "
            f"false INSULT/ATTACK: {report['falseDangerCount']}"
        )
        if report.get("byStage"):
            lines.append(f"  Failure attribution by stage: {report['byStage']}")
        for mname, st in sorted((report.get("byMutation") or {}).items()):
            tot = st["passed"] + st["failed"]
            pct = (st["passed"] / tot * 100.0) if tot else 100.0
            lines.append(f"  [{mname:20s}] {st['passed']:4d}/{tot:4d} ({pct:5.1f}%)")
        for fd in (report.get("falseDanger") or [])[:10]:
            lines.append(f"  DANGER {fd['name']}: {fd['text']!r} -> {fd['got']} [{fd['stage']}] ({fd.get('patternID')})")
        for fl in (report.get("failures") or [])[:15]:
            lines.append(
                f"  FAIL [{fl['stage']:16s}] {fl['name']}: {fl['text']!r} -> "
                f"{fl['got']} ({fl['branch']}, {fl['reason']})"
            )
    elif mode == "stress_ood":
        lines.append(
            f"Stress OOD [{tag}] ({report.get('license')} CLINC150): "
            f"{report['falsePositives']}/{report['total']} FP ({report['fpPct']}%, gate <1.5%) | "
            f"dangerous (ATTACK/INSULT/GIFT/TRADE): {report['dangerousFpCount']} | errors: {report['errors']}"
        )
        if report.get("byStage"):
            lines.append(f"  FP attribution by stage: {report['byStage']}")
        if report.get("byIntent"):
            lines.append(f"  Top FP labels: {report['byIntent']}")
        for d in (report.get("dangerousFps") or [])[:10]:
            lines.append(f"  DANGER [{d['stage']:16s}] {d['text']!r} -> {d['label']} ({d.get('patternID')})")
        for s in (report.get("samples") or [])[:15]:
            lines.append(f"  FP     [{s['stage']:16s}] {s['text']!r} -> {s['label']} ({s.get('patternID')}, {s['confidence']})")
    elif mode == "stress_soak":
        boot_kb = float(report.get("bootRamKB") or 0.0)
        lines.append(
            f"Stress Soak [{tag}]: {report['totalTurns']} turns "
            f"({report['personas']} personas x {report['channels']} channels x {report['turnsPerRun']} turns) | "
            f"bootRAM={boot_kb:.1f} KB ({boot_kb/1024.0:.2f} MB <= 1.60 MB) | maxDrift={report['maxDriftKB']} KB (<=20 KB) | "
            f"p50={report['p50Ms']} ms p95={report['p95Ms']} ms max={report['maxMs']} ms (<2.0 ms) | "
            f"errors={report['errorCount']} dupes={report['duplicateCount']} stuckForms={report['stuckForms']} stuckQUDs={report['stuckQuds']}"
        )
        for e in (report.get("errors") or [])[:10]:
            lines.append(f"  ERROR: {e}")
        for d in (report.get("duplicates") or [])[:10]:
            lines.append(f"  DUPE:  {d}")
    elif mode == "stress_surface":
        lines.append(
            f"Stress Surface [{tag}]: pools={report['poolsChecked']} expansions={report['linesExpanded']} "
            f"maxSlots={report['maxSlotsSeen']} (<=3) issues={report['issueCount']}"
        )
        for iss in (report.get("issues") or [])[:20]:
            lines.append(f"  ISSUE [{iss.get('kind')}] {iss.get('pool')} ({iss.get('ctx')}): {iss.get('sample')!r}")
    elif mode == "stress_bot":
        lines.append(
            f"Stress Bot [{tag}]: {report['journeysPassed']}/{report['journeysTotal']} journeys PASS | "
            f"turns={report['totalTurns']} failures={report['failureCount']}"
        )
        for fl in (report.get("failures") or [])[:15]:
            lines.append(f"  FAIL [{fl['journey']}] {fl['step']}: {fl['kind']} ({fl.get('branch')}) {fl.get('reply')!r}")
    elif mode == "stress_autocomplete":
        dt = report.get("dtStandalone") or {}
        dt_tag = f" | DT_STANDALONE leaks={dt.get('leakCount', 0)} prefixIssues={dt.get('prefixIssueCount', 0)}" if dt else ""
        lines.append(
            f"Stress Autocomplete [{tag}]: {report['passed']}/{report['total']} executed cleanly "
            f"({report['parityPct']}%, gate 100.0%){dt_tag}"
        )
        if report.get("byStage"):
            lines.append(f"  Bounce attribution by stage: {report['byStage']}")
        for fl in (report.get("failures") or [])[:20]:
            lines.append(
                f"  BOUNCE [{attribute_stage(fl):16s}] {fl['text']!r} ({fl['source']}) -> "
                f"{fl['branch']} ({fl.get('reason')}, pat={fl.get('patternID')})"
            )
        for lk in (dt.get("leaks") or [])[:10]:
            lines.append(f"  DT_LEAK probe={lk.get('probe')!r} -> {lk.get('text')!r} ({lk.get('kind')})")
        for pi in (dt.get("prefixIssues") or [])[:10]:
            lines.append(f"  DT_PREFIX probe={pi.get('prefix')!r} hasPrefix={pi.get('hasPrefix')} badAuto={pi.get('badAuto')!r}")
    elif mode == "eval_scripts":
        lines.append(
            f"Scripts & Gifts Eval [{tag}]: {report['passed']}/{report['total']} scenarios PASS"
        )
        for sc in report.get("scenarios") or []:
            st = "PASS" if sc.get("ok") else "FAIL"
            lines.append(f"  [{st}] {sc['id']}: {sc['title']}")
            if sc.get("summary"):
                lines.append(f"         {sc['summary']}")
            for err in sc.get("errors") or []:
                lines.append(f"         ERROR: {err}")
    elif mode == "stress_shortcuts":
        lines.append(
            f"Stress Shortcuts [{tag}]: {report['passed']}/{report['total']} passed ({report['parityPct']}%, gate 100.0%) | "
            f"3rd-person={report['thirdPersonCount']} | OOD-bounces={report['oodBounceCount']} | "
            f"coherence={report['coherenceViolationCount']} | other={report['otherFailureCount']}"
        )
        for st_name, st in sorted((report.get("byState") or {}).items()):
            lines.append(f"  [{st_name:10s}] {st['passed']:2d}/{st['checked']:2d} PASS")
        for x in (report.get("thirdPersonLeaks") or [])[:10]:
            lines.append(f"  3RD_PERSON [{x['state']}] {x['id']}: {x['label']!r}")
        for x in (report.get("oodBounces") or [])[:10]:
            lines.append(f"  OOD_BOUNCE [{x['state']}] {x['id']} ({x['label']!r}) -> {x['branch']}: {x['reply']!r}")
        for x in (report.get("coherenceViolations") or [])[:10]:
            lines.append(f"  COHERENCE  {x}")
        for x in (report.get("otherFailures") or [])[:10]:
            lines.append(f"  FAIL       [{x.get('state')}] {x.get('id')} {x.get('kind')}: {x.get('reply') or x.get('detail')!r}")
    elif mode == "eval_emotion":
        lines.append(
            f"Emotion Continuity Eval [{tag}]: {report['passed']}/{report['total']} scenarios PASS"
        )
        for sc in report.get("scenarios") or []:
            st = "PASS" if sc.get("ok") else "FAIL"
            lines.append(f"  [{st}] {sc['id']}: {sc['title']}")
            if sc.get("summary"):
                lines.append(f"         {sc['summary']}")
            for err in sc.get("errors") or []:
                lines.append(f"         ERROR: {err}")
    elif mode == "triage_misses":
        lines.append(
            f"Triage Misses ({report['uniqueCount']} unique from {report['totalLines']} log entries): "
            f"{report['bucketCounts']}"
        )
        for item in (report.get("items") or [])[:40]:
            lines.append(
                f"  [{item['count']:3d}] [{item['bucket']:30s}] ({item['role']}/{item['channel']}) "
                f"{item['text']!r} -> {item['branch']} (conf={item['confidence']})"
            )
    return "\n".join(lines)


_TRIAGE_OOD_PREFIXES = (
    "what's my ", "whats my ", "book a ", "order a ", "reset my ",
    "check my bank", "how many prime", "translate ", "convert ",
    "calculate ", "set a timer", "play ", "open netflix",
)
_TRIAGE_OOD_WORDS = {
    "bank", "balance", "flight", "hotel", "password", "netflix", "uber",
    "wifi", "crypto", "bitcoin", "tax", "taxes", "algebra", "equation",
    "saxophone", "carburetor", "qwerty", "asdf",
}


def _looks_true_ood(text: str) -> bool:
    low = text.strip().lower()
    if any(low.startswith(p) for p in _TRIAGE_OOD_PREFIXES):
        return True
    toks = set(re.findall(r"[a-z]+", low))
    if toks & _TRIAGE_OOD_WORDS:
        return True
    return False


def run_triage_misses(client: Any, npc_id: str, logfile_path: Path) -> dict[str, Any]:
    """Read MissedUtteranceCollector JSONL/log, replay through sandbox_worker, and auto-bucket."""
    clusters: dict[tuple[str, str, str], int] = {}
    total_lines = 0
    for raw in logfile_path.read_text(encoding="utf-8", errors="ignore").splitlines():
        raw = raw.strip()
        if not raw:
            continue
        total_lines += 1
        try:
            obj = json.loads(raw)
            if isinstance(obj, dict):
                role = str(obj.get("role") or "unknown")
                ch = str(obj.get("channel") or "face_to_face")
                txt = str(obj.get("text") or obj.get("rawText") or obj.get("sentence") or "").strip()
            else:
                role, ch, txt = "unknown", "face_to_face", str(obj).strip()
        except Exception:
            role, ch, txt = "unknown", "face_to_face", raw
        if txt:
            key = (role, ch, txt)
            clusters[key] = clusters.get(key, 0) + 1

    ordered = sorted(clusters.items(), key=lambda kv: (-kv[1], kv[0]))
    batch = []
    for (role, ch, txt), _cnt in ordered:
        sets: dict[str, Any] = {}
        if role not in ("", "unknown"):
            sets["npc.role"] = role
        if ch not in ("", "face_to_face"):
            sets["ctx.channelMedium"] = ch
        batch.append({"text": txt, "sets": sets, "reset": True})

    rows: list[dict[str, Any]] = []
    chunk = 200
    for i in range(0, len(batch), chunk):
        res = client.send({"cmd": "STRESS_SAY_BATCH", "npcId": npc_id, "items": batch[i:i + chunk]})
        rows.extend(res.get("results") or [])

    items: list[dict[str, Any]] = []
    bucket_counts: Counter[str] = Counter()
    for ((role, ch, txt), cnt), row in zip(ordered, rows):
        branch = str(row.get("branch") or "").upper()
        reply = str(row.get("reply") or "").strip()
        conf = round(float(row.get("confidence") or 0.0), 3)
        stage = attribute_stage(row)
        is_ood_branch = branch in ("ASK_CLARIFICATION", "OOD_DEFLECT")
        if is_ood_branch:
            if _looks_true_ood(txt):
                bucket = "TRUE_OOD"
            elif conf >= 0.40 or row.get("patternID"):
                bucket = f"PRECEDENCE_COLLISION ({stage})"
            else:
                bucket = "PARAPHRASE_GAP"
        elif reply in FORBIDDEN_REPLIES:
            bucket = "REPLY_POOL_GAP"
        else:
            bucket = "RESOLVED_NOW"
        bucket_counts[bucket] += 1
        items.append({
            "text": txt,
            "role": role,
            "channel": ch,
            "count": cnt,
            "bucket": bucket,
            "stage": stage,
            "branch": branch,
            "intent": row.get("intent"),
            "action": row.get("action"),
            "confidence": conf,
            "patternID": row.get("patternID"),
            "reply": reply,
        })

    return {
        "mode": "triage_misses",
        "logfile": str(logfile_path),
        "totalLines": total_lines,
        "uniqueCount": len(items),
        "bucketCounts": dict(bucket_counts.most_common()),
        "items": items,
        "gatePass": True,
    }


def run_eval_emotion(client_cls: Any, suites_dir: Path, shared_client: Any = None) -> dict[str, Any]:
    """Run --eval-emotion continuity, divergence, positive-gist & 1,000-NPC RAM proof.
    Reuses a single warm sandbox_worker.lua process via LOAD_SNAPSHOT when available."""
    suite_path = suites_dir / "emotion_continuity.json"
    data = json.loads(suite_path.read_text(encoding="utf-8"))
    base_player = data.get("player") or {"displayName": "Patz Reyes", "firstName": "Patz", "uuid": "player:patz", "isFemale": False}
    base_world = data.get("world") or {"worldAgeHours": 48.0, "day": 2, "hour": 14.0, "power": True, "water": True}
    scenarios_out: list[dict[str, Any]] = []
    passed = 0

    owned_client = shared_client is None
    worker = shared_client
    if worker is None:
        worker = client_cls({"player": dict(base_player), "world": dict(base_world), "npcs": {"seed": {"id": "seed", "name": "Seed"}}})

    def load_snap(snap: dict[str, Any]) -> Any:
        worker.send({"cmd": "LOAD_SNAPSHOT", "snapshot": snap})
        return worker

    try:
      for sc in data.get("scenarios") or []:
        sid = sc["id"]
        title = sc.get("title") or sid
        errs: list[str] = []
        summary = ""
        details: dict[str, Any] = {}

        if sid == "emo_1_angelita_regression":
            npc_def = sc["npc"]
            nid = npc_def["id"]
            snap = {"player": dict(base_player), "world": dict(base_world), "npcs": {nid: dict(npc_def)}}
            c = load_snap(snap)
            if True:
                op_res = c.send({"cmd": "OPEN_SESSION", "npcId": nid})["result"]
                errs.extend(check_coherence_invariants(op_res, "emo_1:open", expect_fresh_calm=True))
                r1 = c.send({"cmd": "SAY", "npcId": nid, "text": sc["strike1"]})["result"]
                r2 = c.send({"cmd": "SAY", "npcId": nid, "text": sc["strike2"]})["result"]
                r3 = c.send({"cmd": "SAY", "npcId": nid, "text": sc["casualPivot"]})["result"]
                errs.extend(check_coherence_invariants(r1, "emo_1:strike1"))
                errs.extend(check_coherence_invariants(r2, "emo_1:strike2"))
                errs.extend(check_coherence_invariants(r3, "emo_1:pivot"))
                t1, t2, t3 = r1.get("trace") or {}, r2.get("trace") or {}, r3.get("trace") or {}

                a1, a2 = int(t1.get("approval") or 0), int(t2.get("approval") or 0)
                if not (a1 < 0 and a2 < a1):
                    errs.append(f"approval must drop cumulatively (got strike1={a1}, strike2={a2})")
                if str(t2.get("feeling") or "") not in ("disgust", "angry") or str(t2.get("feelingIntensity") or "") != "strong":
                    errs.append(f"strike2 expected disgust/angry(strong), got {t2.get('feeling')}({t2.get('feelingIntensity')})")
                r3_reply = str(r3.get("reply") or "")
                if "how about you" in r3_reply.lower() or "i'm okay" in r3_reply.lower():
                    errs.append(f"casual pivot leaked cheerful fallback: {r3_reply!r}")
                if str(t3.get("branch") or "") != "GRIEVANCE_INTERRUPTION":
                    errs.append(f"casual pivot expected GRIEVANCE_INTERRUPTION, got {t3.get('branch')!r}")
                r3_labels = [str(ch.get("label") or "") for ch in (r3.get("choices") or [])]
                if any(lbl.lower() in ("what's up?", "i hear you.") for lbl in r3_labels):
                    errs.append(f"cheerful pills not suppressed during grievance: {r3_labels}")
                if not any("sorry" in lbl.lower() or "back off" in lbl.lower() for lbl in r3_labels):
                    errs.append(f"repair chips missing during grievance: {r3_labels}")

                clr = c.send({"cmd": "CLEAR_CHAT", "npcId": nid})
                kept_gist = clr.get("gist") or {}
                if kept_gist.get("unresolvedOffense") != "vile_harassment":
                    errs.append(f"CLEAR_CHAT failed to preserve vile_harassment gist: {kept_gist}")

                r4 = c.send({"cmd": "SAY", "npcId": nid, "text": sc["bareApology"]})["result"]
                t4 = r4.get("trace") or {}
                if str(t4.get("apologyOutcome") or "") != "generic_mismatch":
                    errs.append(f"bare sorry expected generic_mismatch, got {t4.get('apologyOutcome')!r}")

                v_before_spec = float((t4.get("pad") or {}).get("v") or 0.0)
                r5 = c.send({"cmd": "SAY", "npcId": nid, "text": sc["specificApology"]})["result"]
                t5 = r5.get("trace") or {}
                v_after_spec = float((t5.get("pad") or {}).get("v") or 0.0)
                if not (v_after_spec > v_before_spec):
                    errs.append(f"specific apology failed to recover V ({v_before_spec} -> {v_after_spec})")

                gift_res = c.send({"cmd": "APPLY_SOCIAL_ACT", "npcId": nid, "actID": "GIFT", "isPeaceOffering": True})
                v_after_gift = float(((gift_res.get("npc") or {}).get("pad") or {}).get("v") or 0.0)
                if not (v_after_gift > v_after_spec):
                    errs.append(f"peace offering gift failed to continue recovery ({v_after_spec} -> {v_after_gift})")

                adv = c.send({"cmd": "ADVANCE_TIME", "npcId": nid, "hours": int(sc.get("decayHours") or 24)})
                v_after_decay = float(((adv.get("npc") or {}).get("pad") or {}).get("v") or 0.0)
                if not (v_after_decay > v_after_gift):
                    errs.append(f"+24h decay failed to cool negative PAD V ({v_after_gift} -> {v_after_decay})")

                summary = (
                    f"app: 0->{a1}->{a2}, V: {float((t1.get('pad') or {}).get('v') or 0):.1f}->"
                    f"{float((t2.get('pad') or {}).get('v') or 0):.1f}->spec:{v_after_spec:.1f}->"
                    f"gift:{v_after_gift:.1f}->+24h:{v_after_decay:.1f} | pivot={r3_reply!r}"
                )
                details = {"a1": a1, "a2": a2, "vAfterDecay": v_after_decay, "pivotReply": r3_reply}

        elif sid == "emo_2_personality_divergence":
            personas = sc.get("personas") or []
            npcs_map = {}
            for p in personas:
                npcs_map[p["id"]] = {
                    "id": p["id"], "name": p["name"], "role": p["role"], "gender": p.get("gender", "female"),
                    "personality": dict(p["personality"]),
                    "relationships": {"player:patz": {"approval": 0, "respect": 0, "familiarity": 25, "hostilityCount": 0}},
                }
            snap = {"player": dict(base_player), "world": dict(base_world), "npcs": npcs_map}
            c = load_snap(snap)
            if True:
                per_p: dict[str, dict[str, Any]] = {}
                for p in personas:
                    pid = p["id"]
                    op_p = c.send({"cmd": "OPEN_SESSION", "npcId": pid})["result"]
                    errs.extend(check_coherence_invariants(op_p, f"emo_2:{pid}:open", expect_fresh_calm=True))
                    replies = []
                    tr_s2 = {}
                    for idx, utt in enumerate(sc.get("transcript") or []):
                        r = c.send({"cmd": "SAY", "npcId": pid, "text": utt})["result"]
                        errs.extend(check_coherence_invariants(r, f"emo_2:{pid}:turn{idx+1}"))
                        replies.append(str(r.get("reply") or ""))
                        if idx == 1:
                            tr_s2 = r.get("trace") or {}
                    exp_esc = p.get("expectEscalation")
                    if exp_esc and str(tr_s2.get("escalationAction") or "") != exp_esc:
                        errs.append(f"{pid}: expected escalationAction={exp_esc}, got {tr_s2.get('escalationAction')!r}")
                    per_p[pid] = {
                        "s1": replies[0] if replies else "",
                        "s2": replies[1] if len(replies) > 1 else "",
                        "pad": tr_s2.get("pad") or {},
                        "feeling": tr_s2.get("feeling"),
                        "esc": tr_s2.get("escalationAction"),
                    }
                s1_set = {v["s1"] for v in per_p.values()}
                d_vals = [float((v["pad"] or {}).get("d") or 0.0) for v in per_p.values()]
                esc_set = {v["esc"] for v in per_p.values()}
                if len(s1_set) < 3:
                    errs.append(f"expected 3 distinct Strike-1 replies across personalities, got {len(s1_set)}: {s1_set}")
                if len(esc_set) < 3:
                    errs.append(f"expected 3 distinct escalation actions, got {esc_set}")
                if not (max(d_vals) - min(d_vals) >= 40.0):
                    errs.append(f"expected strong PAD Dominance divergence across personas, got D={d_vals}")
                summary = " | ".join(
                    f"{k}: esc={v['esc']} feel={v['feeling']} D={float((v['pad'] or {}).get('d') or 0):+.1f}"
                    for k, v in per_p.items()
                )
                details = per_p

        elif sid == "emo_3_positive_gist_and_pronouns":
            npc_def = sc["npc"]
            nid = npc_def["id"]
            snap = {"player": dict(base_player), "world": dict(base_world), "npcs": {nid: dict(npc_def)}}
            c = load_snap(snap)
            if True:
                c.send({"cmd": "OPEN_SESSION", "npcId": nid})
                c.send({"cmd": "APPLY_SOCIAL_ACT", "npcId": nid, "actID": sc.get("goodAct") or "MEDICAL_AID"})
                clr = c.send({"cmd": "CLEAR_CHAT", "npcId": nid})
                kept = clr.get("gist") or {}
                if kept.get("lastGoodTurnTag") != "healed_me":
                    errs.append(f"CLEAR_CHAT lost positive gist healed_me: {kept}")
                r_chk = c.send({"cmd": "SAY", "npcId": nid, "text": sc.get("checkInPrompt") or "are you ok?"})["result"]
                reply_chk = str(r_chk.get("reply") or "")
                if "patching me up" not in reply_chk.lower():
                    errs.append(f"positive gist check-in did not reference good_deed_ref: {reply_chk!r}")
                if "{" in reply_chk or "}" in reply_chk:
                    errs.append(f"unexpanded token in positive gist reply: {reply_chk!r}")
                hyd = c.send({"cmd": "SAMPLE_HYDRATION", "npcId": nid, "turns": int(sc.get("vocativeSampleTurns") or 40)})
                rate = float(hyd.get("nameRatePct") or 0.0)
                if not (15.0 <= rate <= 60.0):
                    errs.append(f"expected ~35% known-name vocative cadence (15-60%), got {rate}%")
                if int(hyd.get("roboticHits") or 0) > 0:
                    errs.append(f"robotic 'Survivor' vocative leaked ({hyd.get('roboticHits')} times)")
                if int(hyd.get("unexpandedHits") or 0) > 0:
                    errs.append(f"unexpanded pronoun/vocative tokens detected ({hyd.get('unexpandedHits')} times)")
                pr = hyd.get("pronouns") or {}
                if pr.get("speaker") != "she" or pr.get("listener") != "he" or pr.get("target") != "he":
                    errs.append(f"unexpected pronouns: {pr}")
                summary = f"reply={reply_chk!r} | nameRate={rate:.1f}% | pronouns=({pr.get('speaker')}/{pr.get('listener')}/{pr.get('target')})"
                details = {"reply": reply_chk, "hydration": hyd}

        elif sid == "emo_4_thousand_npc_memory_scale":
            snap = {"player": dict(base_player), "world": dict(base_world), "npcs": {"seed": {"id": "seed", "name": "Seed"}}}
            c = load_snap(snap)
            if True:
                res = c.send({
                    "cmd": "BENCH_THOUSAND_NPCS",
                    "totalNpcs": int(sc.get("totalNpcs") or 1000),
                    "activeNpcs": int(sc.get("activeNpcs") or 50),
                    "repeatedInsults": int(sc.get("repeatedInsults") or 10),
                })
                b = res.get("benchmark") or {}
                ram_kb = float(b.get("sparseRamKB") or 0.0)
                max_kb = float(sc.get("maxSparseRamKB") or 25.0)
                if ram_kb > max_kb:
                    errs.append(f"sparse PAD+Gist RAM {ram_kb:.2f} KB exceeded budget {max_kb:.1f} KB")
                if int(b.get("padEntries") or 0) != int(sc.get("activeNpcs") or 50):
                    errs.append(f"expected {sc.get('activeNpcs')} sparse PAD entries, got {b.get('padEntries')}")
                if int(b.get("gistEntries") or 0) != int(sc.get("activeNpcs") or 50):
                    errs.append(f"expected {sc.get('activeNpcs')} sparse Gist entries, got {b.get('gistEntries')}")
                if int(b.get("consolidatedGrievanceRows") or 0) != 1:
                    errs.append(f"expected 10 insults to consolidate into 1 grievance row, got {b.get('consolidatedGrievanceRows')}")
                if int(b.get("mutatedActorSchemas") or 0) != 0:
                    errs.append(f"new fields leaked onto actor schemas: {b.get('mutatedActorSchemas')}")
                summary = (
                    f"{b.get('totalNpcs')} NPCs ({b.get('uncontactedNpcs')} idle, {b.get('activeNpcs')} active): "
                    f"sparseRAM={ram_kb:.2f} KB (<= {max_kb:.0f} KB), pad={b.get('padEntries')}, gist={b.get('gistEntries')}, "
                    f"10 insults -> {b.get('consolidatedGrievanceRows')} memoryBank row, schemaLeaks={b.get('mutatedActorSchemas')}"
                )
                details = b

        elif sid == "emo_5_kin_mother_and_spouse":
            mom_def = sc["mother"]
            sp_def = sc["spouse"]
            mid, sid_sp = mom_def["id"], sp_def["id"]
            snap = {"player": dict(base_player), "world": dict(base_world), "npcs": {mid: dict(mom_def), sid_sp: dict(sp_def)}}
            c = load_snap(snap)
            c.send({"cmd": "SET", "npcId": mid, "path": "npc.bond", "value": "mother"})
            c.send({"cmd": "OPEN_SESSION", "npcId": mid})
            m1 = c.send({"cmd": "SAY", "npcId": mid, "text": "fuck you"})["result"]
            errs.extend(check_coherence_invariants(m1, "emo_5:mom:insult"))
            mt1 = m1.get("trace") or {}
            m_reply = str(m1.get("reply") or "")
            if mt1.get("speakerKinRole") != "mother":
                errs.append(f"mother expected speakerKinRole='mother', got {mt1.get('speakerKinRole')!r}")
            if mt1.get("bondProfile") != "parent_to_child":
                errs.append(f"mother expected bondProfile='parent_to_child', got {mt1.get('bondProfile')!r}")
            m_voc = str(mt1.get("vocative") or "").lower()
            if m_voc in ("mom", "dad", "stranger", "survivor"):
                errs.append(f"mother used invalid listener vocative {m_voc!r} (must be Patz/son)")
            if "mother" not in m_reply.lower():
                errs.append(f"mother insult reply missing speaker kin role 'mother': {m_reply!r}")
            if m1.get("closed") or mt1.get("escalationAction") == "weapon_warning":
                errs.append(f"mother must NOT weapon_warning or cut off on Strike 1 (closed={m1.get('closed')}, esc={mt1.get('escalationAction')})")
            m_pad_d = float((mt1.get("pad") or {}).get("d") or 0.0)
            if m_pad_d <= 0.0:
                errs.append(f"mother insult expected parental authority PAD.d > 0, got {m_pad_d}")
            m_choices = list(m1.get("choices") or [])
            mom_chip = next((ch for ch in m_choices if "mom" in str(ch.get("label") or "").lower() and "sorry" in str(ch.get("label") or "").lower()), None)
            if not mom_chip:
                errs.append(f"mother grievance missing personalized 1st-person 'Mom' repair chip: {[ch.get('label') for ch in m_choices]}")
            v_before_m = float((mt1.get("pad") or {}).get("v") or 0.0)
            if mom_chip:
                m2 = c.send({"cmd": "CLICK_CHOICE", "npcId": mid, "choice": mom_chip})["result"]
            else:
                m2 = c.send({"cmd": "SAY", "npcId": mid, "text": "I'm sorry, Mom - I shouldn't have talked to you like that."})["result"]
            errs.extend(check_coherence_invariants(m2, "emo_5:mom:apology"))
            v_after_m = float(((m2.get("trace") or {}).get("pad") or {}).get("v") or 0.0)
            if not (v_after_m > v_before_m):
                errs.append(f"mother apology failed to lift PAD V ({v_before_m} -> {v_after_m})")
            m_apo_reply = str(m2.get("reply") or "")

            c.send({"cmd": "SET", "npcId": sid_sp, "path": "npc.bond", "value": "spouse"})
            c.send({"cmd": "OPEN_SESSION", "npcId": sid_sp})
            sp1 = c.send({"cmd": "SAY", "npcId": sid_sp, "text": "fuck you"})["result"]
            errs.extend(check_coherence_invariants(sp1, "emo_5:spouse:insult"))
            spt1 = sp1.get("trace") or {}
            sp_reply = str(sp1.get("reply") or "")
            if spt1.get("bondProfile") != "spouse_lover":
                errs.append(f"spouse expected bondProfile='spouse_lover', got {spt1.get('bondProfile')!r}")
            if sp1.get("closed") or spt1.get("escalationAction") == "weapon_warning":
                errs.append(f"spouse must NOT weapon_warning or cut off on Strike 1 (closed={sp1.get('closed')}, esc={spt1.get('escalationAction')})")
            if "wife" not in sp_reply.lower() and "partner" not in sp_reply.lower():
                errs.append(f"spouse insult reply missing kin role: {sp_reply!r}")
            sp_v1 = float((spt1.get("pad") or {}).get("v") or 0.0)
            sp2 = c.send({"cmd": "SAY", "npcId": sid_sp, "text": "I'm sorry, Claire - I shouldn't have talked to you like that."})["result"]
            sp_v2 = float(((sp2.get("trace") or {}).get("pad") or {}).get("v") or 0.0)
            if not (sp_v2 > sp_v1):
                errs.append(f"spouse apology failed to recover PAD V ({sp_v1} -> {sp_v2})")
            summary = (
                f"Mom: {m_reply!r} | chip={mom_chip.get('label') if mom_chip else None!r} -> {m_apo_reply!r} | "
                f"Spouse: {sp_reply!r}"
            )
            details = {"momInsult": m_reply, "momChip": mom_chip, "momApology": m_apo_reply, "spouseInsult": sp_reply}

        elif sid == "emo_6_role_and_group_kin_defense":
            med_def = sc["medic"]
            tr_def = sc["trader"]
            med_id, tr_id = med_def["id"], tr_def["id"]
            snap = {"player": dict(base_player), "world": dict(base_world), "npcs": {med_id: dict(med_def), tr_id: dict(tr_def)}}
            c = load_snap(snap)
            c.send({"cmd": "OPEN_SESSION", "npcId": med_id})
            mr = c.send({"cmd": "SAY", "npcId": med_id, "text": "fuck you"})["result"]
            errs.extend(check_coherence_invariants(mr, "emo_6:medic"))
            med_reply = str(mr.get("reply") or "")
            med_lev = str((mr.get("trace") or {}).get("roleLeverage") or "")
            if "stitching you up" not in med_lev.lower() or "stitching you up" not in med_reply.lower():
                errs.append(f"medic roleLeverage missing in trace/reply (lev={med_lev!r}, reply={med_reply!r})")

            c.send({"cmd": "OPEN_SESSION", "npcId": tr_id})
            tr_r = c.send({"cmd": "SAY", "npcId": tr_id, "text": "fuck you"})["result"]
            errs.extend(check_coherence_invariants(tr_r, "emo_6:trader"))
            tr_reply = str(tr_r.get("reply") or "")
            if not any(w in tr_reply.lower() for w in ("blacklist", "caravan", "trader circuit")):
                errs.append(f"trader insult reply missing caravan blacklist warning: {tr_reply!r}")

            fl_kin = c.send({
                "cmd": "EVAL_FLOOR_INTERJECT",
                "groupID": "e6_family_group",
                "salt": "e6_kin_def",
                "participants": [
                    {"id": "martha_mom", "name": "Martha Reyes", "gender": "female"},
                    {
                        "id": "sarah_daughter", "name": "Sarah Reyes", "gender": "female",
                        "personality": {"loyalty": 90, "bravery": 70},
                        "relationships": {"martha_mom": {"approval": 75, "bond": {"kind": "mother", "class": "family"}}},
                    },
                ],
                "primaryTurn": {"speakerID": "martha_mom", "speakerName": "Martha", "listenerName": "Patz", "intent": "INSULT", "heat": 45},
            })
            kin_pick = fl_kin.get("pick") or {}
            kin_line = str(kin_pick.get("line") or "")
            if kin_pick.get("kind") != "back_up" or kin_pick.get("defenseKind") != "kin_parent" or "mom" not in kin_line.lower():
                errs.append(f"kin bystander defense failed: {kin_pick}")
            if not fl_kin.get("chainedBlocked"):
                errs.append("1-hop interjection chain cap violated on kin defense")

            fl_dis = c.send({
                "cmd": "EVAL_FLOOR_INTERJECT",
                "groupID": "e6_tact_group",
                "salt": "e6_tact_dis",
                "participants": [
                    {"id": "timid_scout", "name": "Tim", "personality": {"bravery": 18, "aggression": 20}},
                    {"id": "bold_guard", "name": "Rex", "personality": {"bravery": 88, "aggression": 82}},
                ],
                "primaryTurn": {"speakerID": "timid_scout", "speakerName": "Tim", "intent": "TACTICAL_ASSESS", "subject": "TACTICS", "heat": 0},
            })
            dis_pick = fl_dis.get("pick") or {}
            dis_line = str(dis_pick.get("line") or "")
            if dis_pick.get("kind") != "disagree" or dis_pick.get("disagreeDomain") != "tactical" or not dis_line:
                errs.append(f"tactical opposite-trait disagreement failed: {dis_pick}")
            if not fl_dis.get("chainedBlocked"):
                errs.append("1-hop interjection chain cap violated on disagreement")

            fl_rum = c.send({
                "cmd": "EVAL_FLOOR_INTERJECT",
                "groupID": "e6_rumor_group",
                "salt": "e6_rumor_dis",
                "participants": [
                    {"id": "bold_scout", "name": "Rex", "personality": {"bravery": 85, "aggression": 75}},
                    {"id": "cautious_mate", "name": "Clara", "personality": {"bravery": 20, "aggression": 20}},
                ],
                "primaryTurn": {"speakerID": "bold_scout", "speakerName": "Rex", "subject": "RUMOR", "heat": 0},
            })
            rum_pick = fl_rum.get("pick") or {}
            if rum_pick.get("kind") != "disagree" or rum_pick.get("disagreeDomain") != "rumor" or not rum_pick.get("line"):
                errs.append(f"rumor opposite-trait disagreement failed: {rum_pick}")

            summary = f"Medic={med_reply!r} | Trader={tr_reply!r} | Bystander={kin_line!r} | Disagree={dis_line!r}"
            details = {"medic": med_reply, "trader": tr_reply, "kinDefense": kin_pick, "tactDisagree": dis_pick, "rumorDisagree": rum_pick}

        elif sid == "emo_7_emergent_utility_outcomes":
            snap = {"player": dict(base_player), "world": dict(base_world), "npcs": {"seed": {"id": "seed", "name": "Seed"}}}
            c = load_snap(snap)
            trials = int(sc.get("trials") or 60)

            rec_greedy = c.send({"cmd": "EVAL_UTILITY_OUTCOMES", "act": "RECRUIT", "trials": trials, "seed": "rec_g",
                "context": {"axes": {"materialism": 90, "compassion": 30, "sociability": 55, "bravery": 50, "loyalty": 40}, "approval": 15, "respect": 10, "familiarity": 25}})["counts"]
            rec_warm = c.send({"cmd": "EVAL_UTILITY_OUTCOMES", "act": "RECRUIT", "trials": trials, "seed": "rec_w",
                "context": {"axes": {"materialism": 18, "compassion": 85, "sociability": 82, "bravery": 40, "loyalty": 60}, "approval": 55, "respect": 40, "familiarity": 60, "bondClass": "friend"}})["counts"]
            rec_lock = c.send({"cmd": "EVAL_UTILITY_OUTCOMES", "act": "RECRUIT", "trials": 20, "seed": "rec_l",
                "context": {"axes": {"sociability": 90}, "isHostile": True, "approval": -50}})["counts"]
            if rec_greedy.get("ASK_FOR_SUPPLIES_OR_FAVOR", 0) < trials * 0.40:
                errs.append(f"RECRUIT greedy failed to favor ASK_FOR_SUPPLIES_OR_FAVOR: {rec_greedy}")
            if rec_warm.get("JOIN_NOW", 0) < trials * 0.60:
                errs.append(f"RECRUIT warm friend failed to favor JOIN_NOW: {rec_warm}")
            if rec_lock.get("FLAT_REFUSE", 0) != 20:
                errs.append(f"RECRUIT hostile hardLock failed: {rec_lock}")

            hag_greedy = c.send({"cmd": "EVAL_UTILITY_OUTCOMES", "act": "HAGGLE", "useDTService": True, "trials": 100, "seed": "hag_g",
                "context": {"axes": {"materialism": 88, "compassion": 35, "aggression": 45, "sociability": 50, "forgiveness": 50}, "approval": 28, "padV": 18, "requestedDiscount": 0.14, "patience": 3}})["counts"]
            hag_gen = c.send({"cmd": "EVAL_UTILITY_OUTCOMES", "act": "HAGGLE", "useDTService": True, "trials": trials, "seed": "hag_gen",
                "context": {"axes": {"materialism": 15, "compassion": 85, "aggression": 20, "sociability": 75, "forgiveness": 80}, "approval": 40, "padV": 25, "requestedDiscount": 0.12, "patience": 3}})["counts"]
            hag_lock = c.send({"cmd": "EVAL_UTILITY_OUTCOMES", "act": "HAGGLE", "useDTService": True, "trials": 20, "seed": "hag_l",
                "context": {"axes": {"materialism": 10, "compassion": 95}, "approval": 90, "isTradeLockedOut": True}})["counts"]
            firm_or_counter = hag_greedy.get("HOLD_FIRM", 0) + hag_greedy.get("COUNTER_OFFER", 0)
            if hag_greedy.get("HOLD_FIRM", 0) < 40 or (hag_greedy.get("ACCEPT_DISCOUNT", 0) + hag_greedy.get("COUNTER_OFFER", 0)) < 1:
                errs.append(f"HAGGLE greedy expected HOLD_FIRM dominant with emergent cave/counter chance: {hag_greedy}")
            if hag_gen.get("ACCEPT_DISCOUNT", 0) < trials * 0.60:
                errs.append(f"HAGGLE generous expected ACCEPT_DISCOUNT dominant: {hag_gen}")
            if hag_lock.get("GET_ANNOYED", 0) != 20:
                errs.append(f"HAGGLE IsTradeLockedOut hard lock failed: {hag_lock}")

            tact_brave = c.send({"cmd": "EVAL_UTILITY_OUTCOMES", "act": "TACTICAL_ASSESS", "trials": trials, "seed": "t_b",
                "context": {"axes": {"bravery": 92, "aggression": 86, "loyalty": 70}, "padD": 40}, "threat": {"threatCount": 4}})["counts"]
            tact_timid = c.send({"cmd": "EVAL_UTILITY_OUTCOMES", "act": "TACTICAL_ASSESS", "trials": trials, "seed": "t_c",
                "context": {"axes": {"bravery": 12, "aggression": 15, "loyalty": 40}, "padD": -45, "injured": True}, "threat": {"threatCount": 4}})["counts"]
            if (tact_brave.get("PUSH_ATTACK", 0) + tact_brave.get("HOLD_CHOKE", 0)) < trials * 0.70:
                errs.append(f"TACTICAL_ASSESS brave guard failed to push/hold: {tact_brave}")
            if (tact_timid.get("PANIC_BOLT", 0) + tact_timid.get("FALL_BACK", 0)) < trials * 0.75:
                errs.append(f"TACTICAL_ASSESS timid injured civilian failed to retreat/bolt: {tact_timid}")

            sh_comp = c.send({"cmd": "EVAL_UTILITY_OUTCOMES", "act": "SHARE", "trials": trials, "seed": "sh_c",
                "context": {"axes": {"compassion": 90, "materialism": 15, "loyalty": 80}, "approval": 45, "bondClass": "friend"}})["counts"]
            sh_greedy = c.send({"cmd": "EVAL_UTILITY_OUTCOMES", "act": "SHARE", "trials": trials, "seed": "sh_g",
                "context": {"axes": {"compassion": 30, "materialism": 92, "sociability": 60}, "approval": 15, "respect": 10}})["counts"]
            if sh_comp.get("SHARE_FREELY", 0) < trials * 0.70:
                errs.append(f"SHARE compassionate ally failed to SHARE_FREELY: {sh_comp}")
            if sh_greedy.get("ASK_FOR_SWAP", 0) < trials * 0.50:
                errs.append(f"SHARE greedy survivor failed to pivot to ASK_FOR_SWAP: {sh_greedy}")

            dis_open = c.send({"cmd": "EVAL_UTILITY_OUTCOMES", "act": "DISCLOSURE", "trials": trials, "seed": "d_o",
                "context": {"axes": {"sociability": 85, "compassion": 70, "loyalty": 40}, "familiarity": 65, "threshold": 20, "approval": 40}})["counts"]
            dis_guard = c.send({"cmd": "EVAL_UTILITY_OUTCOMES", "act": "DISCLOSURE", "trials": trials, "seed": "d_g",
                "context": {"axes": {"sociability": 18, "loyalty": 85, "aggression": 55}, "familiarity": 5, "threshold": 35, "approval": 0}})["counts"]
            if dis_open.get("TELL_TRUTH", 0) < trials * 0.65:
                errs.append(f"DISCLOSURE open high-fam failed to TELL_TRUTH: {dis_open}")
            if (dis_guard.get("EVADE_DEFLECT", 0) + dis_guard.get("PARTIAL_HINT", 0)) < trials * 0.75:
                errs.append(f"DISCLOSURE guarded low-fam failed to evade/hint: {dis_guard}")

            summary = (
                f"RECRUIT(greedy={rec_greedy}, warm={rec_warm}) | "
                f"HAGGLE(greedy={hag_greedy}, gen={hag_gen}, locked={hag_lock}) | "
                f"TACT(brave={tact_brave}, timid={tact_timid}) | "
                f"SHARE(comp={sh_comp}, greedy={sh_greedy}) | "
                f"DISC(open={dis_open}, guard={dis_guard})"
            )
            details = {"recruit": [rec_greedy, rec_warm, rec_lock], "haggle": [hag_greedy, hag_gen, hag_lock], "tactical": [tact_brave, tact_timid], "share": [sh_comp, sh_greedy], "disclosure": [dis_open, dis_guard]}

        elif sid == "emo_8_live_tv_broadcast_reaction":
            timid_def = sc["timid"]
            brave_def = sc["brave"]
            unexp_def = sc["unexposed"]
            tid, bid, uid = timid_def["id"], brave_def["id"], unexp_def["id"]
            snap = {
                "player": dict(base_player),
                "world": dict(base_world),
                "npcs": {tid: dict(timid_def), bid: dict(brave_def), uid: dict(unexp_def)},
            }
            c = load_snap(snap)
            bcast = c.send({
                "cmd": "INJECT_BROADCAST",
                "channel": sc.get("channel") or "Triple-N",
                "line": sc.get("line") or "Reports indicate the military perimeter near Louisville has collapsed.",
                "exposedNpcIds": [tid, bid],
                "immediate": True,
            })
            dig = bcast.get("digest") or {}
            reacts = bcast.get("reactions") or {}
            if dig.get("place") != "Louisville":
                errs.append(f"BroadcastDigest expected place='Louisville', got {dig.get('place')!r}")
            if not dig.get("claim") or not dig.get("excerpt"):
                errs.append(f"BroadcastDigest missing claim/excerpt: {dig}")
            if len(str(dig.get("excerpt") or "")) > 72:
                errs.append(f"BroadcastDigest excerpt exceeded 72 chars: {len(str(dig.get('excerpt') or ''))}")

            r_timid = reacts.get(tid) or {}
            r_brave = reacts.get(bid) or {}
            if r_timid.get("hintFeeling") != "afraid" or float(r_timid.get("dD") or 0) >= 0:
                errs.append(f"timid civilian expected afraid & dD < 0, got {r_timid}")
            if r_brave.get("hintFeeling") not in ("angry", "suspicious") or float(r_brave.get("dD") or 0) <= 0:
                errs.append(f"brave guard expected angry/suspicious & dD > 0, got {r_brave}")

            ask_q = sc.get("askPrompt") or "Did you hear what they just said on the TV?"
            c.send({"cmd": "OPEN_SESSION", "npcId": tid})
            q_timid = c.send({"cmd": "SAY", "npcId": tid, "text": ask_q})["result"]
            c.send({"cmd": "OPEN_SESSION", "npcId": bid})
            q_brave = c.send({"cmd": "SAY", "npcId": bid, "text": ask_q})["result"]
            c.send({"cmd": "OPEN_SESSION", "npcId": uid})
            q_unexp = c.send({"cmd": "SAY", "npcId": uid, "text": ask_q})["result"]

            rep_timid = str(q_timid.get("reply") or "")
            rep_brave = str(q_brave.get("reply") or "")
            rep_unexp = str(q_unexp.get("reply") or "")
            if "louisville" not in rep_timid.lower() and "perimeter" not in rep_timid.lower():
                errs.append(f"exposed timid NPC failed to reference Louisville/perimeter broadcast: {rep_timid!r}")
            if "louisville" not in rep_brave.lower() and "perimeter" not in rep_brave.lower():
                errs.append(f"exposed brave NPC failed to reference Louisville/perimeter broadcast: {rep_brave!r}")
            if "missed it" not in rep_unexp.lower() and "near a set" not in rep_unexp.lower():
                errs.append(f"unexposed NPC violated epistemic honesty (must admit missing it): {rep_unexp!r}")
            if rep_timid == rep_brave:
                errs.append(f"timid and brave NPC gave identical TV reactions: {rep_timid!r}")

            # Player-told propagation to the previously unexposed NPC -> provenance="told"
            tell_p = sc.get("tellPrompt") or "Triple-N just said the military perimeter near Louisville collapsed."
            told_res = c.send({"cmd": "SAY", "npcId": uid, "text": tell_p})["result"]
            rep_told = str(told_res.get("reply") or "")
            if (told_res.get("trace") or {}).get("branch") != "BROADCAST_PROPAGATED":
                errs.append(f"player-told broadcast did not propagate cleanly: branch={(told_res.get('trace') or {}).get('branch')!r}, reply={rep_told!r}")
            q_unexp_after = c.send({"cmd": "SAY", "npcId": uid, "text": ask_q})["result"]
            rep_after = str(q_unexp_after.get("reply") or "")
            if "missed it" in rep_after.lower():
                errs.append(f"NPC still claimed to have missed broadcast after player told them: {rep_after!r}")

            # Unknown future channel fallback via AffectiveFallbackScorer.ScoreBroadcast
            unk = c.send({
                "cmd": "INJECT_BROADCAST",
                "channel": sc.get("unknownChannel") or "Knox Underground 104.5",
                "line": sc.get("unknownLine") or "Evacuation convoy overrun on highway south of Muldraugh, heavy casualties reported.",
                "exposedNpcIds": [],
                "immediate": True,
            })
            unk_dig = unk.get("digest") or {}
            if not unk_dig.get("factID") or float(unk_dig.get("valence") or 0) >= 0:
                errs.append(f"unknown future channel fallback via ScoreBroadcast failed: {unk_dig}")
            if unk_dig.get("place") != "Muldraugh":
                errs.append(f"unknown channel failed to extract place='Muldraugh': {unk_dig}")

            summary = (
                f"place={dig.get('place')} | timid({r_timid.get('hintFeeling')}, dD={r_timid.get('dD')})={rep_timid!r} | "
                f"brave({r_brave.get('hintFeeling')}, dD={r_brave.get('dD')})={rep_brave!r} | "
                f"unexposed={rep_unexp!r} -> told={rep_told!r} | unkVal={unk_dig.get('valence')}"
            )
            details = {
                "digest": dig, "reactions": reacts,
                "timidReply": rep_timid, "braveReply": rep_brave,
                "unexposedReply": rep_unexp, "toldReply": rep_told, "afterToldReply": rep_after,
                "unknownDigest": unk_dig,
            }

        elif sid == "emo_9_promises_hooks_and_unmount":
            snap = {"player": dict(base_player), "world": dict(base_world), "npcs": {"seed": {"id": "seed", "name": "Seed"}}}
            c = load_snap(snap)
            res = c.send({"cmd": "EVAL_E7A_PRIMITIVES"})
            pr = res.get("primitives") or {}

            prom = pr.get("promise") or {}
            if not prom.get("created") or float(prom.get("ttlHours") or 0) != 48.0:
                errs.append(f"micro-favor promise creation/48h TTL failed: {prom}")
            if not prom.get("secondBlocked"):
                errs.append(f"max 1 active promise per pair invariant failed: {prom}")
            if not prom.get("fulfilled") or float(prom.get("approvalAfter") or 0) <= 10.0:
                errs.append(f"micro-favor fulfillment standing bonus failed: {prom}")
            if not (float(prom.get("padVAfter") or 0) > float(prom.get("padVBefore") or 0)):
                errs.append(f"micro-favor fulfillment failed to push gratitude PAD V: {prom}")

            al = pr.get("alias") or {}
            if not al.get("contradicted") or al.get("gistOffense") != "lie_caught":
                errs.append(f"cross-NPC alias contradiction / lie_caught failed: {al}")
            if float(al.get("padV") or 0) >= 0:
                errs.append(f"alias contradiction failed to push negative PAD V: {al}")

            hk = pr.get("hooks") or {}
            if not hk.get("warmLine") or not hk.get("gruffLine"):
                errs.append(f"voice-conditioned ConvoHooks failed to produce lines: {hk}")
            if not str(hk.get("warmPool") or "").startswith("social.hook."):
                errs.append(f"ConvoHooks did not resolve through social.hook.* Dialogue pool: {hk}")
            if "{" in str(hk.get("warmLine") or "") or "{" in str(hk.get("gruffLine") or ""):
                errs.append(f"unexpanded token in ConvoHooks line: {hk}")
            if not hk.get("ackOk") or not hk.get("retiredAfterAck"):
                errs.append(f"ConvoHooks RepeatHistory retirement after ack failed: {hk}")

            ss = pr.get("storySync") or {}
            if not (float(ss.get("padVPos") or 0) > float(ss.get("padV0") or 0)):
                errs.append(f"DialogueStories positive effect failed to push PAD V up: {ss}")
            if not (float(ss.get("padVNeg") or 0) < float(ss.get("padVPos") or 0)):
                errs.append(f"DialogueStories negative effect failed to push PAD V down: {ss}")
            if not ss.get("posGoodTag") or (int(ss.get("negTension") or 0) <= 0 and ss.get("negTone") != "tense"):
                errs.append(f"DialogueStories ApplyEffects failed to update Gist: {ss}")

            unm = pr.get("unmount") or {}
            bef = unm.get("before") or {}
            aft = unm.get("after") or {}
            for k in ("padCount", "gistCount", "floorCount", "banterCooldowns", "persCache", "digestBuffers", "digestReacted"):
                if int(aft.get(k) or 0) != 0:
                    errs.append(f"StoreManager unmount failed to clear {k}: before={bef} after={aft}")
            if int(bef.get("padCount") or 0) <= 0 or int(bef.get("gistCount") or 0) <= 0:
                errs.append(f"unmount test pre-condition had empty caches: before={bef}")

            summary = (
                f"promise(ttl={prom.get('ttlHours')}h, dV={prom.get('padVBefore')}->{prom.get('padVAfter')}, app={prom.get('approvalAfter')}) | "
                f"alias(offense={al.get('gistOffense')}, padV={al.get('padV')}) | "
                f"hooks(pool={hk.get('warmPool')}, retired={hk.get('retiredAfterAck')}) | "
                f"storyPAD({ss.get('padV0')}->{ss.get('padVPos')}->{ss.get('padVNeg')}) | "
                f"unmount(all 0)"
            )
            details = pr

        ok = len(errs) == 0
        if ok:
            passed += 1
        scenarios_out.append({
            "id": sid, "title": title, "ok": ok, "summary": summary, "errors": errs, "details": details,
        })
    finally:
        if owned_client and worker is not None:
            worker.close()

    return {
        "mode": "eval_emotion",
        "passed": passed,
        "total": len(scenarios_out),
        "scenarios": scenarios_out,
        "gatePass": (passed == len(scenarios_out) and len(scenarios_out) > 0),
    }


def run_eval_scripts(client_cls: Any, suites_dir: Path, shared_client: Any = None) -> dict[str, Any]:
    """Run --eval-scripts E8A suite (12-primitive scripts, spoken gifts, DT_STANDALONE autocomplete, compliance & introspection)."""
    suite_path = suites_dir / "scripts_and_gifts.json"
    spec = json.loads(suite_path.read_text(encoding="utf-8"))
    base_player = spec.get("player") or {"displayName": "Patz Reyes", "firstName": "Patz", "uuid": "player:patz", "isFemale": False}
    base_world = spec.get("world") or {"worldAgeHours": 48.0, "day": 2, "hour": 14.0, "power": True, "water": True}
    npc_def = spec.get("npc") or {"id": "npc_script_companion", "name": "Meghan Reyes", "role": "companion", "colonist": True, "alive": True}
    snap = {"player": dict(base_player), "world": dict(base_world), "npcs": {npc_def["id"]: dict(npc_def)}}

    owned_client = shared_client is None
    worker = shared_client
    if worker is None:
        worker = client_cls(snap)
    else:
        worker.send({"cmd": "LOAD_SNAPSHOT", "snapshot": snap})

    scenarios_out: list[dict[str, Any]] = []
    passed = 0
    try:
        res = worker.send({"cmd": "EVAL_SCRIPTS", "spec": spec})
        raw_results = {r["id"]: r for r in (res.get("results") or [])}
        for sc in spec.get("scenarios") or []:
            sid = sc["id"]
            title = sc.get("title") or sid
            r = raw_results.get(sid) or {}
            errs: list[str] = []
            summary = ""

            if sid == "script_1_trash_bin_anaphora":
                prims = r.get("primitives") or []
                acts = r.get("actions") or []
                if prims != sc["expectPrimitives"]:
                    errs.append(f"expected primitives {sc['expectPrimitives']}, got {prims}")
                if r.get("firstTargetKind") != sc["expectFirstTargetKind"]:
                    errs.append(f"expected firstTargetKind={sc['expectFirstTargetKind']}, got {r.get('firstTargetKind')!r}")
                if r.get("holdMode") != sc["expectHoldMode"]:
                    errs.append(f"expected holdMode={sc['expectHoldMode']}, got {r.get('holdMode')!r}")
                if r.get("holdAnchorKind") != sc["expectHoldAnchorKind"]:
                    errs.append(f"expected holdAnchorKind={sc['expectHoldAnchorKind']}, got {r.get('holdAnchorKind')!r}")
                for fb in sc.get("forbidActions") or []:
                    if fb in acts:
                        errs.append(f"forbidden misparsed action {fb} in {acts}")
                summary = f"prims={prims} target={r.get('firstTargetKind')} anchor={r.get('holdAnchorKind')} actions={acts}"

            elif sid == "script_2_loot_fridge_then_home":
                prims = r.get("primitives") or []
                if prims != sc["expectPrimitives"]:
                    errs.append(f"expected primitives {sc['expectPrimitives']}, got {prims}")
                if r.get("source") != sc["expectSource"]:
                    errs.append(f"expected source={sc['expectSource']}, got {r.get('source')!r}")
                if r.get("filter") != sc["expectFilter"]:
                    errs.append(f"expected filter={sc['expectFilter']}, got {r.get('filter')!r}")
                if r.get("lastTargetKind") != sc["expectLastTargetKind"]:
                    errs.append(f"expected lastTargetKind={sc['expectLastTargetKind']}, got {r.get('lastTargetKind')!r}")
                summary = f"prims={prims} source={r.get('source')} filter={r.get('filter')} lastTarget={r.get('lastTargetKind')}"

            elif sid == "script_3_room_pickup_to_crate":
                prims = r.get("primitives") or []
                if prims != sc["expectPrimitives"]:
                    errs.append(f"expected primitives {sc['expectPrimitives']}, got {prims}")
                if r.get("firstScope") != sc["expectFirstScope"]:
                    errs.append(f"expected firstScope={sc['expectFirstScope']}, got {r.get('firstScope')!r}")
                if r.get("storeDest") != sc["expectStoreDest"]:
                    errs.append(f"expected storeDest={sc['expectStoreDest']}, got {r.get('storeDest')!r}")
                if r.get("filter") != sc["expectFilter"]:
                    errs.append(f"expected filter={sc['expectFilter']}, got {r.get('filter')!r}")
                summary = f"prims={prims} scope={r.get('firstScope')} dest={r.get('storeDest')} filter={r.get('filter')}"

            elif sid == "script_4_fridge_food_then_door":
                prims = r.get("primitives") or []
                if prims != sc["expectPrimitives"]:
                    errs.append(f"expected primitives {sc['expectPrimitives']}, got {prims}")
                if r.get("transferSource") != sc["expectTransferSource"]:
                    errs.append(f"expected transferSource={sc['expectTransferSource']}, got {r.get('transferSource')!r}")
                if r.get("transferFilter") != sc["expectTransferFilter"]:
                    errs.append(f"expected transferFilter={sc['expectTransferFilter']}, got {r.get('transferFilter')!r}")
                if r.get("holdAnchorKind") != sc["expectHoldAnchorKind"]:
                    errs.append(f"expected holdAnchorKind={sc['expectHoldAnchorKind']}, got {r.get('holdAnchorKind')!r}")
                summary = f"prims={prims} source={r.get('transferSource')} filter={r.get('transferFilter')} anchor={r.get('holdAnchorKind')}"

            elif sid == "script_5_exclusion_and_self_correction":
                if r.get("excludeFilter") != sc["expectExcludeFilter"]:
                    errs.append(f"expected excludeFilter={sc['expectExcludeFilter']!r}, got {r.get('excludeFilter')!r}")
                if not r.get("selfCorrected"):
                    errs.append("expected selfCorrected=true")
                if r.get("correctionPrimitives") != sc["expectCorrectionPrimitives"]:
                    errs.append(f"expected correctionPrimitives={sc['expectCorrectionPrimitives']}, got {r.get('correctionPrimitives')}")
                if r.get("correctionHoldMode") != sc["expectCorrectionHoldMode"]:
                    errs.append(f"expected correctionHoldMode={sc['expectCorrectionHoldMode']}, got {r.get('correctionHoldMode')!r}")
                summary = f"exclude={r.get('excludeFilter')!r} | selfCorrected={r.get('selfCorrected')} prims={r.get('correctionPrimitives')} mode={r.get('correctionHoldMode')}"

            elif sid == "script_6_spoken_gifts_with_player_inv":
                got_by_id = {c["id"]: c for c in (r.get("cases") or [])}
                ok_cnt = 0
                for gc in sc.get("cases") or []:
                    gr = got_by_id.get(gc["id"]) or {}
                    c_ok = True
                    if gr.get("status") != gc["expectStatus"]:
                        errs.append(f"{gc['id']}: expected status={gc['expectStatus']}, got {gr.get('status')!r} (reply={gr.get('reply')!r})")
                        c_ok = False
                    if "expectQty" in gc and int(gr.get("acceptedQty") or 0) != int(gc["expectQty"]):
                        errs.append(f"{gc['id']}: expected acceptedQty={gc['expectQty']}, got {gr.get('acceptedQty')}")
                        c_ok = False
                    if "expectRequestedQty" in gc and int(gr.get("requestedQty") or 0) != int(gc["expectRequestedQty"]):
                        errs.append(f"{gc['id']}: expected requestedQty={gc['expectRequestedQty']}, got {gr.get('requestedQty')}")
                        c_ok = False
                    if "expectAcceptedQty" in gc and int(gr.get("acceptedQty") or 0) != int(gc["expectAcceptedQty"]):
                        errs.append(f"{gc['id']}: expected acceptedQty={gc['expectAcceptedQty']}, got {gr.get('acceptedQty')}")
                        c_ok = False
                    if gc.get("expectFeeling") and gr.get("feeling") != gc["expectFeeling"]:
                        errs.append(f"{gc['id']}: expected feeling={gc['expectFeeling']}, got {gr.get('feeling')!r}")
                        c_ok = False
                    if gc.get("expectFeeling") == "disgust" and float(gr.get("padV") or 0.0) >= 0.0:
                        errs.append(f"{gc['id']}: expected rotten backfire PAD V < 0, got {gr.get('padV')}")
                        c_ok = False
                    if gc.get("expectPeaceOffering") and not gr.get("isPeaceOffering"):
                        errs.append(f"{gc['id']}: expected isPeaceOffering=true")
                        c_ok = False
                    if c_ok:
                        ok_cnt += 1
                summary = f"{ok_cnt}/{len(sc.get('cases') or [])} spoken gift cases verified"

            elif sid == "script_7_dt_standalone_autocomplete":
                leaks = r.get("leaks") or []
                if leaks:
                    errs.append(f"DT_STANDALONE leaked {len(leaks)} PH physical command suggestions: {leaks[:5]}")
                got_pref = {p["prefix"]: p.get("labels") or [] for p in (r.get("prefixResults") or [])}
                for pp in sc.get("prefixProbes") or []:
                    lbls = got_pref.get(pp["prefix"]) or []
                    if not any(pp["expectWordPrefix"] in lbl for lbl in lbls):
                        errs.append(f"prefix {pp['prefix']!r} missing {pp['expectWordPrefix']!r} in {lbls}")
                    for fb in pp.get("forbidAutocorrect") or []:
                        if fb in lbls:
                            errs.append(f"prefix {pp['prefix']!r} emitted spurious autocorrect {fb!r} in {lbls}")
                summary = f"leaks={len(leaks)} across {len(sc.get('leakProbes') or [])} probes | prefixes={got_pref}"

            elif sid == "script_8_compliance_and_introspection":
                comp = r.get("compliance") or {}
                intr = r.get("introspection") or {}
                if comp.get("willing") != "COMPLY_WILLINGLY":
                    errs.append(f"expected COMPLY_WILLINGLY, got {comp.get('willing')!r}")
                if comp.get("grudging") != "COMPLY_GRUDGINGLY":
                    errs.append(f"expected COMPLY_GRUDGINGLY, got {comp.get('grudging')!r}")
                if comp.get("need") != "REFUSE_NEED":
                    errs.append(f"expected REFUSE_NEED, got {comp.get('need')!r}")
                if comp.get("danger") != "REFUSE_DANGER":
                    errs.append(f"expected REFUSE_DANGER, got {comp.get('danger')!r}")
                ar = str(intr.get("activeReply") or "")
                pr = str(intr.get("pausedReply") or "")
                sr = str(intr.get("stalledReply") or "")
                if "step 1 of" not in ar.lower():
                    errs.append(f"active plan introspection failed: {ar!r}")
                if "paused" not in pr.lower() or "hostiles" not in pr.lower():
                    errs.append(f"combat-paused plan introspection failed: {pr!r}")
                if "movement stalled" not in sr.lower():
                    errs.append(f"stalled plan introspection failed: {sr!r}")
                summary = f"compliance={comp} | active={ar!r} | paused={pr!r} | stalled={sr!r}"

            elif sid == "script_9_vad_panic_grief_defiance":
                p = r.get("panic") or {}
                g = r.get("grief") or {}
                d = r.get("defiance") or {}
                if not (float(p.get("arousal") or 0) >= 0.70 and float(p.get("dominance") or 0) <= -0.40):
                    errs.append(f"panic expected high A / low D, got A={p.get('arousal')} D={p.get('dominance')}")
                if not (float(g.get("arousal") or 1) <= 0.35 and float(g.get("dominance") or 0) <= -0.40):
                    errs.append(f"grief expected low A / low D, got A={g.get('arousal')} D={g.get('dominance')}")
                if not (float(d.get("arousal") or 0) >= 0.70 and float(d.get("dominance") or 0) >= 0.50):
                    errs.append(f"defiance expected high A / high D, got A={d.get('arousal')} D={d.get('dominance')}")
                if float((r.get("padDefiance") or {}).get("d") or 0) <= float((r.get("padPanic") or {}).get("d") or 0):
                    errs.append("PAD dominance failed to diverge between defiance and panic")
                summary = f"panic(A={p.get('arousal')},D={p.get('dominance')}) grief(A={g.get('arousal')},D={g.get('dominance')}) defiance(A={d.get('arousal')},D={d.get('dominance')})"

            elif sid == "script_10_causal_survival_and_world_coherence":
                wet_r = str((r.get("wet") or {}).get("reply") or "").lower()
                gen_r = str((r.get("gen") or {}).get("reply") or "").lower()
                cut_r = str((r.get("cut") or {}).get("reply") or "").lower()
                fr_r = str((r.get("fridgePowerOut") or {}).get("reply") or "").lower()
                wa_r = str((r.get("waterOut") or {}).get("reply") or "").lower()
                pb = r.get("preBarricade") or {}
                pr = r.get("preRefuel") or {}
                if "towel" not in wet_r and "dry" not in wet_r:
                    errs.append(f"wet clothes causal reply missing dry/towel advice: {wet_r!r}")
                if "electronic scrap" not in gen_r:
                    errs.append(f"generator sputtering missing electronic scrap remedy: {gen_r!r}")
                if "suture" not in cut_r and "bandage" not in cut_r:
                    errs.append(f"deep cut missing suture/bandage remedy: {cut_r!r}")
                if "rotten" not in fr_r:
                    errs.append(f"powerOn=false day=10 missing rotten fridge warning: {fr_r!r}")
                if "rain" not in wa_r and "boil" not in wa_r:
                    errs.append(f"waterOn=false missing rain/boil shift: {wa_r!r}")
                if pb.get("ok") is not False or "nails" not in (pb.get("missingItems") or []):
                    errs.append(f"barricade precondition failed to detect missing nails/planks: {pb!r}")
                if pr.get("ok") is not False or "gas_can" not in (pr.get("missingItems") or []):
                    errs.append(f"refuel precondition failed to detect missing gas_can: {pr!r}")
                summary = f"fridge={fr_r[:48]!r} | barMissing={pb.get('missingItems')} | refuelMissing={pr.get('missingItems')}"

            elif sid == "script_11_dt_abstract_out_of_scope":
                rows = r.get("probes") or []
                if len(rows) < 3:
                    errs.append(f"expected >=3 DTAbstract out-of-scope probes, got {len(rows)}")
                replies = set()
                for row in rows:
                    rep = str(row.get("reply") or "")
                    if row.get("branch") != "ACTION_OUT_OF_SCOPE":
                        errs.append(f"{row.get('text')!r}: expected ACTION_OUT_OF_SCOPE, got {row.get('branch')!r}")
                    if not rep or "Tell me what you need from the road." in rep:
                        errs.append(f"{row.get('text')!r}: robotic fallback reply {rep!r}")
                    replies.add(rep)
                if len(replies) < 2:
                    errs.append(f"expected voice/feeling variation across out-of-scope probes, got {replies}")
                summary = f"{len(rows)} DTAbstract (PNC==nil) radio/in-person out-of-scope deflections verified ({len(replies)} unique)"

            elif sid == "script_12_b42_lexicons_and_compositional_realization":
                missing = r.get("b42Missing") or []
                terse = r.get("terse") or {}
                chatty = r.get("chatty") or {}
                if missing:
                    errs.append(f"missing Build 42 lexicon entries: {missing}")
                if int(terse.get("wordCount") or 99) > 14 or int(terse.get("clauseCount") or 9) > 2:
                    errs.append(f"terse compositional reply exceeded budget: {terse!r}")
                if int(chatty.get("clauseCount") or 0) < 3:
                    errs.append(f"chatty+calm expected 3 clauses, got {chatty!r}")
                if "Ekron" not in str(terse.get("text") or "") or "Brandenburg" not in str(chatty.get("text") or ""):
                    errs.append(f"echo_target missing in compositional replies: terse={terse.get('text')!r} chatty={chatty.get('text')!r}")
                summary = f"b42Missing=0 | terse({terse.get('wordCount')}w,{terse.get('clauseCount')}c)={terse.get('text')!r} | chatty({chatty.get('clauseCount')}c)={chatty.get('text')!r}"

            ok = len(errs) == 0
            if ok:
                passed += 1
            scenarios_out.append({"id": sid, "title": title, "ok": ok, "summary": summary, "errors": errs})
    finally:
        if owned_client and worker is not None:
            worker.close()

    return {
        "mode": "eval_scripts",
        "passed": passed,
        "total": len(scenarios_out),
        "scenarios": scenarios_out,
        "gatePass": (passed == len(scenarios_out) and len(scenarios_out) > 0),
    }
