-- Grounded live world-truth fact reply resolver for TurnPipeline.
-- Internal cohesive slice loaded by TurnPipeline.lua (Kahlua2-safe Lua 5.1).

local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"
local DialogueFlow = require "PsychopatzCore/ConvoEngine/DialogueFlow"

local TurnFacts = {}

function TurnFacts.ResolveGroundedFactReply(ir, ctx, wm)
    if type(ir) ~= "table" then return nil end
    ctx = type(ctx) == "table" and ctx or {}
    local action = string.upper(tostring(ir.action or ""))
    local subject = string.upper(tostring(ir.subject or ""))
    local topic = string.lower(tostring(ir.topic or ""))

    if action == "TACTICAL_ASSESS" or subject == "TACTICS" then
        local threat = Facts.Query("core.perception_threat", ctx, { ir = ir, workingMemory = wm })
        if threat and threat.available then
            local count = tonumber(threat.threatCount) or 0
            local bearingSuffix = (type(threat.bearing) == "string" and threat.bearing ~= "")
                and (" " .. threat.bearing) or ""
            if threat.recommendation == "clear" or count <= 0 then
                return "Looks clear for now - keep your eyes open."
            end
            local picked = DialogueFlow and type(DialogueFlow.ResolveTacticalAssessOutcome) == "function"
                and DialogueFlow.ResolveTacticalAssessOutcome(ctx, threat, ctx.seed) or nil
            local oid = type(picked) == "table" and picked.id or nil
            ctx.lastUtilityOutcome = oid
            local noun = (count == 1) and "walker" or "walkers"
            if oid == "PUSH_ATTACK" then
                return "Counted " .. tostring(count) .. " " .. noun .. bearingSuffix .. " - we can push in and clear them fast!"
            elseif oid == "HOLD_CHOKE" then
                return "Counted " .. tostring(count) .. " " .. noun .. bearingSuffix .. " - hold the choke and we can take them if we stay sharp."
            elseif oid == "PANIC_BOLT" then
                return "No way - there's " .. tostring(count) .. bearingSuffix .. "! Forget fighting, we need to run right now!"
            elseif oid == "FALL_BACK" or threat.recommendation == "retreat" then
                return "Too many out there (" .. tostring(count) .. bearingSuffix .. ") - we should fall back."
            end
            return "Counted " .. tostring(count) .. " nearby" .. bearingSuffix .. ". We can take them if we stay sharp."
        end
        return "Quiet from where I'm standing - stay sharp and keep your eyes on the corners."
    end

    if action == "SHARE" or action == "FAVOR" or subject == "FAVOR" or topic == "share_supplies" then
        local picked = DialogueFlow and type(DialogueFlow.ResolveShareFavorOutcome) == "function"
            and DialogueFlow.ResolveShareFavorOutcome(ctx, ctx.seed) or nil
        local oid = type(picked) == "table" and picked.id or nil
        ctx.lastUtilityOutcome = oid
        if oid == "SHARE_FREELY" then
            return "Here, take what you need - we look out for each other out here."
        elseif oid == "ASK_FOR_SWAP" then
            return "Nothing's free out here - what do you have to swap for it?"
        elseif oid == "HESITATE_LOW_STOCK" then
            return "I'm running pretty thin myself right now... let me check what I can spare."
        elseif oid == "REFUSE_SELFISH" then
            return "Find your own supplies - I'm keeping what I hauled."
        end
    end

    if subject == "THREAT" or topic == "road_danger" then
        local intel = Facts.Query("core.world_events_intel", ctx, ir)
        if intel and intel.available then
            if intel.provenance == "witnessed" then
                return "Saw it myself: " .. tostring(intel.summary)
            elseif intel.provenance == "rumor" then
                return "Word going around is: " .. tostring(intel.summary)
            end
        end
    end

    if action == "AMMO_CHECK" or subject == "AMMO" then
        local rd = Facts.Query("ph.inventory_readiness", ctx, ir)
        if rd and rd.available then
            local ammo = tonumber(rd.ammoCount) or 0
            local weapon = tostring(rd.primaryWeapon or "none")
            if weapon == "none" or weapon == "" then
                if ammo > 0 then
                    return "Got " .. tostring(ammo) .. " spare rounds on me, though I don't have a firearm readied."
                end
                return "Not carrying a firearm right now - no ammo on me."
            end
            if ammo <= 0 then
                return "Running dry on ammo for my " .. weapon .. " - nothing left in reserve."
            end
            return "Got " .. tostring(ammo) .. " rounds left for my " .. weapon .. "."
        end
        return "Haven't counted my spare rounds - assume I'm running light and save your shots."
    end

    if action == "WEAPON_CHECK" or subject == "WEAPON" then
        local rd = Facts.Query("ph.inventory_readiness", ctx, ir)
        if rd and rd.available then
            local weapon = tostring(rd.primaryWeapon or "none")
            if weapon ~= "none" and weapon ~= "" then
                return "Running with my " .. weapon .. " right now."
            end
            return "Nothing drawn right now - traveling light."
        end
        return "Just whatever I can swing if trouble gets close."
    end

    if action == "DIRECT_NEEDS_CHECK" then
        local rd = Facts.Query("ph.inventory_readiness", ctx, ir)
        if rd and rd.available then
            if rd.hunger >= 0.6 then return "Getting pretty hungry - could use some food soon." end
            if rd.thirst >= 0.6 then return "Parched out here - need water when we get a chance." end
            if rd.fatigue >= 0.7 then return "Running on fumes - could really use some sleep." end
            return "Doing alright on food, water, and rest for now."
        end
    end

    if action == "RADIO_FREQ_REQUEST" or topic == "radio" or subject == "RADIO" then
        local freq = tostring(ctx.radioFrequency or ctx.frequency or "")
        if freq ~= "" then
            return "Tune to " .. freq .. " MHz - keep chatter short on the air."
        end
        return "Catch me on 91.4 MHz - keep transmissions brief so we don't draw company."
    end

    if action == "HAGGLE" or topic == "haggle" or topic == "market_rumors" or topic == "destination" then
        local mk = Facts.Query("dt.market_and_route", ctx, ir)
        if mk and mk.available then
            if topic == "destination" and mk.destination ~= "unknown" then
                return "Heading toward " .. tostring(mk.destination) .. " next - roads are rough."
            elseif topic == "market_rumors" then
                return tostring(mk.scarceCategory) .. " is running scarce right now, so prices are steep."
            end
        end
    end

    return nil
end

return TurnFacts
