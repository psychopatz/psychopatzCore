-- ConvoEngine: hand-written
-- Unified, actor-agnostic multi-actor conversation session runtime for PsychopatzCore.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local DialogueStories = require "PsychopatzCore/ConvoEngine/DialogueStories"
local SessionMemory = require "PsychopatzCore/ConvoEngine/ConvoSessionMemory"
local SessionNLP = require "PsychopatzCore/ConvoEngine/ConvoSessionNLP"

local ConvoSession = PsychopatzCore.ConvoEngine.ConvoSession or {}
PsychopatzCore.ConvoEngine.ConvoSession = ConvoSession
local Internal = ConvoSession.Internal or {}
ConvoSession.Internal = Internal
Internal.Methods = Internal.Methods or {}

ConvoSession.VERSION = 2
ConvoSession.MAX_PARTICIPANTS = 6
ConvoSession.DEFAULT_AMBIENT_MAX_TURNS = 6
ConvoSession.RECENCY_PENALTY_LAST = 0.25
ConvoSession.RECENCY_PENALTY_PRIOR = 0.12
ConvoSession.STANCE_CONTRAST_BONUS = 0.10

local _seq = 0

require "PsychopatzCore/ConvoEngine/ConvoSession_Support"
require "PsychopatzCore/ConvoEngine/ConvoSession_Turns"
require "PsychopatzCore/ConvoEngine/ConvoSession_Choice"

local copyShallow = Internal.CopyShallow
local buildParticipantMap = Internal.BuildParticipantMap
local _mt = { __index = Internal.Methods }

