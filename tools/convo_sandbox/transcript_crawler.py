"""Filtered persona x surface UI crawler and post-turn affordance auditor.

Produces compact Context-Card Markdown + JSONL transcript packs so human and AI
auditors can immediately verify groundedness, perspective, fallback quality, and
post-turn choice coherence across PsychopatzCore, ProjectHoomans, and DynamicTrading.
"""
from __future__ import annotations

import json
from pathlib import Path
from typing import Any, Optional

from ui_perspective_audit import audit_live_choices, normalize_repo_filter

# Canonical persona presets applied strictly in sandbox RAM on top of a real save NPC.
PERSONA_MATRIX: list[dict[str, Any]] = [
    {
        "id": "stranger",
        "owner": "ProjectHoomans",
        "surfaces": ["full", "inline"],
        "sets": {
            "npc.role": "survivor",
            "npc.isCompanion": "false",
            "npc.isTrader": "false",
            "npc.hostile": "false",
            "npc.mood": "calm",
            "npc.injured": "false",
            "bond.approval": "0",
            "bond.familiarity": "0",
            "bond.respect": "0",
        },
    },
    {
        "id": "friendly",
        "owner": "ProjectHoomans",
        "surfaces": ["full"],
        "sets": {
            "npc.role": "guard",
            "npc.isCompanion": "false",
            "npc.isTrader": "false",
            "npc.hostile": "false",
            "npc.mood": "calm",
            "npc.injured": "false",
            "bond.approval": "60",
            "bond.familiarity": "70",
            "bond.respect": "55",
        },
    },
    {
        "id": "companion",
        "owner": "ProjectHoomans",
        "surfaces": ["full", "radio"],
        "sets": {
            "npc.role": "companion",
            "npc.isCompanion": "true",
            "npc.isTrader": "false",
            "npc.hostile": "false",
            "npc.mood": "calm",
            "npc.injured": "false",
            "bond.approval": "55",
            "bond.familiarity": "80",
            "bond.respect": "50",
        },
    },
    {
        "id": "injured",
        "owner": "ProjectHoomans",
        "surfaces": ["full"],
        "sets": {
            "npc.role": "companion",
            "npc.isCompanion": "true",
            "npc.isTrader": "false",
            "npc.hostile": "false",
            "npc.mood": "panicked",
            "npc.injured": "true",
            "bond.approval": "45",
            "bond.familiarity": "60",
            "bond.respect": "40",
        },
    },
    {
        "id": "estranged",
        "owner": "PsychopatzCore",
        "surfaces": ["full"],
        "sets": {
            "npc.role": "survivor",
            "npc.isCompanion": "false",
            "npc.isTrader": "false",
            "npc.hostile": "false",
            "npc.mood": "annoyed",
            "npc.isEstranged": "true",
            "bond.approval": "-25",
            "bond.familiarity": "45",
            "bond.respect": "-15",
        },
    },
    {
        "id": "hostile",
        "owner": "ProjectHoomans",
        "surfaces": ["inline"],
        "sets": {
            "npc.role": "bandit",
            "npc.isCompanion": "false",
            "npc.isTrader": "false",
            "npc.hostile": "true",
            "npc.mood": "fed_up",
            "bond.approval": "-60",
            "bond.familiarity": "10",
            "bond.respect": "-40",
        },
    },
    {
        "id": "merchant_live",
        "owner": "DynamicTrading",
        "surfaces": ["full"],
        "sets": {
            "npc.role": "trader",
            "npc.isTrader": "true",
            "npc.isCompanion": "false",
            "npc.hostile": "false",
            "npc.mood": "calm",
            "bond.approval": "20",
            "bond.familiarity": "30",
            "bond.respect": "25",
        },
    },
    {
        "id": "merchant_radio",
        "owner": "DynamicTrading",
        "surfaces": ["radio"],
        "sets": {
            "npc.role": "trader",
            "npc.isTrader": "true",
            "npc.isCompanion": "false",
            "npc.hostile": "false",
            "npc.mood": "calm",
            "bond.approval": "20",
            "bond.familiarity": "30",
            "bond.respect": "25",
            "ctx.channel": "radio",
            "ctx.surface": "radio",
        },
    },
]

