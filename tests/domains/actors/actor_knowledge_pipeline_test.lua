-- Consolidated PsychopatzCore domain test suite: actors/actor_knowledge_pipeline
-- Covers unified Core ActorKnowledge persistence, SurvivorWorld faction/banner/role
-- resolution, third-party referrals, and live SquadStage ASCII label formatting.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function resetEnv()
    T.addPackagePaths()
    for _, key in ipairs({
        "PsychopatzCore/Actors/PsychopatzActorKnowledgeServer",
        "PsychopatzCore/Actors/PsychopatzActorKnowledgeClient",
        "PsychopatzCore/Actors/PsychopatzActorRuntimeStore",
        "PsychopatzCore/SurvivorWorld/PsychopatzSurvivorWorld",
        "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld",
    }) do
        package.loaded[key] = nil
        package.preload[key] = nil
    end
    Events = {
        OnServerCommand = { Add = function() end },
        OnClientCommand = { Add = function() end },
        OnInitGlobalModData = { Add = function() end },
    }
    isClient = function() return false end
    isServer = function() return false end
end

T.suite("actors.actor_knowledge_pipeline", function()
    T.test("survivor_world_faction_banner_and_role_disclosure", function()
        resetEnv()
        local liveRecord = {
            actorId = "npc_wai",
            provider = "DTAbstract",
            identity = { displayName = "Wai Lin", forename = "Wai", surname = "Lin" },
        }
        local guardRecord = {
            actorId = "npc_guard",
            provider = "DTAbstract",
            identity = { displayName = "Bob Smith", forename = "Bob", surname = "Smith" },
        }
        local records = { npc_wai = liveRecord, npc_guard = guardRecord }
        local mutationCalls = {}
        local saveCalls = 0
        package.preload["PsychopatzCore/Actors/PsychopatzActorRuntimeStore"] = function()
            return { Save = function() saveCalls = saveCalls + 1; return true end }
        end
        package.preload["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"] = function()
            return {
                GetRuntimeRegistry = function()
                    return {
                        ListGroups = function()
                            return {
                                {
                                    id = "grp_1",
                                    groupType = "CARAVAN",
                                    factionID = "fac_merchants",
                                    leaderActorID = "npc_wai",
                                    memberActorIDs = { "npc_wai", "npc_guard" },
                                },
                            }
                        end,
                        GetFaction = function(_, fid)
                            if fid == "fac_merchants" then
                                return {
                                    id = "fac_merchants",
                                    name = "Red Lantern Traders",
                                    archetypeID = "trader",
                                    banner = { glyph = "R", symbolID = "lantern" },
                                }
                            end
                            return nil
                        end,
                    }
                end,
            }
        end

        local pushed = {}
        local Transport = require "PsychopatzCore/Runtime/PC_Transport"
        Transport.HasTickLoop = function() return false end
        Transport.SendToClient = function(_, _, cmd, payload)
            pushed[#pushed + 1] = { cmd = cmd, payload = payload }
            return true
        end

        PsychopatzCore = {
            Actors = {
                DefaultRegistry = {
                    Peek = function(_, id) return records[id] end,
                    GetRecordsMap = function() return records end,
                    _mutationListener = function(kind, id, patch)
                        mutationCalls[#mutationCalls + 1] = { kind = kind, id = id, patch = patch }
                    end,
                },
            },
            PlayerIdentity = {
                GetCharacterUUID = function() return "uuid-stable-123" end,
            },
        }
        local Server = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeServer"
        local realPID = require "PsychopatzCore/Actors/PsychopatzPlayerIdentity"
        local testUUID = "00000000-0000-4000-8000-000000000099"
        local testPlayerData = { [realPID.MODDATA_CORE_UUID] = testUUID }
        realPID.RegisterIssuedIdentity(testUUID, "sp_slot_0", { force = true })
        local originalGetCharUUID = realPID.GetCharacterUUID
        realPID.GetCharacterUUID = function(p)
            return originalGetCharUUID(p) or testUUID
        end
        local player = { getOnlineID = function() return -1 end }

        local okRole, roleRes = Server.HandleDiscloseTopic(player, {
            actorID = "npc_wai", topicID = "occupation",
        })
        T.truthy(okRole, "merchant occupation disclosure succeeds")
        T.equal(roleRes.knowledge.roleKnown, true, "roleKnown is true")
        T.equal(roleRes.knowledge.knownRoleID, "merchant", "leader resolves to merchant")
        T.equal(roleRes.knowledge.knownRoleLabel, "Merchant", "roleLabel is Merchant")

        local okGRole, gRoleRes = Server.HandleDiscloseTopic(player, {
            actorID = "npc_guard", topicID = "occupation",
        })
        T.truthy(okGRole, "guard occupation disclosure succeeds")
        T.equal(gRoleRes.knowledge.knownRoleID, "guard", "non-leader resolves to guard")

        local okFac, facRes = Server.HandleDiscloseTopic(player, {
            actorID = "npc_wai", topicID = "faction",
        })
        T.truthy(okFac, "faction disclosure succeeds")
        T.equal(facRes.knowledge.factionKnown, true, "factionKnown is true")
        T.equal(facRes.knowledge.factionName, "Red Lantern Traders", "faction name from SurvivorWorld")
        T.truthy(type(facRes.knowledge.factionPresentation) == "table", "factionPresentation banner attached")
        T.equal(facRes.knowledge.factionPresentation.glyph, "R", "faction banner glyph preserved")
        T.equal(facRes.knowledge.factionPresentation.symbolID, "lantern", "faction banner symbolID preserved")

        T.truthy(#mutationCalls >= 3, "mutationListener invoked for each disclosure")
        T.equal(mutationCalls[1].kind, "commit", "3-arg commit kind passed to RuntimeStore")
        T.equal(mutationCalls[1].id, "npc_wai", "actor id passed as second arg")
        T.truthy(type(mutationCalls[1].patch) == "table" and mutationCalls[1].patch.knowledge ~= nil,
            "knowledge patch passed as third arg")
        T.truthy(saveCalls >= 3, "RuntimeStore.Save invoked on disclosure")

        -- Verify SP onlineID shift (-1 -> 0) still resolves the same UUID knowledge
        local shiftedPlayer = { getOnlineID = function() return 0 end }
        local okReq, snap = Server.HandleKnowledgeRequest(shiftedPlayer, { actorID = "npc_wai" })
        T.truthy(okReq, "knowledge request succeeds after onlineID shift")
        T.equal(snap.roleKnown, true, "role knowledge persists across SP onlineID shift")
        T.equal(snap.factionName, "Red Lantern Traders", "faction knowledge persists across SP onlineID shift")
    end)

    T.test("fallback_moddata_persistence_and_referral_ascii_labels", function()
        resetEnv()
        local modData = {}
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
        }
        PsychopatzCore = {
            PlayerIdentity = {
                GetCharacterUUID = function() return "uuid-persist-9" end,
            },
        }
        local Client = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeClient"
        local Transport = require "PsychopatzCore/Runtime/PC_Transport"
        Transport.HasTickLoop = function() return false end
        Transport.SendToClient = function(_, _, cmd, payload)
            if cmd == "ActorKnowledgeSnapshot" then Client.ApplySnapshot(payload) end
            return true
        end
        local Server = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeServer"
        local realPID = require "PsychopatzCore/Actors/PsychopatzPlayerIdentity"
        local testUUID = "00000000-0000-4000-8000-000000000099"
        local testPlayerData = { [realPID.MODDATA_CORE_UUID] = testUUID }
        realPID.RegisterIssuedIdentity(testUUID, "sp_slot_0", { force = true })
        local originalGetCharUUID = realPID.GetCharacterUUID
        realPID.GetCharacterUUID = function(p)
            return originalGetCharUUID(p) or testUUID
        end
        local stageUpdates = {}
        local convHost = PsychopatzCore.Conversation or {}
        PsychopatzCore.Conversation = convHost
        convHost.instance = {
            spec = {
                npcID = "fb_merchant",
                context = { actorID = "fb_merchant", npcName = "Stranger", knowledge = {} },
                squadMembers = {
                    { actorID = "fb_merchant", displayName = "Stranger" },
                    { actorID = "fb_guard", displayName = "Stranger" },
                },
            },
            squadStage = {
                updateMemberDisplayName = function(_, id, label)
                    stageUpdates[id] = label
                end,
            },
        }
        local okRef, snap = Server.HandleReferral({ getOnlineID = function() return 0 end }, {
            sourceActorID = "fb_guard",
            subjectActorID = "fb_merchant",
            facts = {
                ["role.identity"] = { roleID = "merchant", roleLabel = "Merchant" },
                ["identity.name"] = "Wai",
            },
        })
        T.truthy(okRef, "referral succeeds")
        T.equal(snap.knownName, "Wai", "referral records merchant name")
        T.equal(snap.knownRoleLabel, "Merchant", "referral records merchant role")
        T.equal(stageUpdates["fb_merchant"], "Wai | Merchant", "active SquadStage label uses ASCII pipe and keeps role")

        -- Simulate restart wiping RAM cache
        Server.FallbackActors = {}
        local okLoad, loaded = Server.HandleKnowledgeRequest({ getOnlineID = function() return -1 end }, {
            actorID = "fb_merchant",
        })
        T.truthy(okLoad, "fallback knowledge reloaded from ModData")
        T.equal(loaded.nameKnown, true, "nameKnown survives restart")
        T.equal(loaded.knownName, "Wai", "knownName survives restart")
        T.equal(loaded.roleKnown, true, "roleKnown survives restart")
        T.equal(loaded.knownRoleLabel, "Merchant", "knownRoleLabel survives restart")
    end)

    T.test("survivor_world_client_flags_raw_fallback", function()
        resetEnv()
        local Client = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        Client.GetActor = function(id)
            if id == "npc_raw" then
                return { actorID = "npc_raw", displayName = "Janine Major", provider = "DTAbstract" }
            end
            return nil
        end
        local snap = Client.GetActorKnowledge("npc_raw", { provider = "DTAbstract" })
        T.truthy(type(snap) == "table", "returns snapshot")
        T.equal(snap.rawFallback, true, "uncontacted displayName fallback is explicitly marked rawFallback")
    end)
end)

T.finish()
