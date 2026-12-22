-- Unified emergent actor introduction facade backed by BeatComposer and
-- PsychopatzCore's .convo pools (`actor.intro.claim`, `actor.intro.volunteer`,
-- `actor.context.hook`), reusing FactionIntro for volunteered faction/teammate facts.
-- Kahlua2-safe Lua 5.1.

local Composer = require "PsychopatzCore/ConvoEngine/BeatComposer"
local Disclosure = require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"
local FactionIntro = require "PsychopatzCore/Actors/PsychopatzFactionIntro"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ActorIntro = PsychopatzCore.ActorIntro or {}

local ActorIntro = PsychopatzCore.ActorIntro

ActorIntro.BLUEPRINT_ID = "actor.intro"
ActorIntro.SCHEMA_VERSION = 1

local function normalizePlayerFirst(value)
    local text = Composer.Trim(value)
    if text == "" then return "" end
    return string.match(text, "^(%S+)") or text
end

local function normalizeNPCName(ctx)
    local name = Composer.Trim(ctx.disclosedName or ctx.npcName or ctx.displayName)
    if name == "" then name = "a survivor" end
    return name
end

local function volunteerChance(ctx, baseChance)
    local bonus = Disclosure.VolunteerChanceBonus(ctx.traits)
    if ctx.stance == "positive" then bonus = bonus + 15 end
    if ctx.personalitySociability == "high" then bonus = bonus + 10 end
    if ctx.stance == "negative" then return 0 end
    return math.max(0, math.min(85, (baseChance or 25) + bonus))
end

local BLUEPRINT = {
    id = ActorIntro.BLUEPRINT_ID,
    pool = "actor.intro.claim",
    maxClauses = 3,
    fallback = "I'm {npc}.",
    resolvePool = function(ctx, shape)
        if shape == "warm" or shape == "default" or shape == "blunt" then
            if ctx.channelMedium ~= "radio" then
                local r = string.lower(Composer.Trim(ctx.roleID))
                if r == "trader" or r == "merchant" or r == "merchant_trader" then
                    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
                    local dsl = ce and ce.ConvoDSL or nil
                    if dsl then
                        if type(dsl.EnsureActiveLanguage) == "function" then
                            pcall(dsl.EnsureActiveLanguage)
                        end
                        if type(dsl.EnsurePoolLoaded) == "function" then
                            dsl.EnsurePoolLoaded("actor.intro.claim.trader")
                        end
                    end
                    local cat = ce and ce.ResponseCatalog or nil
                    if cat and type(cat.GetRaw) == "function" and cat.GetRaw("actor.intro.claim.trader") then
                        return "actor.intro.claim.trader"
                    end
                end
            end
        end
        return "actor.intro.claim"
    end,

    prepare = function(ctx)
        ctx.playerFirst = normalizePlayerFirst(ctx.playerFirst or ctx.playerName or ctx.verifiedName)
        ctx.npcSpoken = normalizeNPCName(ctx)
        ctx.hasPlayerName = ctx.playerFirst ~= ""
        ctx.hasNickname = Composer.Trim(ctx.nickname) ~= ""
            and string.lower(Composer.Trim(ctx.nickname)) ~= string.lower(ctx.npcSpoken)
        ctx.hasRole = Composer.Trim(ctx.roleID) ~= ""
            and string.lower(Composer.Trim(ctx.roleID)) ~= "civilian"
            and string.lower(Composer.Trim(ctx.roleID)) ~= "survivor"
        ctx.hasFaction = Composer.Trim(ctx.factionName) ~= ""
        ctx.hasTeammate = type(ctx.teammate) == "table"
            and Composer.Trim(ctx.teammate.firstName or ctx.teammate.name) ~= ""
        ctx.canVolunteer = (ctx.stance ~= "negative") and (ctx.alreadyDisclosed ~= true)
        ctx.hasEnvHook = Composer.PickEnvHookTopic(ctx) ~= nil
        ctx.allowRepeat = ctx.alreadyDisclosed == true
        ctx.kind = tostring(ctx.kind or "identity_claim")
        return ctx
    end,

    buildTokens = function(ctx)
        local roleLabel = Composer.Trim(ctx.roleLabel)
        if roleLabel == "" then roleLabel = string.lower(Composer.Trim(ctx.roleID)) end
        return {
            player = ctx.playerFirst,
            npc = ctx.npcSpoken,
            nickname = Composer.Trim(ctx.nickname),
            role = string.lower(roleLabel),
            faction = Composer.Trim(ctx.shortName or ctx.factionName),
        }
    end,

    shapes = {
        { id = "verify_error", when = { kind = "verify_error" } },
        { id = "evasion",      when = { kind = "identity_evasion" } },
        { id = "lie",          when = { truthful = false } },
        { id = "repeat",       when = { allowRepeat = true } },
        { id = "blunt",        when = { stance = "negative" } },
        { id = "warm",         when = { stance = "positive" } },
        { id = "default" },
    },

    slots = {
        verify_error = {
            { topic = "verify_error", fallback = "I couldn't catch your name just now. Could you tell me again?" },
        },
        evasion = {
            { topic = "evasion", fallback = "Fair enough. Then I'll keep mine to myself too." },
        },
        lie = {
            { topic = "lie", fallback = "That isn't your exact name. Don't lie to me." },
        },
        repeat_ = nil,
        ["repeat"] = {
            { byAskCount = { "repeat_1", "repeat_2", "repeat_3" }, fallback = "I already told you - it's {npc}." },
        },
        blunt = {
            { topic = "accept",      requires = "hasPlayerName", fact = "identity.name", fallback = "Alright, {player}. {npc}." },
            { topic = "accept_anon", when = { hasPlayerName = false }, fact = "identity.name", fallback = "{npc}." },
        },
        warm = {
            { topic = "accept",      requires = "hasPlayerName", fact = "identity.name", fallback = "Good to meet you, {player}. I'm {npc}." },
            { topic = "accept_anon", when = { hasPlayerName = false }, fact = "identity.name", fallback = "I'm {npc}." },
            { ref = Composer.ENV_HOOK_POOL, requires = "hasEnvHook", chance = 30 },
            {
                requires = "canVolunteer",
                chance = function(ctx) return volunteerChance(ctx, 28) end,
                oneOf = {
                    { pool = "actor.intro.volunteer", topic = "nickname", requires = "hasNickname", fact = "identity.nickname", fallback = "Most folks just call me {nickname}." },
                    { pool = "actor.intro.volunteer", topic = "role",     requires = "hasRole",     fact = "role.identity",     fallback = "I handle {role} work." },
                    { ref = "faction.intro.brief",    requires = "hasFaction" },
                    { ref = "faction.companion",      requires = "hasTeammate" },
                },
            },
        },
        default = {
            { topic = "accept",      requires = "hasPlayerName", fact = "identity.name", fallback = "Okay {player}, nice to meet you. I'm {npc}." },
            { topic = "accept_anon", when = { hasPlayerName = false }, fact = "identity.name", fallback = "I'm {npc}." },
            { ref = Composer.ENV_HOOK_POOL, requires = "hasEnvHook", chance = 20 },
            {
                requires = "canVolunteer",
                chance = function(ctx) return volunteerChance(ctx, 22) end,
                oneOf = {
                    { pool = "actor.intro.volunteer", topic = "nickname", requires = "hasNickname", fact = "identity.nickname", fallback = "Most folks just call me {nickname}." },
                    { pool = "actor.intro.volunteer", topic = "role",     requires = "hasRole",     fact = "role.identity",     fallback = "I handle {role} duty." },
                    { ref = "faction.intro.brief",    requires = "hasFaction" },
                },
            },
        },
    },
}