# Post-turn affordance probes designed to catch incoherent generated buttons.
AFFORDANCE_PROBES: list[dict[str, Any]] = [
    {
        "id": "clarification_gibberish",
        "owner": "ProjectHoomans",
        "persona": "friendly",
        "say": "purple elephant saxophone",
        "expectBranch": "ASK_CLARIFICATION",
        "forbidChoiceIDs": ["generated.accept", "generated.agree", "generated.disagree"],
        "reason": "Debate affordances (accept/agree/disagree) must not appear after ASK_CLARIFICATION.",
    },
    {
        "id": "known_identity_repeat",
        "owner": "ProjectHoomans",
        "persona": "friendly",
        "say": "who are you?",
        "forbidChoiceIDs": ["question.identity", "generated.accept", "generated.agree"],
        "reason": "Known NPC should not re-offer question.identity or debate accept/agree after repeating their name.",
    },
    {
        "id": "non_companion_order_gate",
        "owner": "ProjectHoomans",
        "persona": "stranger",
        "say": "stay here",
        "forbidBranches": ["COMMAND_ACCEPTED"],
        "reason": "Non-companion stranger must not accept a companion movement order.",
    },
    {
        "id": "radio_trader_no_physical_trade",
        "owner": "DynamicTrading",
        "persona": "merchant_radio",
        "say": "hello",
        "forbidChoiceIDs": ["core.trade.dt", "trade_open"],
        "reason": "Radio trader session must not offer physical in-person trade window.",
    },
    {
        "id": "factual_health_no_debate",
        "owner": "ProjectHoomans",
        "persona": "injured",
        "say": "you look kinda hurt",
        "expectBranch": "QUESTION_RECEIVED",
        "forbidChoiceIDs": ["generated.accept", "generated.agree", "generated.disagree"],
        "reason": "Factual injured health check must not surface debate affordances (accept/agree/disagree).",
    },
    {
        "id": "factual_needs_no_debate",
        "owner": "ProjectHoomans",
        "persona": "companion",
        "say": "you running low on anything?",
        "expectBranch": "QUESTION_RECEIVED",
        "forbidChoiceIDs": ["generated.accept", "generated.agree", "generated.disagree"],
        "reason": "Factual supply/needs check must not surface debate affordances (accept/agree/disagree).",
    },
    {
        "id": "trader_buying_policy_no_debate",
        "owner": "DynamicTrading",
        "persona": "merchant_live",
        "say": "What are you buying?",
        "expectBranch": "BUYING_POLICY_RECEIVED",
        "forbidChoiceIDs": ["generated.accept", "generated.agree", "generated.disagree"],
        "reason": "Trader buying policy info must not surface debate affordances (accept/agree/disagree).",
    },
    {
        "id": "unknown_identity_exclusive_exchange",
        "owner": "ProjectHoomans",
        "persona": "stranger",
        "say": "Who are you?",
        "expectBranch": "QUESTION_RECEIVED",
        "requireChoiceBands": ["exclusive_identity"],
        "forbidChoiceIDs": [
            "question.identity_nickname",
            "question.identity_surname",
            "question.identity_faction",
            "hub.about_you",
            "generated.acknowledge",
            "generated.ask_why",
        ],
        "reason": "Asking an unknown stranger 'Who are you?' must enter exclusive identity exchange with zero leaked AboutYou facets or generic chatter.",
    },
    {
        "id": "cold_stranger_no_warm_checkin_story",
        "owner": "ProjectHoomans",
        "persona": "stranger",
        "say": "What's up?",
        "expectBranch": "QUESTION_RECEIVED",
        "requireChoiceIDs": ["question.whats_up"],
        "forbidChoiceIDs": [
            "story_bond_checkin",
            "question.identity_nickname",
            "question.identity_surname",
        ],
        "reason": "Cold stranger must keep 'What's up?' on the root bar and hide warm bond_checkin stories and AboutYou facets.",
    },
    {
        "id": "social_inquiry_keeps_core_and_blocks_debate",
        "owner": "ProjectHoomans",
        "persona": "friendly",
        "say": "Who else is with you?",
        "expectBranch": "SOCIAL_INQUIRY_ROSTER",
        "requireChoiceIDs": ["question.whats_up"],
        "forbidChoiceIDs": ["generated.accept", "generated.agree", "generated.disagree"],
        "reason": "Social inquiry roster must suppress debate buttons while preserving Band 2 core topics.",
    },
]


