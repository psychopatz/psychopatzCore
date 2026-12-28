-- Closed-end interactive story engine backed by PsychopatzCore.ConvoEngine.Dialogue.
-- Guarantees acyclic finite-depth trees (HARD_MAX_DEPTH = 4), terminating leaves,
-- and bounded effects routed through ActorSocialAuthority. Kahlua2-safe Lua 5.1.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Director = require "PsychopatzCore/ConvoEngine/ConversationDirector"
local Disclosure = require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.DialogueStories = PsychopatzCore.ConvoEngine.DialogueStories or {}

local Stories = PsychopatzCore.ConvoEngine.DialogueStories
local Internal = Stories.Internal or {}
Stories.Internal = Internal

Stories.SCHEMA_VERSION = 1
Stories.DEFAULT_MAX_DEPTH = 3
Stories.HARD_MAX_DEPTH = 4
Stories.DEFAULT_COOLDOWN_MS = 120000

Stories.EFFECT_BOUNDS = {
    approval = { stat = "approval", min = -10, max = 10 },
    trust = { stat = "trust", min = -10, max = 10 },
    respect = { stat = "respect", min = -10, max = 10 },
    familiarity = { stat = "familiarity", min = 0, max = 10 },
    morale = { stat = "morale", min = -10, max = 10 },
    tradeDiscount = { action = "TRADE_DISCOUNT", min = -15, max = 15 },
    tradeMarkup = { action = "TRADE_MARKUP", min = -15, max = 15 },
}

Stories.ALLOWED_ACTIONS = {
    trade = true,
    follow = true,
    stay = true,
    wait = true,
    camp = true,
    guard_perimeter = true,
    walk_away = true,
    share_gossip = true,
    bond_milestone_check = true,
    escalate_rivalry = true,
    mend_estrangement = true,
    summon_caravan = true,
    offer_supply = true,
    recruit_pitch = true,
    social_hug = true,
    social_kiss = true,
    social_kiss_forehead = true,
}

Stories._stories = Stories._stories or {}
Stories._fragments = Stories._fragments or {}
Stories._actionHandlers = Stories._actionHandlers or {}
Stories._actionSpecs = Stories._actionSpecs or {}
Stories._diagnostics = Stories._diagnostics or { errors = {}, warnings = {} }

function Internal.Diag(kind, msg)
    local list = (kind == "error") and Stories._diagnostics.errors or Stories._diagnostics.warnings
    if #list < 128 then list[#list + 1] = tostring(msg) end
    if print and kind == "error" then
        print("[PsychopatzCore][DialogueStories][ERROR] " .. tostring(msg))
    end
end

local diag = Internal.Diag

function Internal.ClampEffects(raw)
    if type(raw) ~= "table" then return nil end
    local out = {}
    local any = false
    for k, v in pairs(raw) do
        local spec = Stories.EFFECT_BOUNDS[k]
        local n = tonumber(v)
        if spec and n ~= nil then
            if n < spec.min then n = spec.min end
            if n > spec.max then n = spec.max end
            out[k] = n
            any = true
        elseif not spec then
            diag("warning", "unknown story effect '" .. tostring(k) .. "' ignored")
        end
    end
    return any and out or nil
end

function Stories.RegisterAction(actionID, spec)
    local key = tostring(actionID or "")
    if key == "" then return false, "action_id_required" end
    spec = type(spec) == "table" and spec or {}
    Stories.ALLOWED_ACTIONS[key] = true
    Stories._actionSpecs[key] = {
        id = key,
        owner = tostring(spec.owner or "core"),
        allowInAutonomous = spec.allowInAutonomous ~= false,
    }
    if type(spec.handler) == "function" then
        Stories._actionHandlers[key] = spec.handler
    end
    return true, key
end

function Stories.RegisterEffect(effectID, spec)
    local key = tostring(effectID or "")
    if key == "" or type(spec) ~= "table" then return false, "invalid_effect_spec" end
    local minVal = tonumber(spec.min)
    local maxVal = tonumber(spec.max)
    if minVal == nil or maxVal == nil or minVal > maxVal then
        return false, "invalid_effect_bounds"
    end
    Stories.EFFECT_BOUNDS[key] = {
        stat = spec.stat,
        action = spec.action,
        min = minVal,
        max = maxVal,
        applyFn = type(spec.applyFn) == "function" and spec.applyFn or nil,
    }
    return true, key
end

function Stories.DefineFragment(fragmentID, choices)
    local id = tostring(fragmentID or "")
    if id == "" or type(choices) ~= "table" or #choices == 0 then
        diag("error", "invalid fragment: " .. id)
        return false, "invalid_fragment"
    end
    Stories._fragments[id] = choices
    return true, id
end

function Stories.GetFragment(fragmentID)
    return Stories._fragments[tostring(fragmentID or "")]
end

function Stories.RegisterActionHandler(actionID, fn)
    local key = tostring(actionID or "")
    if key == "" then return false, "action_id_required" end
    if type(fn) ~= "function" then
        return false, "action_handler_must_be_function"
    end
    if not Stories.ALLOWED_ACTIONS[key] then
        Stories.RegisterAction(key, { handler = fn })
        return true, key
    end
    Stories._actionHandlers[key] = fn
    return true, key
end

function Stories.ExecuteAction(actionID, actorID, targetKey, ctx, opts)
    local key = tostring(actionID or "")
    if key == "" or not Stories.ALLOWED_ACTIONS[key] then
        return false, "unknown_story_action"
    end
    local handler = Stories._actionHandlers[key]
    if type(handler) ~= "function" then
        return false, "action_handler_not_registered"
    end
    local ok, res, detail = pcall(handler, actorID, targetKey, ctx, opts)
    if not ok then
        diag("error", "story action '" .. key .. "' failed: " .. tostring(res))
        return false, tostring(res)
    end
    return res ~= false, detail or res
end

function Stories.Get(storyID)
    return Stories._stories[tostring(storyID or "")]
end

function Stories.List()
    local ids = {}
    for id in pairs(Stories._stories) do ids[#ids + 1] = id end
    Util.sort(ids)
    return ids
end

local _deps = { Dialogue, Director, Disclosure, SocialBonds }
require "PsychopatzCore/ConvoEngine/DialogueStories_Compile"
require "PsychopatzCore/ConvoEngine/DialogueStories_Runtime"
require "PsychopatzCore/ConvoEngine/DialogueStories_Runners"

return Stories
