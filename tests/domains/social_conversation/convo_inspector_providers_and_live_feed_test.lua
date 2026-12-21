-- Real-runtime verification for PsychopatzCore.ConvoInspector:
--   1. Multi-mod provider registration (ProjectHoomans + standalone DynamicTrading) and filtering.
--   2. Zero allocations when Capture is OFF.
--   3. Live SocialFlavorClient delivery & drop capture into LIVE FEED when Capture is ON.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_inspector_providers_and_live_feed", function()
    T.test("provider_registration_filtering_and_zero_cost_off_live_feed_on", function()
        T.addPackagePaths()
        local clockMs = 50000
        getTimeInMillis = function() return clockMs end
        getTimestampMs = function() return clockMs end

        package.loaded["PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"] = nil
        package.loaded["PsychopatzCore/Conversation/PsychopatzConvoInspector"] = nil

        local FlavorClient = require("PsychopatzCore/Conversation/PsychopatzSocialFlavorClient")
        local Inspector = require("PsychopatzCore/Conversation/PsychopatzConvoInspector")
        FlavorClient.Reset()
        Inspector.ResetForTests()

        local captureToggles = {}
        Inspector.RegisterProvider("ProjectHoomans", {
            label = "Project Hoomans",
            order = 10,
            listDialogues = function(needle)
                if needle ~= "" and not string.find("semantic.banter.group", needle, 1, true) then return {} end
                return { { id = "semantic.banter.group", variantCount = 12, hits = 2, variants = { { id = "v1", text = "Quiet streets." } } } }
            end,
            getBrainSnapshot = function()
                return {
                    settingsRows = { { label = "Sandbox Chatter Density", value = "lively (3)" } },
                    nearbyActors = { { id = "npc_1", name = "Kristi Duckett", factionName = "Copper Exchange", job = "RoamArea", lastSpokeAgoMs = 4000, blocker = "Ready" } },
                }
            end,
            setCaptureEnabled = function(on) captureToggles.pnc = on end,
        })
        Inspector.RegisterProvider("DynamicTrading", {
            label = "Dynamic Trading",
            order = 20,
            listDialogues = function(needle)
                if needle ~= "" and not string.find("trader.small_talk", needle, 1, true) then return {} end
                return { { id = "trader.small_talk", variantCount = 6, hits = 0, variants = { { id = "t1", text = "Got canned goods?" } } } }
            end,
            getBrainSnapshot = function()
                return {
                    settingsRows = { { label = "Dynamic Trading Mode", value = "Standalone / Abstract" } },
                    nearbyActors = { { id = "trader_1", name = "Hollis", factionName = "Caravan", job = "Trader", lastSpokeAgoMs = -1, blocker = "Ready" } },
                }
            end,
            setCaptureEnabled = function(on) captureToggles.dt = on end,
        })

        -- Multi-mod dialogue aggregation and filtering
        local allDialogues = Inspector.ListDialogues("ALL", "")
        assert(#allDialogues == 2, "Expected dialogues from both ProjectHoomans and DynamicTrading")
        local dtOnly = Inspector.ListDialogues("DynamicTrading", "")
        assert(#dtOnly == 1 and dtOnly[1].id == "trader.small_talk", "Provider filter must isolate DynamicTrading")

        -- Brain snapshot preserves human faction names
        local brain = Inspector.GetBrainSnapshot("ALL")
        assert(#brain.nearbyActors == 2, "Brain snapshot must combine nearby NPCs and traders")
        assert(brain.nearbyActors[1].factionName == "Copper Exchange", "Must display human faction name")
        assert(brain.nearbyActors[2].factionName == "Caravan", "Must display trader faction/archetype name")

        -- Capture OFF: zero allocations even when SocialFlavorClient delivers/drops
        assert(Inspector.IsCaptureEnabled() == false, "Capture must default to OFF")
        FlavorClient.SetAmbientEnabled(false)
        FlavorClient.Enqueue({ eventID = "off_drop_1", speakerID = "npc_1", text = "Ignored", priority = 25, lane = "beat" })
        local allocOff = Inspector.GetAllocatedState()
        assert(allocOff.hasClientFeed == false, "Capture OFF must allocate zero feed tables")

        -- Capture ON: toggles providers and records client drops + deliveries into LIVE FEED
        Inspector.SetCaptureEnabled(true)
        assert(captureToggles.pnc == true and captureToggles.dt == true, "Capture ON must notify all providers")
        local okDrop, dropReason = FlavorClient.Enqueue({ eventID = "on_drop_1", speakerID = "npc_1", text = "Silenced", priority = 25, lane = "beat" })
        assert(okDrop == false and dropReason == "ambient_silenced", "Silenced ambient beat should drop")

        FlavorClient.SetAmbientEnabled(true)
        local okEnq = FlavorClient.Enqueue({ eventID = "on_ok_1", speakerID = "npc_1", text = "Road looks clear.", priority = 40, lane = "beat" })
        assert(okEnq == true, "Enabled beat should enqueue")
        FlavorClient.Pump(clockMs)

        local feed = Inspector.GetLiveFeed("ALL", 20)
        assert(#feed >= 2, "Live feed must capture both client drop and spoken line, got " .. tostring(#feed))
        local sawSpoke, sawDrop = false, false
        for i = 1, #feed do
            if feed[i].status == "SPOKE" and feed[i].text == "Road looks clear." then sawSpoke = true end
            if feed[i].status == "CLIENT_DROP" and feed[i].reason == "ambient_silenced" then sawDrop = true end
        end
        assert(sawSpoke and sawDrop, "Live feed must record both SPOKE and CLIENT_DROP entries")

        -- Capture OFF + Clear resets cleanly
        Inspector.SetCaptureEnabled(false)
        Inspector.ClearCapture()
        assert(Inspector.GetAllocatedState().hasClientFeed == false, "ClearCapture must release feed buffer")

        -- On-demand active conversation host diagnostics via real Conversation.RegisterActiveHost
        local basePanel = { derive = function(self, name) local c = { _name = name }; setmetatable(c, { __index = self }); return c end }
        ISPanel = ISPanel or basePanel
        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        for _, m in ipairs({ "ISButton", "ISTextEntryBox", "ISCollapsableWindow", "ISUIElement",
            "ISScrollingListBox", "ISComboBox", "ISTickBox", "ISToolTip", "ISModalDialog",
            "ISLabel", "ISSliderPanel", "ISRichTextPanel", "ISPanelJoypad", "ISTabPanel",
            "ISResizeWidget", "ISImage", "ISProgressBar", "ISUI3DModel" }) do
            package.preload["ISUI/" .. m] = function()
                _G[m] = _G[m] or ISPanel:derive(m)
                return _G[m]
            end
        end
        package.preload["ISUI/ISResizeableButton"] = function()
            ISResizableButton = ISResizableButton or ISPanel:derive("ISResizableButton")
            ISResizeableButton = ISResizableButton
            return ISResizableButton
        end
        require("PsychopatzCore/UI/Conversation/PsychopatzConversationHost")
        local fakeHost = {
            closed = false,
            getDiagnostics = function()
                return {
                    surface = "inline_radio",
                    medium = "radio",
                    isRemote = true,
                    npcID = "actor:hattie",
                    knowledgeRevision = 2,
                    busy = false,
                    activeChoiceIDs = { "about_you", "summon_trader" },
                }
            end,
        }
        PsychopatzCore.Conversation.RegisterActiveHost(fakeHost)
        local hosts = Inspector.GetActiveConversationHosts()
        assert(#hosts == 1 and hosts[1].surface == "inline_radio" and hosts[1].medium == "radio",
            "Inspector must surface active host diagnostics on demand")
        local brainWithHost = Inspector.GetBrainSnapshot("ALL")
        local sawHostRow = false
        for i = 1, #(brainWithHost.settingsRows or {}) do
            local row = brainWithHost.settingsRows[i]
            if string.find(tostring(row.label or ""), "Active Host", 1, true) then
                sawHostRow = true
            end
        end
        assert(sawHostRow == true, "Brain snapshot must include active host diagnostic row")
        PsychopatzCore.Conversation.UnregisterActiveHost(fakeHost)
    end)
end)

return T.finish("convo_inspector_providers_and_live_feed")