def _apply_persona(client: Any, npc_id: str, persona: dict[str, Any], surface: str) -> None:
    client.send({"cmd": "RESET"})
    for path, val in persona["sets"].items():
        client.send({"cmd": "SET", "npcId": npc_id, "path": path, "value": str(val)})
    client.send({"cmd": "SET", "npcId": npc_id, "path": "ctx.surface", "value": surface})
    channel = "radio" if surface == "radio" else "in_person"
    client.send({"cmd": "SET", "npcId": npc_id, "path": "ctx.channel", "value": channel})


def check_turn_invariants(turn_res: dict[str, Any], context_tag: str) -> list[dict[str, Any]]:
    """Evaluate grounding, perspective, and fallback invariants on a single turn result."""
    flags: list[dict[str, Any]] = []
    ac = turn_res.get("auditContext") or {}
    sit = ac.get("situation") or {}
    sel = ac.get("selection") or {}
    tr = turn_res.get("trace") or {}
    reply = str(turn_res.get("reply") or "")

    # 1. Bond target isolation
    bkey = str(sit.get("bondTargetKey") or "")
    if bkey and not bkey.startswith("player:"):
        flags.append({"severity": "error", "code": "NPC_BOND_LEAK", "detail": f"bondTargetKey={bkey}"})

    # 2. Empty or placeholder reply
    if not reply.strip() or reply.strip() == "...":
        flags.append({"severity": "error", "code": "EMPTY_OR_ELLIPSIS_REPLY", "detail": repr(reply)})

    # 3. Unexpanded token leak
    if "{" in reply and "}" in reply:
        flags.append({"severity": "error", "code": "UNEXPANDED_TOKEN", "detail": reply[:80]})

    # 4. Generic fallback hit on rich state
    if sel.get("isFallback") and (sit.get("injured") or sit.get("isHostile") or abs(int(sit.get("approval") or 0)) >= 40):
        flags.append({
            "severity": "warning",
            "code": "GENERIC_FALLBACK_ON_RICH_STATE",
            "detail": f"pool={sel.get('chosenPool')} var={sel.get('variant')} (mood={sit.get('mood')}, injured={sit.get('injured')}, app={sit.get('approval')})",
        })

    # 5. Live choice perspective & drift audit
    for issue in audit_live_choices(turn_res.get("choices") or [], context_tag):
        flags.append({
            "severity": "error" if issue["code"] != "label_utterance_mismatch" else "warning",
            "code": issue["code"].upper(),
            "detail": f"{issue['id']}: label={issue['label']!r} utt={issue['utterance']!r}",
        })

    # 6. Post-clarification absurd affordances
    choices = turn_res.get("choices") or []
    if tr.get("branch") == "ASK_CLARIFICATION":
        bad = [
            c.get("id") for c in choices
            if c.get("id") in ("generated.accept", "generated.agree", "generated.disagree")
        ]
        if bad:
            flags.append({
                "severity": "error",
                "code": "ABSURD_POST_CLARIFICATION_AFFORDANCE",
                "detail": ",".join(bad),
            })

    # 7. Choice-consistency & band-contract invariants
    bands = [str(c.get("band") or "") for c in choices]
    choice_ids = [str(c.get("id") or "") for c in choices]
    is_exclusive = any(b.startswith("exclusive_") or b in ("hub_about_you", "closed") for b in bands)
    in_about_hub = any(b == "hub_about_you" for b in bands)
    in_id_exchange = any(b == "exclusive_identity" for b in bands)

    if not in_about_hub:
        leaked = [cid for cid in choice_ids if cid in (
            "question.identity_nickname", "question.identity_surname", "question.identity_faction"
        )]
        if leaked:
            flags.append({
                "severity": "error",
                "code": "LEAKED_ABOUT_YOU_FACET_ON_ROOT",
                "detail": ",".join(leaked),
            })

    if in_id_exchange:
        clutter = [
            f"{c.get('id')}({c.get('band')})" for c in choices
            if c.get("band") != "exclusive_identity"
        ]
        if clutter:
            flags.append({
                "severity": "error",
                "code": "PENDING_IDENTITY_CLUTTER",
                "detail": ",".join(clutter),
            })
        if sit.get("knowsName") is True:
            flags.append({
                "severity": "error",
                "code": "PREMATURE_IDENTITY_UNLOCK",
                "detail": "knowsName=True while exclusive_identity is active",
            })

    if not is_exclusive and choices:
        BAND_RANK = {
            "band1_peers": 1,
            "band1_reaction": 1,
            "band2_trader": 2,
            "band2_core": 2,
            "band3_story": 3,
            "band3_farewell": 3,
        }
        max_seen = 0
        for c in choices:
            b = str(c.get("band") or "")
            rank = BAND_RANK.get(b)
            if rank is not None:
                if rank < max_seen:
                    flags.append({
                        "severity": "error",
                        "code": "CHOICE_BAND_ORDER_VIOLATION",
                        "detail": f"{c.get('id')} in {b} appeared after higher band {max_seen}",
                    })
                    break
                max_seen = rank

        role = str(sit.get("role") or "").lower()
        surface = str(sit.get("surface") or "").lower()
        app = int(sit.get("approval") or 0)
        is_hostile = bool(sit.get("isHostile")) or tr.get("branch") == "CEASEFIRE_REJECTED" or ("ceasefire" in choice_ids)
        is_trader = bool(sit.get("isTrader")) or role in ("trader", "merchant") or any(b == "band2_trader" for b in bands)
        is_root_bar = (surface != "story") and (role != "story") and any(b.startswith("band") for b in bands)
        if role == "bandit" and app < 10 and ("story_bond_checkin" in choice_ids or "story_road_news" in choice_ids):
            flags.append({
                "severity": "error",
                "code": "WARM_STORY_ON_COLD_BANDIT",
                "detail": f"role={role}, app={app}",
            })
        if is_root_bar and not is_hostile and not is_trader and "question.whats_up" not in choice_ids:
            flags.append({
                "severity": "error",
                "code": "CORE_TOPIC_EVICTED",
                "detail": "question.whats_up missing from non-hostile non-trader root bar",
            })

    return flags


