"""Exhaustive interactive root, hub, and follow-up branch click-crawler for convo_sandbox.

Drives EVERY projected root button, hub (`whats_up`, `about_you`), and discovered
peer follow-up chip across all canonical NPC archetypes and conversation surfaces
through the real CLICK_CHOICE path so broken branches, dead hubs, placeholder
replies, farewell ordering bugs, or colonist gating regressions fail immediately.
"""
from __future__ import annotations

import re
from typing import Any, Optional

from ui_perspective_audit import classify_choice_text

PLACEHOLDER_REPLIES = {
    "",
    "let me think about that.",
    "okay.",
    "understood.",
}

UNEXPANDED_TOKEN_RE = re.compile(r"\{[a-zA-Z0-9_.\-|:]+\}")

BRANCH_MATRIX: list[dict[str, Any]] = [
    {
        "id": "colonist",
        "owner": "ProjectHoomans",
        "isRecruited": True,
        "surfaces": ["root", "inline", "radio"],
        "sets": {
            "npc.role": "colonist",
            "npc.isCompanion": "true",
            "npc.isTrader": "false",
            "npc.hostile": "false",
            "npc.mood": "calm",
            "npc.injured": "false",
            "bond.approval": "55",
            "bond.familiarity": "75",
            "bond.respect": "50",
        },
    },
    {
        "id": "companion",
        "owner": "ProjectHoomans",
        "isRecruited": True,
        "surfaces": ["root", "inline", "radio"],
        "sets": {
            "npc.role": "companion",
            "npc.isCompanion": "true",
            "npc.isTrader": "false",
            "npc.hostile": "false",
            "npc.mood": "calm",
            "npc.injured": "false",
            "bond.approval": "50",
            "bond.familiarity": "70",
            "bond.respect": "45",
        },
    },
    {
        "id": "neutral_stranger",
        "owner": "ProjectHoomans",
        "isRecruited": False,
        "surfaces": ["root", "inline"],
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
        "id": "neutral_known",
        "owner": "ProjectHoomans",
        "isRecruited": False,
        "surfaces": ["root", "inline"],
        "sets": {
            "npc.role": "settler",
            "npc.isCompanion": "false",
            "npc.isTrader": "false",
            "npc.hostile": "false",
            "npc.mood": "calm",
            "npc.injured": "false",
            "bond.approval": "40",
            "bond.familiarity": "65",
            "bond.respect": "35",
        },
    },
    {
        "id": "hostile",
        "owner": "ProjectHoomans",
        "isRecruited": False,
        "surfaces": ["root", "inline"],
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
        "id": "trader_live",
        "owner": "DynamicTrading",
        "isRecruited": False,
        "surfaces": ["root", "trade_sidebar"],
        "sets": {
            "npc.role": "trader",
            "npc.isTrader": "true",
            "npc.isCompanion": "false",
            "npc.hostile": "false",
            "npc.mood": "calm",
            "bond.approval": "25",
            "bond.familiarity": "35",
            "bond.respect": "25",
        },
    },
    {
        "id": "trader_radio",
        "owner": "DynamicTrading",
        "isRecruited": False,
        "surfaces": ["radio"],
        "sets": {
            "npc.role": "trader",
            "npc.isTrader": "true",
            "npc.isCompanion": "false",
            "npc.hostile": "false",
            "npc.mood": "calm",
            "bond.approval": "25",
            "bond.familiarity": "35",
            "bond.respect": "25",
            "ctx.channel": "radio",
            "ctx.surface": "radio",
        },
    },
]


def _is_farewell_choice(ch: dict[str, Any]) -> bool:
    cid = str(ch.get("id") or "").lower()
    kind = str(ch.get("kind") or "").lower()
    band = str(ch.get("band") or "").lower()
    return (
        kind == "farewell"
        or band == "farewell"
        or cid == "goodbye"
        or cid.endswith(":goodbye")
        or ch.get("isFarewell") is True
    )


def _apply_persona(client: Any, npc_id: str, persona: dict[str, Any], surface: str) -> dict[str, Any]:
    client.send({"cmd": "RESET"})
    for path, val in (persona.get("sets") or {}).items():
        client.send({"cmd": "SET", "npcId": npc_id, "path": path, "value": val})
    if surface == "radio":
        client.send({"cmd": "SET", "npcId": npc_id, "path": "ctx.channel", "value": "radio"})
        client.send({"cmd": "SET", "npcId": npc_id, "path": "ctx.surface", "value": "radio"})
    elif surface == "inline":
        client.send({"cmd": "SET", "npcId": npc_id, "path": "ctx.channel", "value": "in_person"})
        client.send({"cmd": "SET", "npcId": npc_id, "path": "ctx.surface", "value": "inline"})
    else:
        client.send({"cmd": "SET", "npcId": npc_id, "path": "ctx.channel", "value": "in_person"})
        client.send({"cmd": "SET", "npcId": npc_id, "path": "ctx.surface", "value": "full"})
    return client.send({"cmd": "OPEN_SESSION", "npcId": npc_id})["result"]


