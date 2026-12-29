-- Unit tests for TopicRegistry.ProjectShortcuts, RegisterShortcutProvider,
-- nested hubs (autoHideWhenEmpty / autoExitWhenEmpty), semanticKey dedup,
-- unified click-commit parity, and ConvoLifecycle opening/farewell resolution.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("topic_shortcuts_lifecycle", function()
    T.test("synthetic_mission_npc_provider_and_nested_hub_drop_in", function()
        T.addPackagePaths()
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")
        local OWNER = "TestMissionMod"
        TopicRegistry.UnregisterByOwner(OWNER)
        TopicRegistry.UnregisterShortcutProvider("do.mission_npc")

        TopicRegistry.Register({
            id = "mission.hub_open",
            owner = OWNER,
            topic = "mission_hub",
            tags = { "mission_giver" },
            surfaces = { "root" },
            opensHub = "mission_contracts",
            band = "action",
            salience = 80,
            choice = { id = "mission_hub", label = "About the job...", order = 10, variant = "primary" },
            handler = function() return "What do you want to know?" end,
        })
        TopicRegistry.Register({
            id = "mission.farewell",
            owner = OWNER,
            topic = "farewell",
            band = "farewell",
            choice = { id = "farewell", label = "See you around.", order = 1, isFarewell = true, variant = "quiet" },
            handler = function() return "Watch your back." end,
        })
        TopicRegistry.RegisterShortcutProvider("do.mission_npc", {
            owner = OWNER,
            priority = 90,
            parentHub = "mission_contracts",
            matches = function(ctx) return ctx.hasMission == true end,
            collect = function()
                return {
                    {
                        id = "mission.accept_supply",
                        label = "I'll run the supply drop.",
                        utterance = "I'll run the supply drop.",
                        band = "urgent",
                        salience = 95,
                        variant = "success",
                        semanticKey = "MISSION:SUPPLY_DROP",
                    },
                }
            end,
        })

        -- Root with active mission shows hub opener and pins farewell strictly last.
        local rootRows, rootMeta = TopicRegistry.ProjectShortcuts({ tags = { "mission_giver" }, hasMission = true }, { surface = "root", owners = { OWNER } })
        T.equal(rootMeta.autoExited, false)
        T.equal(#rootRows, 2)
        T.equal(rootRows[1].id, "mission_hub")
        T.equal(rootRows[2].isFarewell, true)

        -- Inline flattens hub wrapper and shows actionable mission row + farewell.
        local inlineRows = TopicRegistry.ProjectShortcuts({ tags = { "mission_giver" }, hasMission = true }, { surface = "inline", owners = { OWNER } })
        T.equal(inlineRows[1].id, "mission.accept_supply")
        T.equal(inlineRows[#inlineRows].isFarewell, true)

        -- Empty hub hides parent button AND auto-exits when currently inside.
        local emptyRoot, emptyMeta = TopicRegistry.ProjectShortcuts({ tags = { "mission_giver" }, hasMission = false }, { surface = "root", activeHub = "mission_contracts", owners = { OWNER } })
        T.equal(emptyMeta.autoExited, true)
        T.equal(emptyMeta.hubEmpty, true)
        T.equal(#emptyRoot, 1)
        T.equal(emptyRoot[1].isFarewell, true)

        -- Manual Resolve still works even when the hub button is hidden.
        local resolved = TopicRegistry.Resolve({ topic = "mission_hub" }, { owner = OWNER })
        T.truthy(resolved ~= nil and resolved.id == "mission.hub_open")

        TopicRegistry.UnregisterShortcutProvider("do.mission_npc")
        TopicRegistry.UnregisterByOwner(OWNER)
    end)

    T.test("semantic_key_dedup_keeps_highest_salience_across_sources", function()
        T.addPackagePaths()
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")
        local OWNER = "TestDedup"
        TopicRegistry.UnregisterByOwner(OWNER)
        TopicRegistry.UnregisterShortcutProvider("test.dedup_prov")

        TopicRegistry.Register({
            id = "dedup.ask_name_static",
            owner = OWNER,
            topic = "ask_name",
            semanticKey = "ASK:NAME",
            band = "identity",
            salience = 40,
            choice = { id = "ask_name_low", label = "Who are you?", order = 20, variant = "primary" },
            handler = function() return "Nobody special." end,
        })
        TopicRegistry.RegisterShortcutProvider("test.dedup_prov", {
            owner = OWNER,
            priority = 70,
            collect = function()
                return {
                    {
                        id = "ask_name_high",
                        label = "What's your name?",
                        semanticKey = "ASK:NAME",
                        band = "identity",
                        salience = 90,
                        variant = "primary",
                    },
                }
            end,
        })

        local rows = TopicRegistry.ProjectShortcuts({}, { surface = "root", owners = { OWNER } })
        T.equal(#rows, 1)
        T.equal(rows[1].id, "ask_name_high")

        TopicRegistry.UnregisterShortcutProvider("test.dedup_prov")
        TopicRegistry.UnregisterByOwner(OWNER)
    end)

    T.test("shortcut_click_commits_through_working_memory", function()
        T.addPackagePaths()
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")
        local WM = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
        local OWNER = "TestCommit"
        TopicRegistry.UnregisterByOwner(OWNER)

        TopicRegistry.Register({
            id = "commit.check_in",
            owner = OWNER,
            topic = "status_check",
            intent = "QUESTION",
            speechAct = "ASK_STATUS",
            choice = { id = "check_in", label = "How you holding up?", utterance = "How are you holding up?", variant = "primary" },
            handler = function() return "Hanging in there." end,
        })

        local wm = WM.New()
        local ctx = { workingMemory = wm }
        local rows = TopicRegistry.ProjectShortcuts(ctx, { surface = "root", owners = { OWNER } })
        T.equal(#rows, 1)
        local res = rows[1].response()
        T.equal(res.text, "Hanging in there.")
        T.equal(wm.lastTopic, "status_check")

        TopicRegistry.UnregisterByOwner(OWNER)
    end)

    T.test("convo_lifecycle_opening_and_farewell_visit_gap", function()
        T.addPackagePaths()
        local Lifecycle = require("PsychopatzCore/ConvoEngine/ConvoLifecycle")
        local RepeatHistory = require("PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
        RepeatHistory.Reset()

        local actor = { actorId = "npc_life_1", id = "npc_life_1" }
        local wm = { activeQUD = { kind = "YES_NO", ttlTurns = 2 } }
        local ctx = {
            characterUUID = "player_life_1",
            actorID = "npc_life_1",
            worldAgeHours = 100,
            skipConvoHooks = true,
            workingMemory = wm,
        }

        local open1 = Lifecycle.ResolveOpening(actor, ctx)
        T.equal(open1.source, "standard")

        local bye1 = Lifecycle.ResolveFarewell(actor, ctx)
        T.equal(bye1.suppressed, false)
        T.equal(bye1.visitRecorded, true)
        T.equal(wm.activeQUD, nil)

        -- Double farewell is suppressed on the same session.
        local bye2 = Lifecycle.ResolveFarewell(actor, ctx)
        T.equal(bye2.suppressed, true)

        -- Quick resume (< 2h).
        local openQuick = Lifecycle.ResolveOpening(actor, {
            characterUUID = "player_life_1",
            actorID = "npc_life_1",
            worldAgeHours = 100.5,
            skipConvoHooks = true,
        })
        T.equal(openQuick.source, "quick_resume")

        -- Reunion (>= 72h).
        local openReunion = Lifecycle.ResolveOpening(actor, {
            characterUUID = "player_life_1",
            actorID = "npc_life_1",
            worldAgeHours = 200,
            skipConvoHooks = true,
        })
        T.equal(openReunion.source, "reunion")

        RepeatHistory.Reset()
    end)

    T.test("audit_shortcuts_flags_invalid_palette_and_duplicate_semantic_key", function()
        T.addPackagePaths()
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")
        local OWNER = "TestAuditBad"
        TopicRegistry.UnregisterByOwner(OWNER)

        TopicRegistry.Register({
            id = "bad.one",
            owner = OWNER,
            semanticKey = "DUP:KEY",
            choice = { id = "b1", label = "Ask about weather", variant = "neon_pink" },
        })
        TopicRegistry.Register({
            id = "bad.two",
            owner = OWNER,
            semanticKey = "DUP:KEY",
            choice = { id = "b2", label = "Check weather", variant = "primary" },
        })
        local aud = TopicRegistry.AuditShortcuts()
        T.equal(aud.ok, false)
        T.truthy(aud.errorCount >= 2)
        T.truthy(aud.warningCount >= 1)

        TopicRegistry.UnregisterByOwner(OWNER)
    end)
end)

T.finish("topic_shortcuts_lifecycle")