BAND_DISPLAY = [
    ("exclusive_story", "EXCL:story"),
    ("exclusive_identity", "EXCL:id   "),
    ("hub_about_you", "HUB:about "),
    ("closed", "CLOSED    "),
    ("band1_peers", "B1:peers  "),
    ("band1_reaction", "B1:react  "),
    ("band2_trader", "B2:trader "),
    ("band2_core", "B2:core   "),
    ("band3_story", "B3:story  "),
    ("band3_farewell", "B3:end    "),
]


def format_choices_by_band(ch_list: list[dict[str, Any]]) -> list[str]:
    if not ch_list:
        return []
    grouped: dict[str, list[str]] = {}
    other: list[str] = []
    known_keys = {k for k, _ in BAND_DISPLAY}
    for c in ch_list:
        b = str(c.get("band") or "")
        lbl = f"{c.get('label')!r}"
        if b in known_keys:
            grouped.setdefault(b, []).append(lbl)
        else:
            other.append(lbl)
    out = [f"  CHOICES [{len(ch_list)}]:"]
    for key, tag in BAND_DISPLAY:
        items = grouped.get(key)
        if items:
            out.append(f"    [{tag}] " + " | ".join(items))
    if other:
        out.append("    [other    ] " + " | ".join(other))
    return out


