-- Phase D regression, bounded-ripple, and performance tests for PsychopatzSocialConsequences.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.social_consequences_and_ripple", function()
    T.test("personality_modulated_deltas_and_bounded_4_peer_reputation_ripple", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Consequences = require("PsychopatzCore/Actors/PsychopatzSocialConsequences")
        local Hooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")
        local SocialBonds = require("PsychopatzCore/Actors/PsychopatzSocialBonds")
        T.truthy(type(SocialBonds) == "table", "SocialBonds loads cleanly")

        -- 1. Personality modulation: unforgiving NPC penalizes threats harder & resists apologies
        local unforgiving = {
            actorId = "npc_unforg",
            personality = { forgiveness = 15, aggression = 80, materialism = 80, compassion = 50, loyalty = 50 },
        }
        local forgiving = {
            actorId = "npc_forg",
            personality = { forgiveness = 85, aggression = 20, materialism = 40, compassion = 80, loyalty = 50 },
        }
        local dThreatUnf = Consequences.ComputeDelta(unforgiving, "threat")
        local dThreatFor = Consequences.ComputeDelta(forgiving, "threat")
        T.truthy(dThreatUnf.approval < dThreatFor.approval,
            "unforgiving actor takes steeper threat penalty than forgiving actor")

        local dApoUnf = Consequences.ComputeDelta(unforgiving, "apology")
        local dApoFor = Consequences.ComputeDelta(forgiving, "apology")
        T.truthy(dApoFor.approval > dApoUnf.approval,
            "forgiving low-aggression actor responds stronger to apology")

        local dRipoffMat = Consequences.ComputeDelta(unforgiving, "ripoff")
        T.truthy(dRipoffMat.approval <= -20, "high-materialism unforgiving actor strongly penalizes ripoff")

        -- 2. Small talk ("compliment") NEVER ripples or creates empty peer edges
        local abdul = {
            actorId = "actor_abdul",
            displayName = "Abdul Karim",
            communityID = "caravan_ripple_1",
            personality = { forgiveness = 50, materialism = 50, compassion = 50, aggression = 50, loyalty = 50 },
        }
        local peers = {}
        local actorsByID = { [abdul.actorId] = abdul }
        for i = 1, 10 do
            local pid = "actor_guard_" .. tostring(i)
            local p = {
                actorId = pid,
                displayName = "Guard" .. tostring(i) .. " Cole",
                communityID = "caravan_ripple_1",
                social = { relationships = {} },
            }
            if i == 1 then
                p.displayName = "Marcus Cole"
                p.social.relationships[abdul.actorId] = {
                    approval = 60,
                    bond = { class = "family", kind = "brother" },
                }
            elseif i == 2 then
                -- Estranged sibling gets 0 ripple!
                p.displayName = "Cain Cole"
                p.social.relationships[abdul.actorId] = {
                    approval = -75,
                    bond = { class = "family", kind = "brother" },
                }
            end
            peers[#peers + 1] = p
            actorsByID[pid] = p
        end

        local minorRes = Consequences.ApplyAndRipple(abdul, "player:p1", "compliment", {}, { actorsByID = actorsByID })
        T.equal(#minorRes.rippled, 0, "small talk compliment triggers 0 peer ripples")
        T.falsy(peers[1].social.relationships["player:p1"], "small talk must not create empty peer relationship edges")

        -- 3. Major event ("threat") ripples to at most MAX_RIPPLE_PEERS (4) and skips estranged peer
        local majorRes = Consequences.ApplyAndRipple(abdul, "player:p1", "threat", { nowHours = 10 }, { actorsByID = actorsByID })
        T.truthy(#majorRes.rippled > 0 and #majorRes.rippled <= Consequences.MAX_RIPPLE_PEERS,
            "major threat ripples to 1..4 peers (got " .. tostring(#majorRes.rippled) .. ")")
        T.falsy(peers[2].social.relationships["player:p1"], "estranged sibling receives 0 ripple")

        -- 4. Peer who received ripple immediately surfaces a reputation_rumor hook in ConvoHooks!
        local rippledPeer = actorsByID[majorRes.rippled[1].peerActorID]
        local hooks = Hooks.Select(rippledPeer, { playerKey = "player:p1" })
        T.truthy(#hooks >= 1 and hooks[1].kind == "reputation_rumor",
            "rippled peer surfaces reputation_rumor hook in ConvoHooks")
        T.truthy(string.find(hooks[1].line, "Abdul warned me about you", 1, true) ~= nil,
            "rumor hook mentions Abdul's warning: " .. tostring(hooks[1].line))

        -- 5. Rumor cap stays <= MAX_RUMORS_PER_ACTOR (3) even after 10 distinct sources
        for s = 1, 10 do
            local src = { actorId = "src_" .. tostring(s), displayName = "Source" .. tostring(s) }
            Consequences.ApplyAndRipple(src, "player:p1", "saved", { roster = { rippledPeer } })
        end
        local rumors = rippledPeer.social.extensions.rumors
        T.truthy(#rumors <= Consequences.MAX_RUMORS_PER_ACTOR,
            "rumors list strictly capped at <= " .. tostring(Consequences.MAX_RUMORS_PER_ACTOR) .. " (got " .. tostring(#rumors) .. ")")
    end)

    T.test("social_consequences_1000_compute_deltas_within_performance_budget", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Consequences = require("PsychopatzCore/Actors/PsychopatzSocialConsequences")
        local actor = { actorId = "perf_sc_1", role = "trader", identity = { identitySeed = "sc_seed" } }
        local t0 = os.clock()
        for i = 1, 1000 do
            Consequences.ComputeDelta(actor, "threat")
            Consequences.ComputeDelta(actor, "fair_trade")
        end
        local elapsedMs = (os.clock() - t0) * 1000
        T.truthy(elapsedMs < 200,
            string.format("2,000 ComputeDelta calls must finish < 200ms (took %.2fms)", elapsedMs))
    end)
end)

T.finish("social_conversation.social_consequences_and_ripple")