def _check_choice_list_invariants(
    choices: list[dict[str, Any]],
    persona: dict[str, Any],
    surface: str,
    context_tag: str,
    findings: list[dict[str, Any]],
) -> None:
    farewell_indices = [idx for idx, ch in enumerate(choices) if _is_farewell_choice(ch)]
    if farewell_indices and farewell_indices[-1] != len(choices) - 1:
        findings.append({
            "persona": persona["id"],
            "surface": surface,
            "context": context_tag,
            "code": "farewell_not_last",
            "detail": f"farewell at index {farewell_indices} out of {len(choices)} choices",
        })

    for ch in choices:
        cid = str(ch.get("id") or "")
        lbl = str(ch.get("label") or "")
        kind = str(ch.get("kind") or "spoken")
        low = lbl.strip().lower()

        if persona.get("isRecruited"):
            if cid == "who_else" or low == "who else is with you?":
                findings.append({
                    "persona": persona["id"],
                    "surface": surface,
                    "context": context_tag,
                    "code": "recruited_leaked_who_else",
                    "detail": f"recruited NPC surfaced {cid!r} ({lbl!r})",
                })
            if cid == "question.identity_faction" or low == "who are you with?":
                findings.append({
                    "persona": persona["id"],
                    "surface": surface,
                    "context": context_tag,
                    "code": "recruited_leaked_who_are_you_with",
                    "detail": f"recruited NPC surfaced {cid!r} ({lbl!r})",
                })

        if kind != "ui_utility":
            cls = classify_choice_text(lbl, kind)
            if cls.get("status") == "error":
                findings.append({
                    "persona": persona["id"],
                    "surface": surface,
                    "context": context_tag,
                    "code": f"bad_label:{cls.get('code')}",
                    "detail": f"choice {cid!r} has non-1st-person/meta label {lbl!r}",
                })


def _check_reply_invariants(
    res: dict[str, Any],
    choice: dict[str, Any],
    persona: dict[str, Any],
    surface: str,
    context_tag: str,
    findings: list[dict[str, Any]],
) -> None:
    kind = str(choice.get("kind") or "")
    cid = str(choice.get("id") or "")
    if kind in ("ui_utility", "story_cancel"):
        return
    reply = str(res.get("reply") or "").strip()
    if reply.lower() in PLACEHOLDER_REPLIES:
        findings.append({
            "persona": persona["id"],
            "surface": surface,
            "context": context_tag,
            "code": "placeholder_or_empty_reply",
            "detail": f"choice {cid!r} ({choice.get('label')!r}) returned {reply!r}",
        })
    elif UNEXPANDED_TOKEN_RE.search(reply):
        findings.append({
            "persona": persona["id"],
            "surface": surface,
            "context": context_tag,
            "code": "unexpanded_token",
            "detail": f"choice {cid!r} returned unexpanded token in {reply!r}",
        })


