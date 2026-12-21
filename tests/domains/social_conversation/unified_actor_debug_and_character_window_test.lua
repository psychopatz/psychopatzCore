-- Focused tests for C1-C3: Core Actor Debug Server/Client, CharacterWindow
-- shell + disclaimer tabs, Relationship Inspector, and Actor Monitor.
-- Kahlua2-safe Lua 5.1.

local T = dofile("../psychopatzCore/tools/test_kernel/lua/kernel.lua")

T.suite("social_conversation.unified_actor_debug_and_character_window", function()
    T.test("actor_debug_server_client_and_diary_ring", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "server" },
        })
        isClient = function() return false end
        isServer = function() return true end
        isDebugEnabled = function() return true end
        getGameTime = function() return { getWorldAgeHours = function() return 10 end } end
        getSpecificPlayer = function() return { getUsername = function() return "Psycho" end, getAccessLevel = function() return "admin" end } end
        getPlayer = getSpecificPlayer
        require("PsychopatzCore/Debug/PsychopatzDebug")
        Events = Events or {}
        Events.OnTick = Events.OnTick or { Add = function() end, Remove = function() end }
        Events.OnClientCommand = Events.OnClientCommand or { Add = function() end, Remove = function() end }
        Events.OnServerCommand = Events.OnServerCommand or { Add = function() end, Remove = function() end }

        -- Route via real PC_Transport -> engine sendServerCommand boundary (no first-party mocks)
        local SocialClient, SocialServer, DebugServer, DebugClient
        sendServerCommand = function(_, _, command, payload)
            if command == DebugClient.COMMAND_ROSTER_RES then
                DebugClient.ApplyRosterResult(payload)
            elseif command == DebugClient.COMMAND_REL_RES then
                DebugClient.ApplyRelationshipResult(payload)
            elseif command == SocialClient.COMMAND_SOCIAL_RESULT then
                SocialClient.ApplyResult(payload)
            end
        end
        sendClientCommand = function() end
        SocialClient = require("PsychopatzCore/Actors/PsychopatzActorSocialClient")
        SocialServer = require("PsychopatzCore/Actors/PsychopatzActorSocialServer")
        DebugServer = require("PsychopatzCore/Actors/PsychopatzActorDebugServer")
        DebugClient = require("PsychopatzCore/Actors/PsychopatzActorDebugClient")

        -- Trigger a social act to seed fallback actor + diary entry
        SocialServer.FallbackSocial = {}
        local okAct = SocialClient.SubmitSocialAct("actor:hattie", "INSULT", { mode = "radio" })
        T.truthy(okAct, "social act dispatches cleanly via SP authority")

        -- Check diary ring cap (max 32)
        for i = 1, 35 do
            SocialClient.ApplyResult({
                actorID = "actor:ring", actID = "THANK", accepted = true,
                approval = i, respect = 0, familiarity = 1, hostilityCount = 0,
            })
        end
        T.equal(#SocialClient.GetDiary("actor:ring"), SocialClient.MAX_DIARY_ENTRIES,
            "social diary ring buffer bounded to 32 entries")

        -- Roster & relationship snapshot round-trip
        local okRoster = DebugClient.RequestRoster()
        T.truthy(okRoster, "RequestRoster succeeds")
        local roster = DebugClient.GetRoster()
        local foundHattie = false
        for i = 1, #roster do
            if roster[i].id == "actor:hattie" then foundHattie = true break end
        end
        T.truthy(foundHattie, "roster includes actor:hattie")

        local okRel = DebugClient.RequestRelationship("actor:hattie")
        T.truthy(okRel, "RequestRelationship succeeds")
        local snap = DebugClient.GetRelationship("actor:hattie")
        T.truthy(snap and snap.relationship, "relationship snapshot cached on client")
        T.truthy(snap.relationship.hostilityCount >= 1, "hostilityCount reflected after INSULT")

        -- Mutate via set_values + reset_edge
        DebugClient.MutateRelationship("actor:hattie", "set_values", { approval = 40, respect = 30 })
        snap = DebugClient.GetRelationship("actor:hattie")
        T.equal(snap.relationship.approval, 40, "set_values updates approval")
        T.equal(snap.relationship.state, "friend", "state promoted to friend at +40")

        DebugClient.MutateRelationship("actor:hattie", "reset_edge", {})
        snap = DebugClient.GetRelationship("actor:hattie")
        T.equal(snap.relationship.approval, 0, "reset_edge clears approval back to 0")

        -- Provider snapshot rows plug in without Core edits
        DebugServer.RegisterSnapshotProvider("test.dt", function()
            return { { label = "Price Modifier", value = "1.25x" } }
        end)
        DebugClient.RequestRelationship("actor:hattie")
        snap = DebugClient.GetRelationship("actor:hattie")
        T.equal(snap.providerRows[1].label, "Price Modifier", "provider snapshot row attached")
        DebugServer._snapshotProviders["test.dt"] = nil
    end)

    T.test("character_window_disclaimer_tabs_and_override", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local CW = require("PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow")
        local tabs = CW.GetTabs()
        T.equal(#tabs, 7, "Core ships 3 active tabs + 4 PH disclaimer stubs")
        T.equal(CW.GetTab("Skills").isPlaceholder, true, "Skills defaults to PH disclaimer stub")
        T.equal(CW.GetTab("Health").isPlaceholder, true, "Health defaults to PH disclaimer stub")
        T.equal(CW.GetTab("Protection").isPlaceholder, true, "Protection defaults to PH disclaimer stub")
        T.equal(CW.GetTab("Temperature").isPlaceholder, true, "Temperature defaults to PH disclaimer stub")

        -- Disclaimer renders cleanly without throwing
        local drawn = {}
        local fakeView = {
            width = 500, height = 400,
            drawText = function(_, text) drawn[#drawn + 1] = text end,
            drawRect = function() end,
            drawRectBorder = function() end,
        }
        CW.RenderDisclaimer(CW.GetTab("Health"), fakeView, {}, nil, 12)
        local joined = table.concat(drawn, " | ")
        T.contains(joined, "PROJECT HOOMANS", "disclaimer mentions Project Hoomans requirement")

        -- PH overrides a placeholder tab seamlessly via RegisterTab
        CW.RegisterTab({
            id = "Skills", label = "Skills", order = 40,
            render = function() return 100 end,
        })
        T.falsy(CW.GetTab("Skills").isPlaceholder, "RegisterTab replaces Skills stub cleanly")
        -- Restore default stub
        CW._tabs["Skills"] = nil
        CW.RegisterCoreTabs()
    end)

    T.test("relationship_debug_rows_and_actor_monitor_filters", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local RUI = require("PsychopatzCore/UI/Relationships/PsychopatzRelationshipDebugWindow")
        local MUI = require("PsychopatzCore/UI/ActorMonitor/PsychopatzActorMonitorWindow")

        RUI.RegisterSection("dt.economy", "Trading", 50, function()
            return { { label = "Journey", value = "rendezvous" } }
        end)
        local rows = RUI.BuildRows({
            authorized = true,
            actorID = "actor:hattie",
            actorName = "Hattie",
            targetKey = "player:Psycho",
            relationship = { approval = -20, respect = -5, familiarity = 10, state = "enemy", hostilityCount = 2 },
            morale = -10,
            recentEventCount = 3,
            providerRows = { { label = "Price Mod", value = "1.25x" } },
        })
        local flat = {}
        for i = 1, #rows do flat[#flat + 1] = rows[i].label .. "=" .. rows[i].value end
        local joined = table.concat(flat, " | ")
        T.contains(joined, "Approval=-20.0", "relationship approval formatted")
        T.contains(joined, "Hostility Count=2", "hostility count included")
        T.contains(joined, "Price Mod=1.25x", "provider row included")
        T.contains(joined, "Journey=rendezvous", "registered section row included")
        RUI._sections["dt.economy"] = nil

        local roster = {
            { id = "a1", presenceState = "live", approval = 10 },
            { id = "a2", presenceState = "abstract", approval = -20 },
            { id = "a3", presenceState = "abstract", approval = 0 },
        }
        T.equal(#MUI.FilterRows(roster, "All"), 3, "All filter returns every actor")
        T.equal(#MUI.FilterRows(roster, "Live"), 1, "Live filter returns live actors")
        T.equal(#MUI.FilterRows(roster, "Abstract"), 2, "Abstract filter returns abstract actors")
        T.equal(#MUI.FilterRows(roster, "Hostile"), 1, "Hostile filter returns actors <= -10 approval")
    end)
end)

return T.finish("social_conversation.unified_actor_debug_and_character_window")
