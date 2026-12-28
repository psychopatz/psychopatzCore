local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function installMinimalUIStubs(nowBox, spokenLines, opts)
    opts = type(opts) == "table" and opts or {}
    getCore = function()
        return {
            getScreenWidth = function() return 1280 end,
            getScreenHeight = function() return 720 end,
            getOptionUIFont = function() return nil end,
        }
    end
    getTimeInMillis = function() return nowBox.t end
    getTimestampMs = getTimeInMillis
    getGameTime = function()
        return { getWorldAgeHours = function() return 48.5 end }
    end
    local playerObj = {
        getUsername = function() return "Psycho" end,
        getOnlineID = function() return 0 end,
        isLocalPlayer = function() return not isServer() end,
        Say = function(_, text)
            if spokenLines then spokenLines[#spokenLines + 1] = tostring(text or "") end
        end,
    }
    getSpecificPlayer = function() return playerObj end
    getPlayer = getSpecificPlayer
    getNumActivePlayers = function() return 1 end
    getOnlinePlayers = function()
        return {
            size = function() return 1 end,
            get = function() return playerObj end,
        }
    end

    local serverCmdHandlers = {}
    Events = {
        OnServerCommand = { Add = function(fn) serverCmdHandlers[#serverCmdHandlers + 1] = fn end, Remove = function() end },
        OnClientCommand = { Add = function() end, Remove = function() end },
        OnResetLua = { Add = function() end, Remove = function() end },
    }
    if opts.withOnTick == true then
        Events.OnTick = { Add = function() end, Remove = function() end }
    end

    local mpSent = {}
    sendServerCommand = function(player, modId, cmd, args)
        mpSent[#mpSent + 1] = { player = player, mod = modId, command = cmd, payload = args }
    end
    triggerEvent = function(evName, modId, cmd, args)
        if evName == "OnServerCommand" then
            for i = 1, #serverCmdHandlers do
                serverCmdHandlers[i](modId, cmd, args)
            end
        end
    end

    UIFont = UIFont or { Small = "Small", Medium = "Medium" }
    ISPanel = ISPanel or {}
    function ISPanel:derive(name)
        local cls = { _name = name }
        setmetatable(cls, { __index = self })
        return cls
    end
    function ISPanel:new(x, y, w, h)
        local o = { x = x, y = y, width = w, height = h, children = {} }
        setmetatable(o, { __index = self })
        return o
    end
    function ISPanel:initialise() end
    function ISPanel:instantiate() end
    function ISPanel:addToUIManager() end
    function ISPanel:removeFromUIManager() end
    function ISPanel:setVisible(v) self._visible = v end
    function ISPanel:setX(v) self.x = v end
    function ISPanel:setY(v) self.y = v end
    function ISPanel:setWidth(v) self.width = v end
    function ISPanel:setHeight(v) self.height = v end
    function ISPanel:getX() return self.x end
    function ISPanel:getY() return self.y end
    function ISPanel:getWidth() return self.width end
    function ISPanel:getHeight() return self.height end
    function ISPanel:setAlwaysOnTop() end
    function ISPanel:bringToTop() end
    function ISPanel:addChild(c) self.children[#self.children + 1] = c end
    function ISPanel:update() end
    function ISPanel:prerender() end
    function ISPanel:drawRect() end
    function ISPanel:drawRectBorder() end
    function ISPanel:drawText() end
    function ISPanel:drawTextRight() end
    function ISPanel:drawTextCentre() end
    function ISPanel:onKeyRelease() return false end

    package.preload["ISUI/ISPanel"] = function() return ISPanel end
    package.preload["ISUI/ISButton"] = function() ISButton = ISButton or ISPanel:derive("ISButton"); return ISButton end
    package.preload["ISUI/ISTextEntryBox"] = function()
        ISTextEntryBox = ISTextEntryBox or ISPanel:derive("ISTextEntryBox")
        function ISTextEntryBox:setMaxLines(n) self._maxLines = n end
        function ISTextEntryBox:setMultipleLine(v) self._multi = v end
        function ISTextEntryBox:setText(v) self._text = v end
        function ISTextEntryBox:getText() return self._text or "" end
        function ISTextEntryBox:getInternalText() return self._text or "" end
        return ISTextEntryBox
    end
    package.preload["ISUI/ISCollapsableWindow"] = function() ISCollapsableWindow = ISCollapsableWindow or ISPanel:derive("ISCollapsableWindow"); return ISCollapsableWindow end
    package.preload["ISUI/ISUIElement"] = function() ISUIElement = ISUIElement or ISPanel:derive("ISUIElement"); return ISUIElement end
    package.preload["ISUI/ISScrollingListBox"] = function() ISScrollingListBox = ISScrollingListBox or ISPanel:derive("ISScrollingListBox"); return ISScrollingListBox end
    package.preload["ISUI/ISComboBox"] = function() ISComboBox = ISComboBox or ISPanel:derive("ISComboBox"); return ISComboBox end
    package.preload["ISUI/ISTickBox"] = function() ISTickBox = ISTickBox or ISPanel:derive("ISTickBox"); return ISTickBox end
    package.preload["ISUI/ISToolTip"] = function() ISToolTip = ISToolTip or ISPanel:derive("ISToolTip"); return ISToolTip end
    package.preload["ISUI/ISModalDialog"] = function() ISModalDialog = ISModalDialog or ISPanel:derive("ISModalDialog"); return ISModalDialog end
    package.preload["ISUI/ISLabel"] = function() ISLabel = ISLabel or ISPanel:derive("ISLabel"); return ISLabel end
    package.preload["ISUI/ISImage"] = function() ISImage = ISImage or ISPanel:derive("ISImage"); return ISImage end
    package.preload["ISUI/ISUI3DModel"] = function() ISUI3DModel = ISUI3DModel or ISPanel:derive("ISUI3DModel"); return ISUI3DModel end
    package.preload["ISUI/ISSliderPanel"] = function() ISSliderPanel = ISSliderPanel or ISPanel:derive("ISSliderPanel"); return ISSliderPanel end
    package.preload["ISUI/ISRichTextPanel"] = function() ISRichTextPanel = ISRichTextPanel or ISPanel:derive("ISRichTextPanel"); return ISRichTextPanel end
    package.preload["ISUI/ISPanelJoypad"] = function() ISPanelJoypad = ISPanelJoypad or ISPanel:derive("ISPanelJoypad"); return ISPanelJoypad end
    package.preload["ISUI/ISTabPanel"] = function() ISTabPanel = ISTabPanel or ISPanel:derive("ISTabPanel"); return ISTabPanel end
    package.preload["ISUI/ISResizeableButton"] = function()
        ISResizableButton = ISResizableButton or ISPanel:derive("ISResizableButton")
        ISResizeableButton = ISResizableButton
        return ISResizableButton
    end
    package.preload["ISUI/ISResizeWidget"] = function() ISResizeWidget = ISResizeWidget or ISPanel:derive("ISResizeWidget"); return ISResizeWidget end

    return {
        player = playerObj,
        mpSent = mpSent,
    }
end

T.suite("social_conversation.unified_social_projections_and_multi_actor_convo", function()
    T.test("core_social_projections_snapshot_and_character_window_tabs_sp_and_mp", function()
        T.addPackagePaths()
        local nowBox = { t = 10000 }
        isServer = function() return false end
        isClient = function() return false end
        local env = installMinimalUIStubs(nowBox, nil, { withOnTick = false })

        -- Reload real transport + social server/client against fresh SP Events boundary
        package.loaded["PsychopatzCore/Runtime/PC_RuntimeRole"] = nil
        package.loaded["PsychopatzCore/Runtime/PC_Players"] = nil
        package.loaded["PsychopatzCore/Runtime/PC_Transport"] = nil
        package.loaded["PsychopatzCore/Actors/PsychopatzActorSocialServer"] = nil
        package.loaded["PsychopatzCore/Actors/PsychopatzActorSocialClient"] = nil
        if PsychopatzCore and PsychopatzCore.ActorSocialClient then
            PsychopatzCore.ActorSocialClient._serverHook = nil
            local stMap = PsychopatzCore.ActorSocialClient.State
            if type(stMap) == "table" then for k in pairs(stMap) do stMap[k] = nil end end
            local dMap = PsychopatzCore.ActorSocialClient.Diary
            if type(dMap) == "table" then for k in pairs(dMap) do dMap[k] = nil end end
        end

        local Projections = require "PsychopatzCore/Actors/PsychopatzSocialProjections"
        local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
        local Server = require "PsychopatzCore/Actors/PsychopatzActorSocialServer"
        local Client = require "PsychopatzCore/Actors/PsychopatzActorSocialClient"
        local CW = require "PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow"

        T.equal(Projections.HumanizeMemoryType("saved_from_incapacitation"), "Saved from incapacitation", "humanizes canonical memory label")
        T.equal(Projections.HumanizeMemoryType("social_gift"), "Exchanged a gift", "humanizes Core gift memory label")

        SocialBonds.RegisterKind("sister", {
            class = "family",
            badge = "SISTER",
            reciprocal = { male = "brother", female = "sister" },
            immutable = true,
            allowRomance = false,
        })

        local socialState = {
            revision = 4,
            relationships = {
                ["player:online_0"] = {
                    approval = 32,
                    respect = 24,
                    familiarity = 50,
                    state = "friend",
                    bond = { class = "friend", kind = "friend", source = "road_trust" },
                    memories = {
                        { id = "m1", type = "shared_road_news", approvalEffect = 4, respectEffect = 2, createdAt = 12, sourceMode = "direct" },
                        { id = "m2", type = "saved_from_incapacitation", approvalEffect = 15, respectEffect = 12, createdAt = 24, retentionClass = "ANCHOR", permanent = true },
                    },
                    revision = 3,
                },
                ["npc:carroll_1"] = {
                    approval = 45,
                    respect = 30,
                    familiarity = 80,
                    state = "friend",
                    historicalLabel = "Carroll",
                    bond = { class = "family", kind = "sister" },
                },
                ["actor:guard_2"] = {
                    approval = 10,
                    respect = 15,
                    familiarity = 22,
                    state = "neutral",
                    historicalLabel = "Arturo",
                },
            },
        }

        local projectedMems = Projections.ProjectMemories(socialState.relationships["player:online_0"].memories)
        T.equal(#projectedMems, 2, "projects both memories newest-first")
        T.equal(projectedMems[1].label, "Saved from incapacitation", "newest anchor memory comes first")
        T.equal(projectedMems[1].permanent, true, "anchor retention projects as permanent")

        local circle = Projections.ProjectSocialCircle(socialState, "player:online_0", {
            resolveActor = function(otherID)
                if otherID == "carroll_1" then return { name = "Carroll", deceased = false } end
                return nil
            end,
        })
        T.equal(#circle, 2, "projects both npc: and actor: social circle entries")
        T.equal(circle[1].name, "Carroll", "bonded family member ranks first")
        T.equal(circle[1].bondBadge, "SISTER", "formats canonical bond badge")
        T.equal(circle[2].name, "Arturo", "falls back to historicalLabel when actor is not in live resolver")

        -- Real SP loopback via PC_Transport -> triggerEvent("OnServerCommand") -> ActorSocialClient
        Server.FallbackSocial["trader_ora"] = socialState
        local okSnap = Client.RequestSnapshot("trader_ora")
        T.equal(okSnap, true, "SP loopback snapshot request succeeds")
        local cached = Client.GetState("trader_ora")
        T.truthy(cached ~= nil, "ActorSocialClient caches snapshot state over real PC_Transport loopback")
        T.equal(#(cached.memories or {}), 2, "snapshot populates projected memories")
        T.equal(#(cached.socialCircle or {}), 2, "snapshot populates projected social circle")
        T.equal(cached.bond and cached.bond.class, "friend", "snapshot populates established bond")
        T.equal(#Client.GetDiary("trader_ora"), 0, "snapshot does not pollute player interaction diary")

        -- Real Dedicated MP wire path via PC_Transport -> sendServerCommand
        isServer = function() return true end
        isClient = function() return false end
        local remotePlayer = {
            getOnlineID = function() return 0 end,
            getUsername = function() return "RemotePat" end,
            isLocalPlayer = function() return false end,
        }
        local okMp = Server.HandleSocialSnapshot(remotePlayer, { requestID = "mp_snap_1", actorID = "trader_ora" })
        T.equal(okMp, true, "Dedicated MP HandleSocialSnapshot succeeds")
        T.equal(#env.mpSent, 1, "Dedicated MP emits exactly one snapshot packet over sendServerCommand")
        T.equal(env.mpSent[1].command, Server.COMMAND_SOCIAL_SNAPSHOT_RESULT, "uses snapshot result command")
        T.equal(#(env.mpSent[1].payload.memories or {}), 2, "MP packet carries projected memories")

        -- Fallback key resolution: SP player with getOnlineID() == -1 still resolves legacy player:local relationships
        Server.FallbackSocial["trader_legacy_key"] = {
            revision = 1,
            relationships = {
                ["player:local"] = {
                    approval = 22,
                    respect = 18,
                    familiarity = 35,
                    state = "neutral",
                    bond = { class = "friend", kind = "friend" },
                    memories = {
                        { id = "leg_1", type = "social_gift", approvalEffect = 6, respectEffect = 2, createdAt = 10 },
                    },
                    revision = 1,
                },
            },
        }
        local spPlayerNegId = {
            getOnlineID = function() return -1 end,
            getUsername = function() return "Bob" end,
            isLocalPlayer = function() return false end,
        }
        local okFallback, fbSnap = Server.HandleSocialSnapshot(spPlayerNegId, { requestID = "sp_fb_1", actorID = "trader_legacy_key" })
        T.equal(okFallback, true, "SP player with onlineID=-1 resolves snapshot cleanly")
        T.equal(fbSnap.exists, true, "falls back to existing player:local relationship instead of returning empty")
        T.equal(#(fbSnap.memories or {}), 1, "fallback snapshot preserves memories")

        -- Core CharacterWindow Interactions tab renders ESTABLISHED BOND, KEY MEMORIES, SOCIAL CIRCLE
        local drawnTexts = {}
        local mockView = {
            actorID = "trader_ora",
            width = 480,
            height = 420,
            drawRect = function() end,
            drawText = function(_, txt) drawnTexts[#drawnTexts + 1] = tostring(txt) end,
            drawTextRight = function(_, txt) drawnTexts[#drawnTexts + 1] = tostring(txt) end,
        }
        local tabDef = CW.GetTab("Interactions")
        T.truthy(tabDef and type(tabDef.render) == "function", "Core Interactions tab is registered")
        tabDef.render(mockView, { socialState = cached, diary = {} }, 12)
        local joined = table.concat(drawnTexts, "\n")
        T.truthy(string.find(joined, "ESTABLISHED BOND", 1, true), "Core Interactions renders ESTABLISHED BOND")
        T.truthy(string.find(joined, "KEY MEMORIES", 1, true), "Core Interactions renders KEY MEMORIES")
        T.truthy(string.find(joined, "Saved from incapacitation", 1, true), "Core Interactions renders memory label")
        T.truthy(string.find(joined, "SOCIAL CIRCLE", 1, true), "Core Interactions renders SOCIAL CIRCLE")
        T.truthy(string.find(joined, "Carroll", 1, true), "Core Interactions renders social circle member")
    end)

    T.test("multi_actor_host_mirroring_inline_attribution_and_input_multimode", function()
        T.addPackagePaths()
        local nowBox = { t = 20000 }
        local playerSpoken = {}
        isServer = function() return false end
        isClient = function() return false end
        installMinimalUIStubs(nowBox, playerSpoken, { withOnTick = true })

        local Host = require "PsychopatzCore/UI/Conversation/PsychopatzConversationHost"
        local Inline = require "PsychopatzCore/UI/Conversation/PsychopatzConversationInline"
        local ActorInput = require "PsychopatzCore/UI/Conversation/PsychopatzActorConversationInput"
        local Conversation = PsychopatzCore.Conversation

        local pulsed = {}
        local fakeStage = {
            pulseSpeech = function(_, actorID, text)
                pulsed[#pulsed + 1] = { actorID = actorID, text = text }
            end,
        }

        local spec = {
            npcID = "ora_1",
            npcName = "Ora",
            mode = "in_person",
            persistHistory = false,
            squadMembers = {
                { actorID = "ora_1", displayName = "Ora" },
                { actorID = "carroll_2", displayName = "Carroll" },
            },
            start = "start",
            nodes = { start = { choices = {} } },
        }

        local host = Host.New(spec, { surface = "full", skipLifecycle = true })
        host.squadStage = fakeStage
        T.equal(host:hasParticipant("ora_1"), true, "matches primary npcID")
        T.equal(host:hasParticipant("carroll_2"), true, "matches squadMember actorID")
        T.equal(host:hasParticipant("distant_99"), false, "rejects unrelated actorID")
        T.equal(Conversation.GetActiveHost("carroll_2"), host, "GetActiveHost resolves multi-actor participant")

        local okMirror, msg = host:mirrorAmbientLine("carroll_2", "Carroll", "House alarm! Move!", {
            eventID = "ev_alarm_1",
            skipInlineOverhead = true,
        })
        T.equal(okMirror, true, "mirrorAmbientLine appends nearby squadmate line")
        T.equal(msg.speakerName, "Carroll", "preserves mirroring speakerName")
        T.equal(#pulsed, 1, "pulses squadStage avatar for speaking squadmate")
        T.equal(pulsed[1].actorID, "carroll_2", "pulses exact squadmate actorID")

        local okDup, dupReason = host:mirrorAmbientLine("carroll_2", "Carroll", "House alarm! Move!", {
            eventID = "ev_alarm_1",
        })
        T.equal(okDup, false, "deduplicates repeated eventID")
        T.equal(dupReason, "duplicate_event", "returns duplicate_event reason")
        host:close("test_done")

        -- Inline chat preserves per-speaker attribution and skips player overhead echo for mirrored live beats
        local inlineOpened = Inline.Open({
            npcID = "ora_1",
            npcName = "Ora",
            mode = "in_person",
            persistHistory = false,
            groupActorIDs = { ora_1 = true, carroll_2 = true },
            start = "start",
            nodes = { start = { choices = {} } },
        })
        local active = Inline.GetActive()
        T.truthy(inlineOpened ~= nil and active and active.host, "Inline surface opens cleanly")
        local okInlineMirror = active.host:mirrorAmbientLine("carroll_2", "Carroll", "Eyes on the corners!", {
            eventID = "ev_inline_1",
            skipInlineOverhead = true,
        })
        T.equal(okInlineMirror, true, "mirrors companion beat into open Inline chat")
        T.equal(#active.transcript, 1, "appended to Inline transcript")
        T.equal(active.transcript[1].name, "Carroll", "Inline transcript preserves Carroll instead of overwriting with Ora")
        T.equal(#playerSpoken, 0, "skipInlineOverhead prevents player from echoing companion overhead line")
        Inline.Close("test_done")

        -- ActorInput forwards modeButtons / multiline and routes submitMulti with per-speaker metadata
        local multiCalls = 0
        local multiHost = Host.New({
            npcID = "ora_1",
            npcName = "Ora",
            mode = "in_person",
            persistHistory = false,
            multiline = true,
            maxInputLines = 4,
            initialMode = "single",
            modeButtons = {
                { id = "single", mode = "single", title = "SINGLE" },
                { id = "squad", mode = "squad", title = "SQUAD" },
            },
            start = "start",
            nodes = { start = { choices = {} } },
            actorConversation = {
                submitMulti = function(_, value)
                    multiCalls = multiCalls + 1
                    return true, {
                        actorID = "ora_1",
                        responses = {
                            { text = "Copy that: " .. value, speakerID = "ora_1", speakerName = "Ora" },
                            { text = "Right behind you.", speakerID = "carroll_2", speakerName = "Carroll" },
                        },
                    }
                end,
            },
        }, { surface = "full", skipLifecycle = true })

        local inputPart = ActorInput.CreatePart({ x = 0, y = 0, width = 320, height = 96 }, {
            owner = multiHost,
            spec = multiHost.spec,
        })
        T.truthy(inputPart ~= nil, "ActorInput.CreatePart constructs MsgInput")
        T.equal(inputPart.inputMode, "single", "forwards initialMode from spec")
        T.equal(inputPart.maxInputLines, 4, "forwards maxInputLines from spec")
        T.equal(inputPart.multiline, true, "forwards multiline flag from spec")

        local okSubmit = ActorInput.Submit(multiHost, "Everyone check mags")
        T.equal(okSubmit, true, "submitMulti succeeds")
        T.equal(multiCalls, 1, "invoked submitMulti once")
        T.equal(#multiHost.session.queue, 2, "queued staggered multi-speaker replies")
        T.equal(multiHost.session.queue[1].metadata.speakerName, "Ora", "first reply preserves Ora attribution")
        T.equal(multiHost.session.queue[2].metadata.speakerName, "Carroll", "second reply preserves Carroll attribution")
        multiHost:close("test_done")
    end)

    T.test("social_flavor_tickbus_ignores_pz_integer_tick_counter", function()
        T.addPackagePaths()
        local epochMs = 1797963640000
        getTimeInMillis = function() return epochMs end
        getTimestampMs = getTimeInMillis

        local onTickHandlers = {}
        Events = {
            OnTick = {
                Add = function(fn) onTickHandlers[#onTickHandlers + 1] = fn end,
                Remove = function(fn)
                    for i = #onTickHandlers, 1, -1 do
                        if onTickHandlers[i] == fn then table.remove(onTickHandlers, i) end
                    end
                end,
            },
            OnServerCommand = { Add = function() end },
        }

        package.loaded["PsychopatzCore/Events/PC_TickBus"] = nil
        package.loaded["PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"] = nil
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.TickBus = nil
        if PsychopatzCore.SocialFlavorClient then
            PsychopatzCore.SocialFlavorClient.TickRegistered = nil
        end

        local TickBusMod = require "PsychopatzCore/Events/PC_TickBus"
        local EventBus = require "PsychopatzCore/Events/PC_EventBus"
        local FlavorClient = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"
        FlavorClient.Reset()

        local delivered = {}
        EventBus.subscribe(FlavorClient.EVENT_DELIVERED, function(payload)
            delivered[#delivered + 1] = payload
        end, "tick_counter_regression_test")

        local function firePZTick(tickNumber)
            for i = 1, #onTickHandlers do
                onTickHandlers[i](tickNumber)
            end
        end

        -- Turn 1: enqueue first combat callout at real epoch ms, fire PZ OnTick(10)
        local ok1 = FlavorClient.Enqueue({
            eventID = "cbt_1",
            speakerID = "npc_ora",
            speakerName = "Ora",
            family = "combat_ally_warn",
            lane = "beat",
            priority = 62,
            text = "Too many on me! Get 'em off!",
            cooldowns = { ambientMs = 700, familyMs = 2500, speakerMs = 2500 },
            holdMs = 1800,
        })
        T.equal(ok1, true, "first combat callout enqueues")
        firePZTick(10)
        T.equal(#delivered, 1, "first combat callout delivers on OnTick(10)")

        -- Advance real epoch clock by 3000ms (only 12 ticks later: tick 22).
        -- Previously activeUntil was stamped as 10+1800=1810, silencing all speech for 1800 ticks!
        epochMs = epochMs + 3000
        local ok2 = FlavorClient.Enqueue({
            eventID = "cbt_2",
            speakerID = "npc_carroll",
            speakerName = "Carroll",
            family = "combat_ally_warn",
            lane = "beat",
            priority = 62,
            text = "Fall back - I'll cover!",
            cooldowns = { ambientMs = 700, familyMs = 2500, speakerMs = 2500 },
            holdMs = 1800,
        })
        T.equal(ok2, true, "second combat callout enqueues after real 3000ms elapsed")
        firePZTick(22)
        T.equal(#delivered, 2, "second combat callout delivers on OnTick(22) without tick-counter lockout")
        T.equal(delivered[2].text, "Fall back - I'll cover!", "second combat line text preserved")

        EventBus.clearOwner("tick_counter_regression_test")
        TickBusMod.TickBus.Reset()
    end)

    T.test("ambient_mirror_policy_isolates_one_on_one_while_allowing_squad_and_group_surfaces", function()
        T.addPackagePaths()
        local nowBox = { t = 30000 }
        local playerSpoken = {}
        isServer = function() return false end
        isClient = function() return false end
        installMinimalUIStubs(nowBox, playerSpoken, { withOnTick = true })

        local Host = require "PsychopatzCore/UI/Conversation/PsychopatzConversationHost"
        local Conversation = PsychopatzCore.Conversation

        -- 1. Standard 1-on-1 full conversation host defaults to "none" and rejects all ambient mirroring
        local soloHost = Host.New({
            npcID = "mitzi_1",
            npcName = "Mitzi",
            mode = "in_person",
            persistHistory = false,
            start = "start",
            nodes = { start = { choices = {} } },
        }, { surface = "full", skipLifecycle = true })

        T.equal(soloHost:getAmbientMirrorPolicy(), "none", "1-on-1 full host defaults to ambientMirrorPolicy=none")
        local canBystander, reasonBystander = soloHost:canMirrorAmbient("cyrus_2")
        T.equal(canBystander, false, "1-on-1 host rejects bystander ambient line")
        T.equal(reasonBystander, "ambient_mirror_disabled", "returns ambient_mirror_disabled for 1-on-1 host")
        local okSoloMirror, soloReason = soloHost:mirrorAmbientLine("cyrus_2", "Cyrus", "Save the scary stories.", {
            eventID = "ev_solo_bleed_1",
        })
        T.equal(okSoloMirror, false, "mirrorAmbientLine blocks bystander bleed into 1-on-1 log")
        T.equal(soloReason, "ambient_mirror_disabled", "block reason is ambient_mirror_disabled")
        local okTargetAmbient = soloHost:mirrorAmbientLine("mitzi_1", "Mitzi", "Ambient murmur", {
            eventID = "ev_solo_bleed_2",
        })
        T.equal(okTargetAmbient, false, "mirrorAmbientLine also blocks ambient noise on 1-on-1 host with policy=none")
        T.equal(#soloHost.historyPart.messages, 0, "1-on-1 conversation log remains completely clean")
        soloHost:close("test_done")

        -- 2. Squad stage host (DTAbstract bodyless equivalent of nameplates) defaults to "squad"
        local squadHost = Host.New({
            npcID = "ora_1",
            npcName = "Ora",
            mode = "in_person",
            sceneMode = "squad",
            persistHistory = false,
            squadMembers = {
                { actorID = "ora_1", displayName = "Ora" },
                { actorID = "carroll_2", displayName = "Carroll" },
            },
            start = "start",
            nodes = { start = { choices = {} } },
        }, { surface = "full", skipLifecycle = true })
        T.equal(squadHost:getAmbientMirrorPolicy(), "squad", "squad host defaults to ambientMirrorPolicy=squad")
        local okSquadMember = squadHost:mirrorAmbientLine("carroll_2", "Carroll", "Watching the treeline.", {
            eventID = "ev_squad_ok_1",
        })
        T.equal(okSquadMember, true, "squad host mirrors explicit squad member")
        local okSquadOutsider, outsiderReason = squadHost:mirrorAmbientLine("outsider_99", "Outsider", "Passing by.", {
            eventID = "ev_squad_block_1",
        })
        T.equal(okSquadOutsider, false, "squad host rejects non-squad outsider")
        T.equal(outsiderReason, "ambient_speaker_not_in_squad", "returns ambient_speaker_not_in_squad")
        T.equal(#squadHost.historyPart.messages, 1, "only explicit squad member appears in squad log")
        squadHost:close("test_done")

        -- 3. Explicit primary_only policy mirrors only primary npcID and blocks bystanders
        local primaryHost = Host.New({
            npcID = "mitzi_1",
            npcName = "Mitzi",
            mode = "in_person",
            ambientMirrorPolicy = "primary_only",
            persistHistory = false,
            start = "start",
            nodes = { start = { choices = {} } },
        }, { surface = "full", skipLifecycle = true })
        T.equal(primaryHost:getAmbientMirrorPolicy(), "primary_only", "respects explicit primary_only policy")
        T.equal(primaryHost:mirrorAmbientLine("mitzi_1", "Mitzi", "Hold on.", { eventID = "ev_prim_1" }), true, "allows primary npcID")
        local okPrimOther, primReason = primaryHost:mirrorAmbientLine("cyrus_2", "Cyrus", "Hey!", { eventID = "ev_prim_2" })
        T.equal(okPrimOther, false, "blocks bystander under primary_only")
        T.equal(primReason, "ambient_speaker_not_primary", "returns ambient_speaker_not_primary")
        primaryHost:close("test_done")
        T.equal(Conversation.GetActiveHost("mitzi_1"), nil, "all test hosts cleaned up")
    end)
end)

return T.finish("social_conversation.unified_social_projections_and_multi_actor_convo")
