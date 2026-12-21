local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.unified_social_pipeline", function()
    T.test("social_nlu_acts_transit_wrap_escalation_and_gift_service", function()
        T.addPackagePaths()
        local clockHours = 12.0
        getGameTime = function()
            return { getWorldAgeHours = function() return clockHours end }
        end
        getSpecificPlayer = function()
            return { getUsername = function() return "Psycho" end }
        end
        getPlayer = getSpecificPlayer
        isClient = function() return false end
        isServer = function() return true end
        Events = Events or {
            OnClientCommand = { Add = function() end },
            OnServerCommand = { Add = function() end },
        }

        local Semantic = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic")
        local SocialNLU = require("PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU")
        local SocialActRegistry = require("PsychopatzCore/ConvoEngine/Social/SocialActRegistry")
        local Channel = require("PsychopatzCore/Conversation/PsychopatzConversationChannel")
        local ConvoDSL = require("PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL")
        local GiftService = require("PsychopatzCore/Actors/PsychopatzActorGiftService")
        local SocialServer = require("PsychopatzCore/Actors/PsychopatzActorSocialServer")
        local SocialClient = require("PsychopatzCore/Actors/PsychopatzActorSocialClient")

        -- Parse EN social/acts/*.convo packs into standalone ResponseCatalog
        for _, name in ipairs({
            "insult", "hostile_remark", "threaten", "apologize",
            "compliment", "thank", "complain", "gift",
        }) do
            local path = "Contents/mods/PsychopatzCore/common/media/translation/EN/ConvoBlocks/social/acts/" .. name .. ".convo"
            local f = assert(io.open(path, "r"), "missing " .. path)
            local text = f:read("*a")
            f:close()
            local parsed, err = ConvoDSL.ParseText(text, name .. ".convo", "EN")
            T.truthy(parsed and not err, name .. ".convo parses cleanly: " .. tostring(err))
            ConvoDSL.ApplyScripts({ parsed }, "EN")
        end

        -- 1) Core NLU recognizes insults, apologies, compliments, thanks, threats without ProjectHoomans
        SocialNLU.Register(true)
        local irInsult = Semantic.Parser.Parse("fuck you")
        local actInsult = SocialActRegistry.ResolveFromIR(irInsult)
        T.truthy(actInsult and actInsult.id == "INSULT", "fuck you resolves to INSULT in Core")

        local irSorry = Semantic.Parser.Parse("i'm sorry")
        local actSorry = SocialActRegistry.ResolveFromIR(irSorry)
        T.truthy(actSorry and actSorry.id == "APOLOGIZE", "i'm sorry resolves to APOLOGIZE in Core")

        local irComp = Semantic.Parser.Parse("nice jacket")
        local actComp = SocialActRegistry.ResolveFromIR(irComp)
        T.truthy(actComp and actComp.id == "COMPLIMENT", "nice jacket resolves to COMPLIMENT in Core")

        local irThank = Semantic.Parser.Parse("thank you")
        local actThank = SocialActRegistry.ResolveFromIR(irThank)
        T.truthy(actThank and actThank.id == "THANK", "thank you resolves to THANK in Core")

        -- 2) Transit-aware Channel.WrapDelivery + escalationExit
        local weakRadio = Channel.Resolve({ mode = "radio", signalQuality = "weak" })
        T.equal(Channel.GetEscalationExit(weakRadio), "disconnect_channel", "radio escalation disconnects channel")
        local wrapped = Channel.WrapDelivery("Watch your mouth.", weakRadio, "seed_a")
        T.truthy(string.find(wrapped, "*", 1, true) ~= nil, "weak radio wraps delivery with signal flavor")
        local live = Channel.Resolve({ mode = "in_person" })
        T.equal(Channel.GetEscalationExit(live), "walk_away", "in_person escalation walks away")
        T.equal(Channel.WrapDelivery("Watch your mouth.", live, "seed_a"), "Watch your mouth.", "in_person leaves text clean")

        -- 3) Consequence hook receives normalized SocialActApplied events across 3 insults -> disconnect_channel
        local hookEvents = {}
        SocialActRegistry.RegisterConsequenceHook("test_hook", function(ev)
            hookEvents[#hookEvents + 1] = ev
        end)

        SocialServer.FallbackSocial = {}
        local ok1, ev1 = SocialServer.HandleSocialAct(getSpecificPlayer(), {
            requestID = "r1", actorID = "actor:hattie", actID = "INSULT", mode = "radio", signalQuality = "clear",
        })
        T.equal(ok1, true, "first insult accepted")
        T.equal(ev1.approval, -8, "first insult lowers approval by -8")
        T.equal(ev1.hostilityCount, 1, "hostilityCount=1")
        T.equal(ev1.shouldClose, false, "not fed up on insult 1")

        clockHours = clockHours + 0.05
        local ok2, ev2 = SocialServer.HandleSocialAct(getSpecificPlayer(), {
            requestID = "r2", actorID = "actor:hattie", actID = "INSULT", mode = "radio", signalQuality = "clear",
        })
        T.equal(ok2 and ev2.annoyed, true, "second insult marks annoyed")

        clockHours = clockHours + 0.05
        local ok3, ev3 = SocialServer.HandleSocialAct(getSpecificPlayer(), {
            requestID = "r3", actorID = "actor:hattie", actID = "INSULT", mode = "radio", signalQuality = "clear",
        })
        T.equal(ok3 and ev3.fedUp, true, "third insult reaches escalation threshold")
        T.equal(ev3.escalationExit, "disconnect_channel", "radio escalation returns disconnect_channel")
        T.equal(#hookEvents, 3, "consequence hook fired for each insult")

        -- Duplicate requestID is deduplicated
        local dupOk, dupReason = SocialServer.HandleSocialAct(getSpecificPlayer(), {
            requestID = "r3", actorID = "actor:hattie", actID = "INSULT", mode = "radio",
        })
        T.equal(dupOk, false, "duplicate eventID rejected")
        T.equal(dupReason, "duplicate_event", "dedup reason")

        -- Apology lowers hostility & improves approval
        clockHours = clockHours + 0.2
        local okAp, evAp = SocialServer.HandleSocialAct(getSpecificPlayer(), {
            requestID = "r4", actorID = "actor:hattie", actID = "APOLOGIZE", mode = "radio",
        })
        T.equal(okAp, true, "apology accepted")
        T.equal(evAp.hostilityCount, 2, "apology reduces hostilityCount")

        -- 4) Gift service blocks physical gifts over radio, allows in_person with disposition multiplier
        local blockedGift, blockedReason = SocialServer.HandleGiftOffer(getSpecificPlayer(), {
            requestID = "g1", actorID = "actor:hattie", itemType = "Base.Bandage", mode = "radio",
        })
        T.equal(blockedGift, false, "radio blocks physical gift")
        T.equal(blockedReason, "physical_gift_unavailable", "capability block reason")

        local giftOk, giftEv = SocialServer.HandleGiftOffer(getSpecificPlayer(), {
            requestID = "g2", actorID = "actor:hattie", itemType = "Base.Bandage", mode = "in_person",
        })
        T.equal(giftOk, true, "in_person gift succeeds")
        T.equal(giftEv.actID, "GIFT", "gift emits GIFT act")
        T.equal(GiftService.EvaluateDisposition("Base.Bandage", {}).disposition, "neutral", "neutral default without MarketSense")

        -- Clean hook
        SocialActRegistry.UnregisterConsequenceHook("test_hook")
        T.truthy(SocialClient.SubmitSocialAct ~= nil, "SocialClient API present")
    end)
end)

return T.finish("social_conversation.unified_social_pipeline")
