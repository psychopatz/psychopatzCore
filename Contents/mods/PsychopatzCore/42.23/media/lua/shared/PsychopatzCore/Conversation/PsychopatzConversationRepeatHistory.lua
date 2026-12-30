-- Unified, low-memory conversation repeat/cooldown & visit-gap history owned by
-- PsychopatzCore. Shared by ProjectHoomans (PNC_ConversationHistory delegates
-- here), DynamicTrading, TopicRegistry, and any future addon mod.
--
-- Design & Memory Contract:
--   * Zero OnTick polling: O(1) lookup & lazy expiry check on worldAgeHours.
--   * Flexible repeat policy: supports `maxUses` (one-time), `oncePerDay`,
--     `cooldownHours`, `cooldownDays`, `scope` (pair/character/npc/world),
--     `persist` (false = RAM-only 0 save bytes), and `invalidateKey` (early
--     wake-up when a new market revision or rumor arrives).
--   * Auto-prunes expired cooldown entries (with no maxUses) before export/save
--     and caps live entries at MAX_ENTRIES (LRU by lastUsedWorldHour).
--   * Clears automatically on StoreManager world unmount (zero cross-save leak).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local RepeatHistory = PsychopatzCore.Conversation.RepeatHistory or {}
PsychopatzCore.Conversation.RepeatHistory = RepeatHistory

RepeatHistory.VERSION = 1
RepeatHistory.MAX_ENTRIES = 2048
RepeatHistory.VISIT_SUBJECT = "__last_visit"
RepeatHistory.SYNC_COMMAND = "ConvoRepeatSync"

RepeatHistory._entries = RepeatHistory._entries or {}
RepeatHistory._ramEntries = RepeatHistory._ramEntries or {}
RepeatHistory._dirty = RepeatHistory._dirty == true

local function copyShallow(tbl)
    if type(tbl) ~= "table" then return tbl end
    local out = {}
    for k, v in pairs(tbl) do out[k] = v end
    return out
end

local function safeToken(value)
    value = tostring(value or "")
    value = string.gsub(value, "[^%w_.:@/-]", "_")
    return value
end

local function currentWorldAgeHours(override)
    local h = tonumber(override)
    if h ~= nil and h == h then return math.max(0, h) end
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        local ok, val = pcall(sig.GetWorldAgeHours)
        if ok and tonumber(val) ~= nil then return math.max(0, tonumber(val)) end
    end
    if type(getGameTime) == "function" then
        local okGT, gt = pcall(getGameTime)
        if okGT and gt and type(gt.getWorldAgeHours) == "function" then
            local okH, val = pcall(gt.getWorldAgeHours, gt)
            if okH and tonumber(val) ~= nil then return math.max(0, tonumber(val)) end
        end
    end
    return 0
end

local function resolveCharacterKey(context)
    if type(context) ~= "table" then return "local" end
    local key = context.characterUUID or context.playerEntityKey or context.playerKey
    if key and tostring(key) ~= "" then return tostring(key) end
    local p = context.player or (type(getPlayer) == "function" and getPlayer() or nil)
    if p and type(p.getUsername) == "function" then
        local ok, name = pcall(p.getUsername, p)
        if ok and name and tostring(name) ~= "" then return tostring(name) end
    end
    return "local"
end

local function resolveActorKey(context)
    if type(context) ~= "table" then return "unknown" end
    return tostring(context.actorID or context.npcID or context.traderID or "unknown")
end

local function resolveCooldownHours(policy)
    if type(policy) ~= "table" then return nil end
    local hours = tonumber(policy.cooldownHours)
    local days = tonumber(policy.cooldownDays)
    if hours ~= nil then return math.max(0, hours) end
    if days ~= nil then return math.max(0, days * 24) end
    return nil
end