function ConvoSession.Open(spec)
    spec = type(spec) == "table" and spec or {}
    local storyID = tostring(spec.storyID or "")
    if storyID == "" then return nil, "story_id_required" end

    local storiesMod = (PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueStories) or DialogueStories
    local story = storiesMod and type(storiesMod.Get) == "function" and storiesMod.Get(storyID) or nil
    if type(story) ~= "table" or type(story.choices) ~= "table" then
        return nil, "story_not_found:" .. storyID
    end

    local byID, order = buildParticipantMap(spec.participants)
    if #order < 1 then return nil, "participants_required" end

    _seq = _seq + 1
    local mode = (spec.mode == "encounter") and "encounter" or "ambient_circle"

    local working = SessionMemory.NewWorking({
        topic = spec.topic or storyID,
        subject = spec.subject,
        location = spec.location or (type(spec.tokens) == "table" and spec.tokens["scene.location"]),
        world = spec.world,
    })

    local Atmosphere = PsychopatzCore.ConvoEngine.ConvoAtmosphere
        or require "PsychopatzCore/ConvoEngine/PsychopatzConvoAtmosphere"
    local patience = (Atmosphere and type(Atmosphere.NewPatience) == "function")
        and Atmosphere.NewPatience(spec.actor, spec.context) or nil

    local openingHooks = {}
    if type(spec.openingHooks) == "table" and #spec.openingHooks > 0 then
        openingHooks = spec.openingHooks
    elseif spec.collectHooks ~= false and spec.actor ~= nil then
        local ConvoHooks = PsychopatzCore.ConvoEngine.ConvoHooks
        if type(ConvoHooks) == "table" and type(ConvoHooks.Select) == "function" then
            local rh = PsychopatzCore.Conversation and PsychopatzCore.Conversation.RepeatHistory
                or require "PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory"
            local pKey = spec.playerKey or (type(spec.context) == "table" and spec.context.playerKey) or "player:default"
            local actorID = spec.actor.id or spec.actor.actorId or "npc"
            local rhCtx = {
                characterUUID = pKey,
                playerKey = pKey,
                actorID = actorID,
                worldAgeHours = tonumber(spec.nowHours) or 0,
            }
            local hookPolicy = { maxUses = 1, scope = "pair", persist = false }
            local rawHooks = ConvoHooks.Select(spec.actor, spec.context or {}, {
                playerKey = pKey,
                maxHooks = tonumber(spec.maxHooks) or 2,
            }) or {}
            local seen = {}
            for i = 1, #rawHooks do
                local h = rawHooks[i]
                local hid = type(h) == "table" and tostring(h.id or "") or ""
                if hid ~= "" and not seen[hid] then
                    seen[hid] = true
                    local allowed = true
                    if rh and type(rh.Check) == "function" then
                        allowed = rh.Check("hook:" .. hid, hookPolicy, rhCtx) == true
                    end
                    if allowed then
                        openingHooks[#openingHooks + 1] = h
                        if rh and type(rh.Commit) == "function" then
                            rh.Commit("hook:" .. hid, hookPolicy, rhCtx, hid)
                        end
                    end
                end
            end
        end
    end

    local session = {
        id = tostring(spec.id or ("convo_session:" .. tostring(_seq))),
        storyID = storyID,
        nodeID = "start",
        mode = mode,
        status = "active",
        participants = byID,
        participantOrder = order,
        initiatorID = tostring(spec.initiatorID or order[1]),
        waitForActorID = spec.waitForActorID and tostring(spec.waitForActorID) or nil,
        timeoutMs = tonumber(spec.timeoutMs) or nil,
        maxTurns = tonumber(spec.maxTurns)
            or (mode == "ambient_circle" and ConvoSession.DEFAULT_AMBIENT_MAX_TURNS or 16),
        turnCount = 0,
        topic = tostring(spec.topic or storyID),
        subject = spec.subject and tostring(spec.subject) or nil,
        context = copyShallow(spec.context),
        tokens = copyShallow(spec.tokens),
        working = working,
        patience = patience,
        hooks = type(spec.hooks) == "table" and spec.hooks or {},
        openingHooks = openingHooks,
        lexicon = spec.lexicon,
        tokenFormatter = spec.tokenFormatter,
        _storiesMod = storiesMod,
        _story = story,
        _activeChoices = nil,
        _suspendedChoices = nil,
        nowHours = tonumber(spec.nowHours) or 0,
    }

    return setmetatable(session, _mt)
end

function Internal.Methods:TickPatience(ir, opts)
    opts = type(opts) == "table" and opts or {}
    local Atmosphere = PsychopatzCore.ConvoEngine.ConvoAtmosphere
        or require "PsychopatzCore/ConvoEngine/PsychopatzConvoAtmosphere"
    if not Atmosphere or type(Atmosphere.TickTurn) ~= "function" then
        return { level = "high", current = 8, wrapCue = nil, refused = false, closeConversation = false }
    end
    local ctx = opts.context or self.context or {}
    local actor = opts.actor or (type(ctx) == "table" and ctx.actor) or nil
    if not self.patience then
        self.patience = Atmosphere.NewPatience(actor, ctx)
    end
    local tick = Atmosphere.TickTurn(self.patience, actor, ctx, {
        isRepeat = opts.isRepeat == true,
        cost = opts.cost,
    })
    local isSmallTalk = Atmosphere.IsSmallTalkIntent(ir)
    if tick.level == "exhausted" and isSmallTalk then
        local dlg = PsychopatzCore.ConvoEngine.Dialogue or Dialogue
        if dlg and type(dlg.HasPool) == "function" and not dlg.HasPool("social.patience.exhausted") then
            pcall(require, "PsychopatzCore/Dialogue/Social/social_patience")
        end
        local refusal = (dlg and type(dlg.Select) == "function")
            and dlg.Select("social.patience.exhausted", ctx)
            or "I've got a lot on my plate - let's pick up the chatting later."
        return {
            level = tick.level,
            current = tick.current,
            wrapCue = tick.wrapCue,
            refused = true,
            refusalText = refusal,
            closeConversation = true,
        }
    end
    return {
        level = tick.level,
        current = tick.current,
        wrapCue = tick.wrapCue,
        refused = false,
        refusalText = nil,
        closeConversation = false,
    }
end

return ConvoSession