def format_context_card(turn_res: dict[str, Any], label_override: Optional[str] = None, flags: Optional[list[dict[str, Any]]] = None) -> str:
    ac = turn_res.get("auditContext") or {}
    sit = ac.get("situation") or {}
    sel = ac.get("selection") or {}
    tr = turn_res.get("trace") or {}
    parse = tr.get("parse") or turn_res.get("parse") or {}

    owner = sel.get("owner") or "?"
    hdr = (
        f"[{owner} | {sit.get('surface', 'full')}/{sit.get('channel', 'in_person')} | "
        f"{sit.get('role', '?')} | mood={sit.get('mood', '?')} | injured={sit.get('injured', False)} | "
        f"app={sit.get('approval', 0)}({sit.get('stance', '?')}) | bond={sit.get('bondTargetKey', '?')}"
        f"(iso_npc={sit.get('isolatedNpcBondCount', 0)}) | knowsName={sit.get('knowsName', False)}]"
    )
    lines = [hdr]
    btn = label_override or turn_res.get("buttonLabel")
    psay = turn_res.get("playerSay")
    if btn or psay:
        lines.append(f"  YOU: {psay or btn!r}" + (f" (btn={btn!r})" if btn and psay and btn != psay else ""))
    if parse:
        pct = int(round(float(parse.get("confidence") or 0) * 100))
        lines.append(
            f"  NLU: {parse.get('intent') or '?'}/{parse.get('action') or parse.get('subject') or '-'} "
            f"({pct}%, {parse.get('patternID') or '-'}) -> branch={tr.get('branch') or '-'}"
        )
    lines.append(f"  NPC: {turn_res.get('reply')!r}")
    tier_tag = f"tier={sel.get('tier') or '?'}" + (" [FALLBACK]" if sel.get("isFallback") else "")
    lines.append(f"  SEL: {sel.get('chosenPool') or tr.get('chosenPool') or '-'} :: {sel.get('variant') or tr.get('variant') or '-'} ({tier_tag})")
    rej = sel.get("topRejected") or []
    if rej:
        rtxt = "; ".join(f"{r.get('id')}({r.get('reason')})" for r in rej[:3])
        lines.append(f"  REJ: {rtxt}")
    ch_list = turn_res.get("choices") or []
    if ch_list:
        lines.extend(format_choices_by_band(ch_list))
    for fl in flags or []:
        lines.append(f"  FLAG [{fl['severity'].upper()}] {fl['code']}: {fl['detail']}")
    return "\n".join(lines)