local function resolveInvalidateKey(policy, context)
    if type(policy) ~= "table" then return nil end
    local inv = policy.invalidateKey
    if type(inv) == "function" then
        local ok, val = pcall(inv, context)
        if ok and val ~= nil and tostring(val) ~= "" then return tostring(val) end
        return nil
    elseif inv ~= nil and tostring(inv) ~= "" then
        return tostring(inv)
    end
    return nil
end

local function shouldPersist(policy)
    if type(policy) ~= "table" then return true end
    if policy.persist == false then return false end
    if policy.persist == true then return true end
    if policy.maxUses ~= nil then return true end
    if policy.oncePerDay == true then return true end
    local cd = resolveCooldownHours(policy)
    return cd == nil or cd >= 12
end

-- Exact key format compatible with legacy PNC_ConversationHistory.BuildKey.
function RepeatHistory.BuildKey(scope, characterUUID, npcID, subjectID)
    scope = tostring(scope or "pair")
    if scope == "character" then
        return table.concat({ "character", safeToken(characterUUID), safeToken(subjectID) }, "|")
    end
    if scope == "npc" then
        return table.concat({ "npc", safeToken(npcID), safeToken(subjectID) }, "|")
    end
    if scope == "world" then
        return table.concat({ "world", safeToken(subjectID) }, "|")
    end
    return table.concat({
        "pair", safeToken(characterUUID), safeToken(npcID), safeToken(subjectID),
    }, "|")
end

-- Pure O(1) policy check (shared by TopicRegistry, PNC Rules.CheckRepeat, and DT).
-- Returns: allowed (bool), reason (string|nil)
function RepeatHistory.CheckRepeat(policy, entry, worldAgeHours, invalidateKey)
    if type(policy) ~= "table" then return true, nil end
    entry = type(entry) == "table" and entry or nil
    if not entry or (tonumber(entry.useCount) or 0) <= 0 then
        return true, nil
    end

    -- Early wake-up: if the domain's world signal (e.g. marketRevision or
    -- latest rumor ID) changed since the topic was last discussed, allow it!
    if invalidateKey ~= nil and tostring(invalidateKey) ~= ""
        and entry.invalidateKey ~= nil and tostring(entry.invalidateKey) ~= ""
        and tostring(entry.invalidateKey) ~= tostring(invalidateKey)
    then
        return true, "invalidated_fresh_signal"
    end

    if policy.maxUses ~= nil
        and (tonumber(entry.useCount) or 0) >= tonumber(policy.maxUses)
    then
        return false, "max_uses_reached"
    end

    local nowH = currentWorldAgeHours(worldAgeHours)
    local lastH = tonumber(entry.lastUsedWorldHour)
    if lastH ~= nil then
        if policy.oncePerDay == true
            and math.floor(lastH / 24) == math.floor(nowH / 24)
        then
            return false, "once_per_day_used"
        end
        local cdHours = resolveCooldownHours(policy)
        if cdHours ~= nil and cdHours > 0 and nowH < (lastH + cdHours) then
            return false, "cooldown_active"
        end
    end

    return true, nil
end

function RepeatHistory.Get(subjectID, policy, context)
    local scope = type(policy) == "table" and policy.scope or "pair"
    local charKey = resolveCharacterKey(context)
    local actorKey = resolveActorKey(context)
    local key = RepeatHistory.BuildKey(scope, charKey, actorKey, subjectID)
    local entry = RepeatHistory._entries[key] or RepeatHistory._ramEntries[key]
    return entry and copyShallow(entry) or nil, key
end

function RepeatHistory.Check(subjectID, policy, context)
    if type(policy) ~= "table" then return true, nil, nil end
    local entry = RepeatHistory.Get(subjectID, policy, context)
    local nowH = currentWorldAgeHours(type(context) == "table" and context.worldAgeHours or nil)
    local invKey = resolveInvalidateKey(policy, context)
    local allowed, reason = RepeatHistory.CheckRepeat(policy, entry, nowH, invKey)
    return allowed, reason, entry
