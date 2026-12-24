-- Priority-ordered Actor Trade & Barter Provider Registry for PsychopatzCore.
--
-- Decouples conversation/UI trade entrypoints from individual mods:
--   * Priority 100: DynamicTrading dedicated merchant (`dt.merchant`)
--   * Priority  90: DynamicTrading caravan guard referral (`dt.caravan_guard_referral`)
--   * Priority  50: ProjectHoomans grounded survivor barter (`pnc.survivor_barter`)
--   * Priority 60-95: Any future addon mod (fixers, quartermasters, etc.)
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"

local TradeRegistry = {}

TradeRegistry.SCHEMA_VERSION = 1
TradeRegistry.MAX_PROVIDERS = 32
TradeRegistry.providers = TradeRegistry.providers or {}
TradeRegistry.revision = tonumber(TradeRegistry.revision) or 0

local function sortProviderDesc(a, b)
    local pa = tonumber(a.priority) or 50
    local pb = tonumber(b.priority) or 50
    if pa ~= pb then return pa > pb end
    return tostring(a.id) < tostring(b.id)
end

local function validID(value)
    return type(value) == "string"
        and #value > 0
        and #value <= 128
        and string.match(value, "^[%w_%-%.:]+$") ~= nil
end

local function countMap(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

function TradeRegistry.Register(providerID, spec)
    if not validID(providerID) then
        return false, "trade_provider_id_invalid"
    end
    if type(spec) ~= "table" or type(spec.matches) ~= "function" then
        return false, "trade_provider_matches_required"
    end
    if not TradeRegistry.providers[providerID]
        and countMap(TradeRegistry.providers) >= TradeRegistry.MAX_PROVIDERS
    then
        return false, "trade_provider_capacity"
    end

    TradeRegistry.providers[providerID] = {
        id = providerID,
        kind = Util.text(spec.kind, "barter"), -- "merchant" | "referral" | "barter" | custom
        label = Util.text(spec.label, providerID),
        ownerMod = Util.text(spec.ownerMod, "PsychopatzCore"),
        priority = math.floor(tonumber(spec.priority) or 50),
        matches = spec.matches,
        open = type(spec.open) == "function" and spec.open or nil,
        buildChoice = type(spec.buildChoice) == "function" and spec.buildChoice or nil,
        buildSnapshot = type(spec.buildSnapshot) == "function" and spec.buildSnapshot or nil,
        execute = type(spec.execute) == "function" and spec.execute or nil,
    }
    TradeRegistry.revision = TradeRegistry.revision + 1
    return true, "registered"
end

function TradeRegistry.Unregister(providerID)
    if not validID(providerID) or not TradeRegistry.providers[providerID] then
        return false, "trade_provider_not_found"
    end
    TradeRegistry.providers[providerID] = nil
    TradeRegistry.revision = TradeRegistry.revision + 1
    return true
end

function TradeRegistry.List()
    local list = {}
    for _, p in pairs(TradeRegistry.providers) do
        list[#list + 1] = p
    end
    PCUtil.sort(list, sortProviderDesc)
    return list
end

-- Resolves the highest-priority trade provider matching `actorContext`.
function TradeRegistry.ResolveForActor(actorContext)
    local list = TradeRegistry.List()
    for i = 1, #list do
        local p = list[i]
        local ok, matched, meta = pcall(p.matches, actorContext)
        if ok and matched == true then
            return p, meta
        end
    end
    return nil, "no_matching_trade_provider"
end

function TradeRegistry.OpenForActor(actorContext, options)
    local provider, meta = TradeRegistry.ResolveForActor(actorContext)
    if not provider then return false, meta or "no_matching_trade_provider" end
    if type(provider.open) ~= "function" then
        return false, "trade_provider_open_unavailable", provider.id
    end
    local ok, opened, detail = pcall(provider.open, actorContext, options or {}, meta)
    if not ok then return false, tostring(opened), provider.id end
    return opened, detail, provider.id
end

function TradeRegistry.DescribeActor(actorContext)
    local provider, meta = TradeRegistry.ResolveForActor(actorContext)
    if not provider then
        return { matched = false, providerID = nil, kind = nil }
    end
    return {
        matched = true,
        providerID = provider.id,
        kind = provider.kind,
        label = provider.label,
        priority = provider.priority,
        ownerMod = provider.ownerMod,
        meta = type(meta) == "table" and Util.clone(meta) or meta,
    }
end

function TradeRegistry.ResetForTests()
    TradeRegistry.providers = {}
    TradeRegistry.revision = TradeRegistry.revision + 1
end

return TradeRegistry