-- Register thin reusable sub-blueprints for faction & companion volunteering.
Composer.Register("faction.intro.brief", {
    id = "faction.intro.brief",
    maxClauses = 1,
    resolvePool = function(ctx) return FactionIntro.PoolIDFor(ctx.archetypeID) end,
    buildTokens = function(ctx)
        local short = Composer.Trim(ctx.shortName)
        if short == "" then short = Composer.Trim(ctx.factionName) end
        return {
            name = Composer.Trim(ctx.factionName),
            short = short,
            spoken = short,
        }
    end,
    slots = {
        default = {
            { topic = "lead", fact = "faction.identity", fallback = "I'm with {short}." },
        },
    },
})

Composer.Register("faction.companion", {
    id = "faction.companion",
    pool = FactionIntro.COMPANION_POOL,
    maxClauses = 1,
    buildTokens = function(ctx)
        local mate = type(ctx.teammate) == "table" and ctx.teammate or {}
        return {
            teammate = Composer.Trim(mate.firstName or mate.name),
            teammate_role = string.lower(Composer.Trim(mate.roleLabel or mate.roleID or "guard")),
        }
    end,
    slots = {
        default = {
            { topic = "named", marksTeammate = true, fallback = "That's {teammate} - handles {teammate_role} duty with me." },
        },
    },
})

Composer.Register(ActorIntro.BLUEPRINT_ID, BLUEPRINT)

function ActorIntro.Compose(ctx)
    return Composer.Compose(ActorIntro.BLUEPRINT_ID, ctx)
end

return ActorIntro