def run_affordance_audit(
    client: Any,
    npc_id: str,
    repo_filter: Optional[str] = None,
) -> dict[str, Any]:
    norm_owner = normalize_repo_filter(repo_filter)
    by_id = {p["id"]: p for p in PERSONA_MATRIX}
    results: list[dict[str, Any]] = []
    passed, failed = 0, 0

    for probe in AFFORDANCE_PROBES:
        if norm_owner and probe["owner"] != norm_owner:
            continue
        persona = by_id[probe["persona"]]
        surface = persona["surfaces"][0]
        _apply_persona(client, npc_id, persona, surface)
        client.send({"cmd": "OPEN_SESSION", "npcId": npc_id, "auditContext": True})
        res = client.send({
            "cmd": "SAY",
            "npcId": npc_id,
            "text": probe["say"],
            "auditContext": True,
        }).get("result") or {}
        tr = res.get("trace") or {}
        choices = res.get("choices") or []
        choice_ids = [str(c.get("id") or "") for c in choices]
        choice_bands = [str(c.get("band") or "") for c in choices]
        errs: list[str] = []
        if probe.get("expectBranch") and tr.get("branch") != probe["expectBranch"]:
            errs.append(f"branch={tr.get('branch')!r} != {probe['expectBranch']!r}")
        for fb in probe.get("forbidBranches") or []:
            if tr.get("branch") == fb:
                errs.append(f"forbidden branch {fb!r} fired ({probe['reason']})")
        for cid in probe.get("forbidChoiceIDs") or []:
            if cid in choice_ids:
                errs.append(f"forbidden choice {cid!r} visible ({probe['reason']})")
        for req_id in probe.get("requireChoiceIDs") or []:
            if req_id not in choice_ids:
                errs.append(f"required choice {req_id!r} missing ({probe['reason']})")
        for req_band in probe.get("requireChoiceBands") or []:
            if req_band not in choice_bands:
                errs.append(f"required band {req_band!r} missing ({probe['reason']})")
        if errs:
            failed += 1
        else:
            passed += 1
        results.append({
            "id": probe["id"],
            "owner": probe["owner"],
            "ok": not errs,
            "branch": tr.get("branch"),
            "reply": res.get("reply"),
            "choiceIDs": choice_ids,
            "errors": errs,
        })
    return {
        "ownerFilter": norm_owner,
        "total": passed + failed,
        "passed": passed,
        "failed": failed,
        "probes": results,
    }


