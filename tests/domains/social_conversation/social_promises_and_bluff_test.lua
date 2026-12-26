-- Regression & footprint tests for PsychopatzSocialPromises (favors & cross-NPC bluff detection).
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.social_promises_and_bluff", function()
    T.test("cross_npc_alias_contradiction_and_micro_favor_lifecycle", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Promises = require("PsychopatzCore/Actors/PsychopatzSocialPromises")
        local Hooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")

        local abdul = {
            actorId = "actor_abdul_p",
            displayName = "Abdul Karim",
            communityID = "caravan_p1",
            quirk = "smoker",
            personality = { forgiveness = 30, sociability = 50, materialism = 70 },
        }
        local marcus = {
            actorId = "actor_marcus_p",
            displayName = "Marcus Cole",
            communityID = "caravan_p1",
            personality = { forgiveness = 30, sociability = 40, loyalty = 80 },
        }
        local actorsByID = { [abdul.actorId] = abdul, [marcus.actorId] = marcus }

        -- 1. Cross-NPC bluff/alias contradiction: tell Abdul "Jack", then tell Marcus "Chris"
        Promises.RecordPlayerClaim(abdul, "player:p1", "Jack", true, 10)
        local clash = Promises.CheckAliasContradiction(marcus, "player:p1", "Chris", {}, { actorsByID = actorsByID })
        T.truthy(type(clash) == "table" and clash.contradicted == true, "Marcus catches alias contradiction with Abdul")
        T.equal(clash.peerName, "Abdul")
        T.equal(clash.previousName, "Jack")
        T.truthy(string.find(clash.line, "Abdul said your name was Jack", 1, true) ~= nil,
            "contradiction line cites Abdul and Jack: " .. tostring(clash.line))
        T.equal(#clash.choices, 3, "provides [Truth], [Bluff], and [Intimidate] choices")

        -- Doubling down on bluff against unforgiving Marcus triggers lie_caught
        local resolved = Promises.ResolveContradiction(marcus, "player:p1", "bluff", {}, { actorsByID = actorsByID })
        T.equal(resolved.outcome, "bluff_caught")
        T.truthy(marcus.social.relationships["player:p1"].approval < 0, "bluff_caught applies negative approval")

        -- Bounded playerClaims cap stays <= MAX_PLAYER_CLAIMS (8) across 15 players
        for i = 1, 15 do
            Promises.RecordPlayerClaim(abdul, "player:cap_" .. tostring(i), "Name" .. tostring(i), false, i)
        end
        local claimCount = 0
        for _ in pairs(abdul.social.extensions.playerClaims) do claimCount = claimCount + 1 end
        T.truthy(claimCount <= Promises.MAX_PLAYER_CLAIMS, "playerClaims stays <= 8")

        -- 2. Micro-favor tied to Abdul's smoker quirk ("a pack of cigarettes")
        local prom, offerLine = Promises.OfferMicroFavor(abdul, "player:p2", "whereabouts", { nowHours = 20 })
        T.equal(prom.itemTag, "cigarettes")
        T.truthy(string.find(offerLine, "pack of cigarettes", 1, true) ~= nil,
            "smoker favor asks for cigarettes: " .. tostring(offerLine))

        -- Active promise automatically surfaces inside ConvoHooks!
        local activeHooks = Hooks.Select(abdul, { playerKey = "player:p2" })
        T.truthy(#activeHooks >= 1 and activeHooks[1].kind == "active_promise",
            "active promise surfaces in ConvoHooks")

        -- Fulfilling promise clears active promise & grants positive approval
        local okF, fRes = Promises.FulfillPromise(abdul, "player:p2", {}, { actorsByID = actorsByID })
        T.truthy(okF and type(fRes) == "table", "FulfillPromise succeeds")
        T.falsy(Promises.GetActivePromise(abdul, "player:p2"), "fulfilled promise cleared")

        -- 3. Broken/expired promise detected lazily on open (0 OnTick) & surfaced in ConvoHooks
        Promises.OfferMicroFavor(abdul, "player:p3", "discount", { nowHours = 10, ttlHours = 24 })
        local notYet = Promises.CheckExpiredPromise(abdul, "player:p3", 20, {}, { actorsByID = actorsByID })
        T.falsy(notYet, "promise not expired before expiresAt")
        local expired = Promises.CheckExpiredPromise(abdul, "player:p3", 40, {}, { actorsByID = actorsByID })
        T.truthy(type(expired) == "table" and string.find(expired.text, "doesn't mean much", 1, true) ~= nil,
            "expired promise emits broken-word callback")
        local brokenHooks = Hooks.Select(abdul, { playerKey = "player:p3" })
        T.truthy(#brokenHooks >= 1 and brokenHooks[1].kind == "broken_promise",
            "broken promise surfaces in ConvoHooks")
    end)
end)

T.finish("social_conversation.social_promises_and_bluff")
