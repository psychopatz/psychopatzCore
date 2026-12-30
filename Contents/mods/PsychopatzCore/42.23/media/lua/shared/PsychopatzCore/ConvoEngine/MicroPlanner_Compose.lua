-- Compositional 3-Slot Reply Assembler slice for MicroPlanner (E8B).
-- [PAD/Voice Opener] + [Core Fact / Causal Remedy / Plan Readback / Utility Outcome
-- with {slot.echo_target}] + [Personality/Role Closer], capped by speaker verbosity,
-- tone-locked via SurfaceLexicon + TextFilters.Apply, and backed by PC_RingCache anti-repeat.
-- Pure Kahlua2-safe Lua 5.1; <= 220 LOC.

local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local ClausePlan = require "PsychopatzCore/ConvoEngine/ClausePlan"
local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
local TextFilters = require "PsychopatzCore/ConvoEngine/TextFilters"
local EpistemicRef = require "PsychopatzCore/ConvoEngine/EpistemicReference"

local Compose = {}

local _surfaceLoaded = false
local function ensureSurfaceBuiltins()
    if _surfaceLoaded then return end
    if (SurfaceLexicon.Stats().keys or 0) == 0 or not SurfaceLexicon.Has("opener.pad") then
        pcall(require, "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
    end
    _surfaceLoaded = true
end

local function trim(s)
    return type(s) == "string" and (string.gsub(string.gsub(s, "^%s+", ""), "%s+$", "")) or ""
end

local function renderTokensSafe(text, tokens, lang)
    if type(text) ~= "string" or not string.find(text, "{", 1, true) then return text end
    tokens = type(tokens) == "table" and tokens or {}
    local out = string.gsub(text, "{([^}]+)}", function(expr)
        if string.sub(expr, 1, 4) == "lex." then return "" end
        local key, filter = string.match(expr, "^([^|]+)|?(.*)$")
        local val = key and tokens[key] or nil
        if val == nil or tostring(val) == "" then return "" end
        if type(filter) == "string" and filter ~= "" then
            return TextFilters.Apply(val, filter, tokens, lang or "EN")
        end
        return tostring(val)
    end)
    return out
end

local function deriveVoiceIntoContext(ctx)
    if type(ctx) ~= "table" then return {} end
    local out = {}
    for k, v in pairs(ctx) do out[k] = v end
    if (not out.voiceRegister or not out.verbosity or not out.profanityStyle or not out.warmth)
        and (type(out.actor) == "table" or type(out.personality) == "table")
    then
        local pers = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
        if pers and type(pers.Resolve) == "function" then
            local src = type(out.actor) == "table" and out.actor or {
                id = out.actorID or out.npcID,
                role = out.role or out.traderRole or out.actorRole,
                personality = out.personality,
                traits = out.traits,
            }
            local prof = pers.Resolve(src, out)
            if type(prof) == "table" then
                out.voiceRegister = out.voiceRegister or prof.voiceRegister
                out.verbosity = out.verbosity or prof.verbosity
                out.profanityStyle = out.profanityStyle or prof.profanityStyle
                out.warmth = out.warmth or prof.warmth
                out.socialStyle = out.socialStyle or prof.socialStyle
            end
        end
    end
    out.voiceRegister = out.voiceRegister or "guarded"
    out.verbosity = out.verbosity or "normal"
    out.profanityStyle = out.profanityStyle or "mild"
    out.warmth = out.warmth or "steady"
    out.feelingFamily = out.feelingFamily or "baseline"
    out.channel = out.channel or out.channelMedium or out.conversationMode or "in_person"
    return out
end

function Compose.attach(MicroPlanner)
    MicroPlanner._composeHistory = MicroPlanner._composeHistory or RingCache.NewMap(128)

    function MicroPlanner.ResetComposeHistory()
        MicroPlanner._composeHistory:Clear()
        return true
    end

    -- Assembles a tone-locked 1-3 clause reply from { body, openerKey, closerKey,
    -- echoTarget, preferCloser, skipOpener, skipCloser, decision } with full
    -- EpistemicReference token hydration, SurfaceLexicon expansion, verbosity cap,
    -- anti-repeat, warm-tail stripping, and consistency guard.
    function MicroPlanner.AssembleReply(spec, rawCtx, rawTokens, opts)
        spec = type(spec) == "table" and spec or {}
        opts = type(opts) == "table" and opts or {}
        ensureSurfaceBuiltins()

        local ctx = deriveVoiceIntoContext(rawCtx)
        local tokens = {}
        if type(rawTokens) == "table" then
            for k, v in pairs(rawTokens) do tokens[k] = v end
        elseif type(ctx.tokens) == "table" then
            for k, v in pairs(ctx.tokens) do tokens[k] = v end
        end

        if EpistemicRef and type(EpistemicRef.HydrateTurnTokens) == "function" then
            EpistemicRef.HydrateTurnTokens(ctx, tokens)
        end

        local echoTarget = spec.echoTarget or opts.echoTarget or tokens["slot.echo_target"] or ctx.echoTarget
        if type(echoTarget) == "string" and trim(echoTarget) ~= "" then
            tokens["slot.echo_target"] = trim(echoTarget)
        end

        local actorID = tostring(ctx.actorID or ctx.npcID or "npc")
        local salt = tostring(opts.salt or spec.salt or (actorID .. ":" .. tostring(ctx.turnCount or 0)))
        local histKey = actorID .. "|" .. tostring(spec.tag or spec.openerKey or "reply")
        local lastPair = MicroPlanner._composeHistory:Get(histKey)

        local openerText = trim(spec.opener or "")
        if openerText == "" and spec.skipOpener ~= true and spec.openerKey ~= false then
            local opKey = tostring(spec.openerKey or "opener.pad")
            openerText = SurfaceLexicon.Pick(opKey, ctx, salt .. ":op", opts.language) or ""
            if openerText ~= "" and lastPair and lastPair.opener == openerText then
                local alt = SurfaceLexicon.Pick(opKey, ctx, salt .. ":op:alt", opts.language)
                if type(alt) == "string" and alt ~= "" then openerText = alt end
            end
        end

        local closerText = trim(spec.closer or "")
        if closerText == "" and spec.skipCloser ~= true and spec.closerKey ~= false then
            local clKey = tostring(spec.closerKey or "closer.pad")
            closerText = SurfaceLexicon.Pick(clKey, ctx, salt .. ":cl", opts.language) or ""
            if closerText ~= "" and lastPair and lastPair.closer == closerText then
                local alt = SurfaceLexicon.Pick(clKey, ctx, salt .. ":cl:alt", opts.language)
                if type(alt) == "string" and alt ~= "" then closerText = alt end
            end
        end

        local bodyRaw = tostring(spec.body or spec.core or "")
        if SurfaceLexicon.CountSlots(bodyRaw) > SurfaceLexicon.MAX_SLOTS_PER_LINE then
            -- Anti-Mad-Libs guardrail: clamp excess {lex.*} slots cleanly on caller bugs.
            local seen = 0
            bodyRaw = string.gsub(bodyRaw, "{lex%.[^}]+}", function(tok)
                seen = seen + 1
                return (seen <= SurfaceLexicon.MAX_SLOTS_PER_LINE) and tok or ""
            end)
        end

        local bodyExpanded = SurfaceLexicon.Expand(bodyRaw, ctx, tokens, { salt = salt .. ":body", language = opts.language })
        bodyExpanded = renderTokensSafe(bodyExpanded, tokens, opts.language)
        openerText = renderTokensSafe(SurfaceLexicon.Expand(openerText, ctx, tokens, { salt = salt .. ":opx", language = opts.language }), tokens, opts.language)
        closerText = renderTokensSafe(SurfaceLexicon.Expand(closerText, ctx, tokens, { salt = salt .. ":clx", language = opts.language }), tokens, opts.language)

        local assembled, reason = ClausePlan.Assemble3Slot({
            opener = openerText,
            body = bodyExpanded,
            closer = closerText,
            preferCloser = spec.preferCloser == true,
        }, ctx)
        if not assembled or type(assembled.text) ~= "string" or assembled.text == "" then
            return nil, reason or "assemble_failed"
        end

        local finalText = assembled.text
        if type(MicroPlanner.StripWarmTails) == "function" then
            finalText = MicroPlanner.StripWarmTails(finalText, ctx)
        end
        if type(MicroPlanner.GuardConsistency) == "function" then
            finalText = MicroPlanner.GuardConsistency(finalText, ctx, spec.decision or opts.decision)
        end
        finalText = SurfaceLexicon.PolishSurface(finalText)
        finalText = string.gsub(finalText, "%.%.+", ".")

        MicroPlanner._composeHistory:Put(histKey, {
            opener = assembled.openerUsed and openerText or "",
            closer = assembled.closerUsed and closerText or "",
        })
        assembled.text = finalText
        assembled.voiceRegister = ctx.voiceRegister
        assembled.profanityStyle = ctx.profanityStyle
        assembled.feelingFamily = ctx.feelingFamily
        return assembled, "assembled"
    end

    local okR, resetMod = pcall(require, "PsychopatzCore/ConvoEngine/ConvoRuntimeReset")
    if okR and type(resetMod) == "table" and type(resetMod.Register) == "function" then
        resetMod.Register("core.microplanner_compose_history", MicroPlanner.ResetComposeHistory)
    end
end

return Compose