def run_ui_crawl(
    client: Any,
    npc_id: str,
    repo_filter: Optional[str] = None,
    surface_filter: Optional[str] = None,
    persona_filter: Optional[str] = None,
    include_stories: bool = True,
    out_dir: Optional[Path] = None,
) -> dict[str, Any]:
    norm_owner = normalize_repo_filter(repo_filter)
    norm_surface = (surface_filter or "").strip().lower()
    if norm_surface in ("", "all", "*"):
        norm_surface = ""
    norm_persona = (persona_filter or "").strip().lower()
    if norm_persona in ("", "all", "*"):
        norm_persona = ""

    transcript_cards: list[str] = []
    jsonl_records: list[dict[str, Any]] = []
    flag_counts: dict[str, int] = {}
    error_count = 0
    warning_count = 0
    turns_crawled = 0

    def record(tag: str, res: dict[str, Any], btn_lbl: Optional[str] = None) -> None:
        nonlocal error_count, warning_count, turns_crawled
        turns_crawled += 1
        flags = check_turn_invariants(res, tag)
        for fl in flags:
            flag_counts[fl["code"]] = flag_counts.get(fl["code"], 0) + 1
            if fl["severity"] == "error":
                error_count += 1
            else:
                warning_count += 1
        transcript_cards.append(format_context_card(res, btn_lbl, flags))
        jsonl_records.append({
            "tag": tag,
            "buttonLabel": btn_lbl or res.get("buttonLabel"),
            "playerSay": res.get("playerSay"),
            "reply": res.get("reply"),
            "trace": res.get("trace"),
            "auditContext": res.get("auditContext"),
            "flags": flags,
        })

    # 1. Crawl Persona x Surface opening + every non-farewell landing button + farewell
    for persona in PERSONA_MATRIX:
        if norm_owner and persona["owner"] != norm_owner:
            continue
        if norm_persona and persona["id"] != norm_persona:
            continue
        for surface in persona["surfaces"]:
            if norm_surface and surface != norm_surface:
                continue
            _apply_persona(client, npc_id, persona, surface)
            opened = client.send({"cmd": "OPEN_SESSION", "npcId": npc_id, "auditContext": True})["result"]
            tag_base = f"{persona['id']}@{surface}"
            record(f"{tag_base}:open", opened)
            landing = list(opened.get("choices") or [])
            for ch in landing:
                if ch.get("kind") in ("farewell", "reopen", "story_cancel"):
                    continue
                _apply_persona(client, npc_id, persona, surface)
                client.send({"cmd": "OPEN_SESSION", "npcId": npc_id})
                clicked = client.send({
                    "cmd": "CLICK_CHOICE",
                    "npcId": npc_id,
                    "choice": ch,
                    "auditContext": True,
                })["result"]
                record(f"{tag_base}:click:{ch.get('id')}", clicked, ch.get("label"))
            # Farewell check
            _apply_persona(client, npc_id, persona, surface)
            client.send({"cmd": "OPEN_SESSION", "npcId": npc_id})
            ended = client.send({"cmd": "END_SESSION", "npcId": npc_id})["result"]
            record(f"{tag_base}:end", ended)

    # 2. Crawl DialogueStories (opening + first-level choices) filtered by owner
    stories_crawled = 0
    if include_stories and not norm_persona:
        stories = client.send({"cmd": "LIST_STORIES", "owner": norm_owner}).get("stories") or []
        for s in stories:
            stories_crawled += 1
            sid = s["id"]
            client.send({"cmd": "RESET"})
            op = client.send({"cmd": "STORY_OPEN", "npcId": npc_id, "storyID": sid}).get("story") or {}
            story_choices = [
                {
                    "id": f"story:{sid}:{c.get('id')}",
                    "kind": "story_choice",
                    "label": c.get("label"),
                    "utterance": c.get("say"),
                    "source": f"DialogueStories:{sid}",
                }
                for c in (op.get("choices") or [])
            ]
            fake_res = {
                "reply": op.get("opening"),
                "choices": story_choices,
                "trace": {"branch": "STORY_OPEN", "chosenPool": sid, "variant": op.get("variantID")},
                "auditContext": {
                    "situation": {"surface": "story", "channel": "in_person", "role": "story", "mood": "calm", "bondTargetKey": "player:sandbox"},
                    "selection": {"owner": s.get("owner"), "chosenPool": sid, "variant": op.get("variantID"), "tier": "normal", "isFallback": False},
                    "nextChoices": story_choices,
                },
            }
            record(f"story:{sid}:open", fake_res)

    written_files: list[str] = []
    if out_dir is not None:
        out_dir.mkdir(parents=True, exist_ok=True)
        suffix = (repo_filter or "all").lower()
        md_path = out_dir / f"transcript_pack_{suffix}.md"
        jsonl_path = out_dir / f"transcript_pack_{suffix}.jsonl"
        md_header = [
            f"# Conversation Audit Transcript Pack (`repo={repo_filter or 'all'}`, `surface={surface_filter or 'all'}`, `persona={persona_filter or 'all'}`)",
            f"- Turns crawled: **{turns_crawled}** (stories: **{stories_crawled}**)",
            f"- Errors: **{error_count}**, Warnings: **{warning_count}**",
            f"- Flag counts: `{json.dumps(flag_counts, sort_keys=True)}`",
            "",
            "```text",
        ]
        md_path.write_text("\n".join(md_header + transcript_cards + ["```", ""]), encoding="utf-8")
        jsonl_path.write_text("\n".join(json.dumps(r) for r in jsonl_records) + "\n", encoding="utf-8")
        written_files = [str(md_path), str(jsonl_path)]

    return {
        "ownerFilter": norm_owner,
        "surfaceFilter": norm_surface or None,
        "personaFilter": norm_persona or None,
        "turnsCrawled": turns_crawled,
        "storiesCrawled": stories_crawled,
        "errorCount": error_count,
        "warningCount": warning_count,
        "flagCounts": dict(sorted(flag_counts.items())),
        "writtenFiles": written_files,
        "sampleCards": transcript_cards[:8],
    }