end

function RepeatHistory.Commit(subjectID, policy, context, outcomeID)
    policy = type(policy) == "table" and policy or {}
    context = type(context) == "table" and context or {}
    local scope = policy.scope or "pair"
    local charKey = resolveCharacterKey(context)
    local actorKey = resolveActorKey(context)
    local key = RepeatHistory.BuildKey(scope, charKey, actorKey, subjectID)
    local persist = shouldPersist(policy)
    local store = persist and RepeatHistory._entries or RepeatHistory._ramEntries
    local entry = store[key] or { useCount = 0 }
    local nowH = currentWorldAgeHours(context.worldAgeHours)

    entry.useCount = math.max(0, tonumber(entry.useCount) or 0) + 1
    entry.lastUsedWorldHour = nowH
    if outcomeID ~= nil then
        entry.lastOutcomeID = tostring(outcomeID)
    end
    local invKey = resolveInvalidateKey(policy, context)
    if invKey ~= nil then
        entry.invalidateKey = invKey
    end
    -- Store lightweight pruning metadata so expired cooldowns strip cleanly on save
    if policy.maxUses ~= nil then
        entry.maxUses = tonumber(policy.maxUses)
    end
    local cdHours = resolveCooldownHours(policy)
    if cdHours ~= nil and cdHours > 0 then
        entry.expiresAt = nowH + cdHours
    elseif policy.oncePerDay == true then
        entry.expiresAt = (math.floor(nowH / 24) + 1) * 24
    end

    store[key] = entry
    if persist then
        RepeatHistory._dirty = true
    end
    return copyShallow(entry), key
end

function RepeatHistory.RecordVisit(characterUUID, npcID, nowHours)
    local nowH = currentWorldAgeHours(nowHours)
    local key = RepeatHistory.BuildKey("pair", characterUUID or "local", npcID or "unknown", RepeatHistory.VISIT_SUBJECT)
    local entry = RepeatHistory._entries[key] or { useCount = 0 }
    entry.useCount = (tonumber(entry.useCount) or 0) + 1
    entry.lastUsedWorldHour = nowH
    entry.expiresAt = nowH + (24 * 14) -- keep 14-day reunion memory, auto-prune older
    RepeatHistory._entries[key] = entry
    RepeatHistory._dirty = true
    return entry
end

function RepeatHistory.GetLastVisitGapHours(characterUUID, npcID, nowHours)
    local key = RepeatHistory.BuildKey("pair", characterUUID or "local", npcID or "unknown", RepeatHistory.VISIT_SUBJECT)
    local entry = RepeatHistory._entries[key]
    if not entry or entry.lastUsedWorldHour == nil then return nil end
    local nowH = currentWorldAgeHours(nowHours)
    return math.max(0, nowH - (tonumber(entry.lastUsedWorldHour) or 0))
end