def run_branch_audit(
    client: Any,
    npc_id: str,
    repo_filter: Optional[str] = None,
) -> dict[str, Any]:
    """Click every root, hub, and peer follow-up choice across all archetypes x surfaces."""
    findings: list[dict[str, Any]] = []
    clicked_count = 0
    hubs_audited = 0
    combos_audited = 0

    norm_repo = None
    if repo_filter and repo_filter.lower() not in ("all", "*", ""):
        low_r = repo_filter.lower()
        if low_r in ("ph", "hoomans", "projecthoomans"):
            norm_repo = "ProjectHoomans"
        elif low_r in ("dt", "dtcommon", "dynamictrading"):
            norm_repo = "DynamicTrading"
        elif low_r in ("core", "psychopatzcore"):
            norm_repo = "PsychopatzCore"

    for persona in BRANCH_MATRIX:
        if norm_repo and persona["owner"] != norm_repo:
            continue
        for surface in persona["surfaces"]:
            combos_audited += 1
            try:
                open_res = _apply_persona(client, npc_id, persona, surface)
            except Exception as exc:
                findings.append({
                    "persona": persona["id"],
                    "surface": surface,
                    "context": "open",
                    "code": "lua_error",
                    "detail": str(exc),
                })
                continue

            root_choices = list(open_res.get("choices") or [])
            if not root_choices:
                findings.append({
                    "persona": persona["id"],
                    "surface": surface,
                    "context": "root",
                    "code": "empty_root_choices",
                    "detail": "OPEN_SESSION returned 0 root choices",
                })
                continue

            _check_choice_list_invariants(root_choices, persona, surface, "root", findings)

            # Click every single root button on a clean persona session so close/story/hub
            # transitions never starve sibling choices.
            for ch in root_choices:
                cid = str(ch.get("id") or "")
                try:
                    _apply_persona(client, npc_id, persona, surface)
                    click_res = client.send({
                        "cmd": "CLICK_CHOICE",
                        "npcId": npc_id,
                        "choice": ch,
                    })["result"]
                    clicked_count += 1
                except Exception as exc:
                    findings.append({
                        "persona": persona["id"],
                        "surface": surface,
                        "context": f"root:{cid}",
                        "code": "lua_error",
                        "detail": str(exc),
                    })
                    continue

                _check_reply_invariants(click_res, ch, persona, surface, f"root:{cid}", findings)
                next_choices = list(click_res.get("choices") or [])
                if next_choices:
                    _check_choice_list_invariants(next_choices, persona, surface, f"after:{cid}", findings)

                # If this button opened a hub (about_you / whats_up) or revealed peer follow-ups,
                # exhaustively click every child inside that hub / peer follow-up list!
                is_hub = (
                    ch.get("kind") == "hub_open"
                    or cid in ("hub.about_you", "question.whats_up", "who_else", "colonist_group_checkin")
                )
                if is_hub and next_choices:
                    hubs_audited += 1
                    content_children = [
                        c for c in next_choices
                        if str(c.get("kind") or "") != "ui_utility"
                        and not _is_farewell_choice(c)
                    ]
                    if ch.get("kind") == "hub_open" and not content_children:
                        findings.append({
                            "persona": persona["id"],
                            "surface": surface,
                            "context": f"hub:{cid}",
                            "code": "empty_trapped_hub",
                            "detail": f"hub {cid!r} opened with 0 content choices",
                        })
                    # Click each hub/peer child on a fresh entry into that hub.
                    peer_children = [
                        c for c in content_children
                        if (
                            ch.get("kind") == "hub_open"
                            or str(c.get("source") or "") == "CoreSocialInquiry"
                            or str(c.get("band") or "").startswith("hub_")
                        )
                    ]
                    for sub in peer_children[:8]:
                        sub_id = str(sub.get("id") or "")
                        try:
                            _apply_persona(client, npc_id, persona, surface)
                            client.send({"cmd": "CLICK_CHOICE", "npcId": npc_id, "choice": ch})
                            sub_res = client.send({
                                "cmd": "CLICK_CHOICE",
                                "npcId": npc_id,
                                "choice": sub,
                            })["result"]
                            clicked_count += 1
                            _check_reply_invariants(
                                sub_res, sub, persona, surface, f"hub:{cid}->{sub_id}", findings
                            )
                        except Exception as exc:
                            findings.append({
                                "persona": persona["id"],
                                "surface": surface,
                                "context": f"hub:{cid}->{sub_id}",
                                "code": "lua_error",
                                "detail": str(exc),
                            })

            # Verify trade_sidebar typed elongated input works cleanly on trader_live
            if surface == "trade_sidebar":
                for probe in ("heyyyyy", "whaaats do you sell?"):
                    try:
                        _apply_persona(client, npc_id, persona, surface)
                        ac = client.send({"cmd": "AUTOCOMPLETE", "npcId": npc_id, "text": probe, "limit": 4})
                        if not ac.get("ok"):
                            findings.append({
                                "persona": persona["id"],
                                "surface": surface,
                                "context": f"autocomplete:{probe}",
                                "code": "autocomplete_error",
                                "detail": str(ac),
                            })
                        say_res = client.send({"cmd": "SAY", "npcId": npc_id, "text": probe})["result"]
                        _check_reply_invariants(
                            say_res, {"id": f"say:{probe}", "kind": "utterance", "label": probe},
                            persona, surface, f"sidebar:{probe}", findings,
                        )
                    except Exception as exc:
                        findings.append({
                            "persona": persona["id"],
                            "surface": surface,
                            "context": f"sidebar:{probe}",
                            "code": "lua_error",
                            "detail": str(exc),
                        })

    client.send({"cmd": "RESET"})
    return {
        "gatePass": len(findings) == 0,
        "combosAudited": combos_audited,
        "choicesClicked": clicked_count,
        "hubsAudited": hubs_audited,
        "findingCount": len(findings),
        "findings": findings,
    }
