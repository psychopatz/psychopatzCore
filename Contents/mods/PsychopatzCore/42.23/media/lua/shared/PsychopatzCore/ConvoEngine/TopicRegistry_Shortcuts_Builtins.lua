-- Built-in Core dynamic shortcut providers for TopicRegistry_Shortcuts (Boy-Scout <= 95 LOC).
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local TopicRegistry = ConvoEngine.TopicRegistry

TopicRegistry.RegisterShortcutProvider("core.qud_answers", {
    owner = "PsychopatzCore",
    priority = 100,
    surfaces = { "root", "inline", "radio" },
    matches = function(ctx)
        local wm = type(ctx) == "table" and ctx.workingMemory or nil
        return type(wm) == "table" and type(wm.activeQUD) == "table"
            and (tonumber(wm.activeQUD.ttlTurns) or 0) > 0
            and type(wm.activeQUD.choices) == "table" and #wm.activeQUD.choices > 0
    end,
    collect = function(ctx)
        local q = ctx.workingMemory.activeQUD
        local out = {}
        local cap = math.min(3, #q.choices)
        for i = 1, cap do
            local ch = q.choices[i]
            if type(ch) == "table" then
                out[#out + 1] = {
                    id = ch.id or ("qud." .. tostring(i)),
                    label = tostring(ch.label or ch.utterance or ""),
                    text = tostring(ch.label or ch.utterance or ""),
                    utterance = tostring(ch.utterance or ch.label or ""),
                    band = "urgent",
                    salience = 100 - i,
                    variant = ch.variant or "primary",
                    semanticKey = "QUD:" .. tostring(q.kind or "ACTIVE") .. ":" .. tostring(ch.id or i),
                }
            end
        end
        return out
    end,
})

TopicRegistry.RegisterShortcutProvider("core.convo_hooks", {
    owner = "PsychopatzCore",
    priority = 95,
    matches = function(ctx)
        return type(ctx.activeConvoHook) == "table" or (type(ctx.convoHooks) == "table" and #ctx.convoHooks > 0)
    end,
    collect = function(ctx)
        local hooks = ConvoEngine.ConvoHooks
        if not hooks or type(hooks.BuildFollowUpChoice) ~= "function" then return nil end
        local list = type(ctx.convoHooks) == "table" and ctx.convoHooks or { ctx.activeConvoHook }
        local ch = hooks.BuildFollowUpChoice(list)
        if not ch then return nil end
        ch.band = "urgent"
        ch.salience = 92
        ch.variant = "warning"
        ch.semanticKey = "HOOK:" .. tostring(ch.id)
        return { ch }
    end,
})

TopicRegistry.RegisterShortcutProvider("core.social_inquiry", {
    owner = "PsychopatzCore",
    priority = 60,
    matches = function(ctx)
        return type(ctx.discoveredPeers) == "table" and #ctx.discoveredPeers > 0
    end,
    collect = function(ctx)
        local inq = ConvoEngine.CoreSocialInquiry
        if not inq or type(inq.BuildChoices) ~= "function" then return nil end
        return inq.BuildChoices(ctx)
    end,
})

TopicRegistry.RegisterShortcutProvider("core.trade_registry", {
    owner = "PsychopatzCore",
    priority = 55,
    matches = function(ctx)
        return ctx.isTrader == true or ctx.canTrade == true
    end,
    collect = function(ctx)
        local reg = PsychopatzCore.Actors and PsychopatzCore.Actors.TradeRegistry
        if not reg or type(reg.BuildShortcuts) ~= "function" then return nil end
        return reg.BuildShortcuts(ctx)
    end,
})

return true