local function compareRowsByTimestampAsc(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return tostring(a.key) < tostring(b.key)
end

-- Auto-prunes expired cooldown entries (preserving maxUses entries) and enforces
-- MAX_ENTRIES LRU cap so persisted ModStorage stays tiny even on 100-day saves.
function RepeatHistory.ExportPrunedEntries(nowHours)
    local nowH = currentWorldAgeHours(nowHours)
    local kept = {}
    local rows = {}
    for k, entry in pairs(RepeatHistory._entries) do
        if type(entry) == "table" then
            local hasMaxUses = tonumber(entry.maxUses) ~= nil
            local exp = tonumber(entry.expiresAt)
            local expired = (not hasMaxUses) and (exp ~= nil) and (nowH > 0) and (nowH >= exp)
            if not expired then
                kept[k] = copyShallow(entry)
                rows[#rows + 1] = { key = k, at = tonumber(entry.lastUsedWorldHour) or 0 }
            end
        end
    end
    if #rows > RepeatHistory.MAX_ENTRIES then
        PC_Util.sort(rows, compareRowsByTimestampAsc)
        for i = 1, #rows - RepeatHistory.MAX_ENTRIES do
            kept[rows[i].key] = nil
        end
    end
    return kept
end

function RepeatHistory.SeedEntries(entries, merge)
    if merge ~= true then
        RepeatHistory._entries = {}
    end
    if type(entries) == "table" then
        for k, v in pairs(entries) do
            if type(v) == "table" then
                RepeatHistory._entries[tostring(k)] = copyShallow(v)
            end
        end
    end
    RepeatHistory._dirty = false
    return true
end

function RepeatHistory.IsDirty()
    return RepeatHistory._dirty == true
end

function RepeatHistory.ClearDirty()
    RepeatHistory._dirty = false
end

-- Collects only the compact subset of entries relevant to a specific (player, actor)
-- pair for lightweight SP/MP sync when opening a conversation.
function RepeatHistory.CollectForActor(characterUUID, npcID, nowHours)
    local nowH = currentWorldAgeHours(nowHours)
    local pairPrefix = "pair|" .. safeToken(characterUUID) .. "|" .. safeToken(npcID) .. "|"
    local npcPrefix = "npc|" .. safeToken(npcID) .. "|"
    local out = {}
    local count = 0
    for k, entry in pairs(RepeatHistory._entries) do
        if type(entry) == "table"
            and (string.sub(k, 1, #pairPrefix) == pairPrefix
                or string.sub(k, 1, #npcPrefix) == npcPrefix)
        then
            local hasMaxUses = tonumber(entry.maxUses) ~= nil
            local exp = tonumber(entry.expiresAt)
            if hasMaxUses or exp == nil or nowH <= 0 or nowH < exp then
                out[k] = copyShallow(entry)
                count = count + 1
            end
        end
    end
    return out, count
end

function RepeatHistory.ApplyClientSync(entries)
    if type(entries) ~= "table" then return 0 end
    local applied = 0
    for k, v in pairs(entries) do
        if type(v) == "table" then
            RepeatHistory._entries[tostring(k)] = copyShallow(v)
            applied = applied + 1
        end
    end
    return applied
end

function RepeatHistory.SyncPairToPlayer(player, characterUUID, npcID, nowHours)
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if not player or not transport or type(transport.SendToClient) ~= "function" then
        return false
    end
    local entries, count = RepeatHistory.CollectForActor(characterUUID, npcID, nowHours)
    if count <= 0 then return false end
    return transport.SendToClient(player, "PsychopatzCore", RepeatHistory.SYNC_COMMAND, {
        entries = entries,
    }) == true
end

function RepeatHistory.Reset()
    RepeatHistory._entries = {}
    RepeatHistory._ramEntries = {}
    RepeatHistory._dirty = false
end

-- Register unmount cleanup once so save switching never leaks repeat cooldowns.
do
    local okSM, StoreManager = pcall(require, "PsychopatzCore/Storage/PsychopatzStoreManager")
    if okSM and type(StoreManager) == "table"
        and type(StoreManager.registerUnmountCallback) == "function"
        and not RepeatHistory._unmountRegistered
    then
        RepeatHistory._unmountRegistered = true
        StoreManager.registerUnmountCallback("core.conversation_repeat_history", function()
            RepeatHistory.Reset()
        end)
    end
end

-- Client listener for pair-scoped server sync (MP / reload parity).
if Events and Events.OnServerCommand and type(Events.OnServerCommand.Add) == "function"
    and not RepeatHistory._syncListenerRegistered
then
    RepeatHistory._syncListenerRegistered = true
    Events.OnServerCommand.Add(function(module, command, args)
        if module == "PsychopatzCore" and command == RepeatHistory.SYNC_COMMAND
            and type(args) == "table" and type(args.entries) == "table"
        then
            RepeatHistory.ApplyClientSync(args.entries)
        end
    end)
end

return RepeatHistory
