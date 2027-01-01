-- Client-side unified facial animation facade for PsychopatzCore.Performance.Facial.
-- Owns settings gates, fail-closed managed-body ownership guards, HumanVisual overlay
-- helpers, portrait registry, voice-event reflex hooks, and activity registration.
-- Delegates the 3D world tick / activity / player observer loop to
-- PsychopatzPerformanceFacial_World.lua. 100% pure Lua / Kahlua2-safe.

local Catalog = require "PsychopatzCore/Performance/PsychopatzFacialCatalog"
local Packs = require "PsychopatzCore/Performance/PsychopatzFacialPacks"
local VoicePlayback = require "PsychopatzCore/Voice/PsychopatzVoicePlayback"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = rawget(PsychopatzCore, "Performance") or {}
PsychopatzCore.Performance.Facial = rawget(PsychopatzCore.Performance, "Facial") or {}

local Facial = PsychopatzCore.Performance.Facial
Facial.Internal = rawget(Facial, "Internal") or {}
local I = Facial.Internal

Facial.VERSION = 2
Facial.TICK_ID = "pc.performance_facial"
Facial.TICK_INTERVAL_MS = 60
Facial.MAX_SPEAK_DIST_SQ = 10 * 10
Facial.MAX_BLINK_DIST_SQ = 7 * 7
Facial.MAX_IDLE_BLINK_NPCS = 4
Facial.MAX_WORLD_FACE_UPDATES_PER_FRAME = 2
Facial.MAX_SPEAK_ZOOM = 1.25
Facial.MAX_BLINK_ZOOM = 1.05
Facial.OCCLUSION_TTL_MS = 2500
Facial.PLAYER_OBSERVE_INTERVAL_MS = 180

local MANAGED_BODY_GUARDS = {}
local MANAGED_BODY_GUARD_ORDER = {}
local BODY_PROVIDERS = {}
local BODY_PROVIDER_ORDER = {}
local ACTIVE_PORTRAITS = {}

local tickInstalled = false
local voiceHookInstalled = false
local resetHookInstalled = false
local cachedSpongieChecked = false
local cachedSpongieActive = false
local blinkSeedSeq = 0

local METRICS = {
    worldBlits = 0,
    worldDeferredCap = 0,
    reflexesTriggered = 0,
    speechesStarted = 0,
    activitiesStarted = 0,
    occlusionCacheHits = 0,
    occlusionCacheMisses = 0,
}

local function nowMs(explicit)
    if explicit ~= nil then return tonumber(explicit) or 0 end
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function isServerOnly()
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if role and type(role.HasLocalClient) == "function" then
        return not role.HasLocalClient()
    end
    return type(isServer) == "function" and isServer() == true
        and not (type(isClient) == "function" and isClient() == true)
end

local function isSpongieActive()
    if cachedSpongieChecked then return cachedSpongieActive end
    cachedSpongieChecked = true
    local mods = getActivatedMods and getActivatedMods() or nil
    if mods and type(mods.contains) == "function" then
        cachedSpongieActive = mods:contains("SpongieAnimatedFaces") == true
            or mods:contains("SPNAnimatedFaces") == true
    end
    return cachedSpongieActive
end

local function getFacialSettings()
    local fs = PsychopatzCore and rawget(PsychopatzCore, "FacialSettings") or nil
    if type(fs) == "table" then return fs end
    local ok, mod = pcall(require, "PsychopatzCore/UI/PsychopatzFacialSettings")
    if ok and type(mod) == "table" then return mod end
    return PsychopatzCore and rawget(PsychopatzCore, "FacialSettings") or nil
end

local function localPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then
        local ok, p = pcall(getPlayer)
        if ok and p then return p end
    end
    return nil
end

local function nextBlinkDelayMs(fSpec)
    blinkSeedSeq = blinkSeedSeq + 1
    local lo = tonumber(fSpec and fSpec.blinkMinMs) or 2600
    local hi = tonumber(fSpec and fSpec.blinkMaxMs) or 5200
    if hi <= lo then return lo end
    local frac
    if type(ZombRand) == "function" then
        frac = ZombRand(1000) / 1000.0
    else
        frac = ((blinkSeedSeq * 2654435761) % 1000) / 1000.0
    end
    return lo + math.floor((hi - lo) * frac)
end

-- Settings & Compatibility Queries
function Facial.IsSpongieActive() return isSpongieActive() end

function Facial.IsEnabled()
    local fs = getFacialSettings()
    return (not fs or type(fs.IsEnabled) ~= "function") and true or (fs.IsEnabled() == true)
end

function Facial.IsPortraitFacesEnabled()
    local fs = getFacialSettings()
    return (not fs or type(fs.IsPortraitFacesEnabled) ~= "function") and true or (fs.IsPortraitFacesEnabled() == true)
end

function Facial.IsWorldNPCFacesEnabled()
    local fs = getFacialSettings()
    return (not fs or type(fs.IsWorldNPCFacesEnabled) ~= "function") and true or (fs.IsWorldNPCFacesEnabled() == true)
end

function Facial.IsPlayerFaceEnabled()
    local fs = getFacialSettings()
    return (not fs or type(fs.IsPlayerFaceEnabled) ~= "function") and true or (fs.IsPlayerFaceEnabled() == true)
end

function Facial.IsWorldFacesEnabled()
    return Facial.IsWorldNPCFacesEnabled() or Facial.IsPlayerFaceEnabled()
end

function Facial.GetSettingsSummary()
    local fs = getFacialSettings()
    local summary = (fs and type(fs.GetSummary) == "function") and fs.GetSummary() or {
        enabled = true,
        portraitFaces = true,
        worldNpcFaces = true,
        playerFace = true,
    }
    summary.spongieYield = isSpongieActive()
    return summary
end

-- Pluggable Self-Contained Ownership Guards & Providers
function Facial.RegisterManagedBodyGuard(id, predicateFn)
    local key = tostring(id or "")
    if key == "" or type(predicateFn) ~= "function" then return false end
    if not MANAGED_BODY_GUARDS[key] then
        MANAGED_BODY_GUARD_ORDER[#MANAGED_BODY_GUARD_ORDER + 1] = key
    end
    MANAGED_BODY_GUARDS[key] = predicateFn
    return true
end

function Facial.UnregisterManagedBodyGuard(id)
    local key = tostring(id or "")
    if not MANAGED_BODY_GUARDS[key] then return false end
    MANAGED_BODY_GUARDS[key] = nil
    for i = #MANAGED_BODY_GUARD_ORDER, 1, -1 do
        if MANAGED_BODY_GUARD_ORDER[i] == key then
            table.remove(MANAGED_BODY_GUARD_ORDER, i)
            break
        end
    end
    return true
end

function Facial.IsManagedWorldBody(body)
    if not body then return false end
    for i = 1, #MANAGED_BODY_GUARD_ORDER do
        local fn = MANAGED_BODY_GUARDS[MANAGED_BODY_GUARD_ORDER[i]]
        if type(fn) == "function" then
            local ok, matched = pcall(fn, body)
            if ok and matched == true then return true end
        end
    end
    return false
end

function Facial.IsEligibleWorldBody(body)
    if not body then return false, "no_body" end
    if not Facial.IsEnabled() then return false, "master_disabled" end
    local p = localPlayer()
    local isLocal = (p ~= nil and body == p)
    if not isLocal and type(body.isLocalPlayer) == "function" then
        local okLP, resLP = pcall(body.isLocalPlayer, body)
        if okLP and resLP == true then isLocal = true end
    end
    if isLocal then
        if not Facial.IsPlayerFaceEnabled() then return false, "player_disabled" end
        if isSpongieActive() then return false, "spongie_active" end
        return true, "local_player"
    end
    if not Facial.IsWorldNPCFacesEnabled() then return false, "world_npc_disabled" end
    if not Facial.IsManagedWorldBody(body) then return false, "unmanaged_body" end
    return true, "managed_npc"
end

function Facial.RegisterWorldBodyProvider(id, fn)
    local key = tostring(id or "")
    if key == "" or type(fn) ~= "function" then return false end
    if not BODY_PROVIDERS[key] then BODY_PROVIDER_ORDER[#BODY_PROVIDER_ORDER + 1] = key end
    BODY_PROVIDERS[key] = fn
    return true
end

function Facial.UnregisterWorldBodyProvider(id)
    local key = tostring(id or "")
    if not BODY_PROVIDERS[key] then return false end
    BODY_PROVIDERS[key] = nil
    for i = #BODY_PROVIDER_ORDER, 1, -1 do
        if BODY_PROVIDER_ORDER[i] == key then table.remove(BODY_PROVIDER_ORDER, i) end
    end
    return true
end

function Facial.RegisterActivity(id, spec, opts)
    return Packs.RegisterActivity(id, spec, opts)
end

function Facial.RegisterSceneActivity(scenePattern, activityID)
    return Packs.RegisterSceneActivity(scenePattern, activityID)
end

function Facial.RegisterPortrait(panel)
    if type(panel) ~= "table" then return false end
    for i = 1, #ACTIVE_PORTRAITS do
        if ACTIVE_PORTRAITS[i] == panel then return true end
    end
    ACTIVE_PORTRAITS[#ACTIVE_PORTRAITS + 1] = panel
    return true
end

function Facial.UnregisterPortrait(panel)
    for i = #ACTIVE_PORTRAITS, 1, -1 do
        if ACTIVE_PORTRAITS[i] == panel then table.remove(ACTIVE_PORTRAITS, i) end
    end
    return true
end

-- Shared HumanVisual Overlay Helpers (zero mesh rebuild)
local function copyHeadBloodAndDirt(itemVisual, humanVisual)
    if not itemVisual or not humanVisual or not BloodBodyPartType or not BloodBodyPartType.Head then
        return
    end
    local head = BloodBodyPartType.Head
    if type(humanVisual.getBlood) == "function" and type(itemVisual.setBlood) == "function" then
        pcall(itemVisual.setBlood, itemVisual, head, humanVisual:getBlood(head))
    end
    if type(humanVisual.getDirt) == "function" and type(itemVisual.setDirt) == "function" then
        pcall(itemVisual.setDirt, itemVisual, head, humanVisual:getDirt(head))
    end
end

local function findOrAddBodyVisual(humanVisual, itemType)
    if not humanVisual or not itemType or itemType == "" then return nil end
    if type(humanVisual.getBodyVisuals) == "function" then
        local okL, list = pcall(humanVisual.getBodyVisuals, humanVisual)
        if okL and list and type(list.size) == "function" and type(list.get) == "function" then
            local count = tonumber(list:size()) or 0
            for i = 0, count - 1 do
                local iv = list:get(i)
                if iv and type(iv.getItemType) == "function" and iv:getItemType() == itemType then
                    return iv
                end
            end
        end
    end
    if type(humanVisual.addBodyVisualFromItemType) == "function" then
        local okA, added = pcall(humanVisual.addBodyVisualFromItemType, humanVisual, itemType)
        if okA and added then return added end
    end
    return nil
end

local function removeBodyVisualSafe(humanVisual, itemType)
    if not humanVisual or not itemType or itemType == "" then return false end
    if type(humanVisual.removeBodyVisualFromItemType) == "function" then
        local ok, removed = pcall(humanVisual.removeBodyVisualFromItemType, humanVisual, itemType)
        return ok and removed ~= nil
    end
    return false
end

local function applySingleLayer(humanVisual, activeSlotMap, layerKey, spec)
    local prevType = activeSlotMap[layerKey]
    if not spec or not spec.itemType then
        if prevType then
            activeSlotMap[layerKey] = nil
            return removeBodyVisualSafe(humanVisual, prevType)
        end
        return false
    end
    local changed = false
    if prevType and prevType ~= spec.itemType then
        if removeBodyVisualSafe(humanVisual, prevType) then changed = true end
    end
    local iv = findOrAddBodyVisual(humanVisual, spec.itemType)
    if not iv then return changed end
    activeSlotMap[layerKey] = spec.itemType
    local texIdx = tonumber(spec.textureIndex) or 0
    if type(iv.getBaseTexture) ~= "function" or iv:getBaseTexture() ~= texIdx then
        if type(iv.setBaseTexture) == "function" then iv:setBaseTexture(texIdx) end
        if type(iv.setTextureChoice) == "function" then iv:setTextureChoice(texIdx) end
        changed = true
    end
    copyHeadBloodAndDirt(iv, humanVisual)
    return changed
end

function Facial.ApplyResolvedToHumanVisual(humanVisual, activeSlotMap, resolved)
    if not humanVisual or type(activeSlotMap) ~= "table" then return false end
    local changed = false
    if applySingleLayer(humanVisual, activeSlotMap, "upper", resolved and resolved.upper or nil) then changed = true end
    if applySingleLayer(humanVisual, activeSlotMap, "blink", resolved and resolved.blink or nil) then changed = true end
    if applySingleLayer(humanVisual, activeSlotMap, "mouth", resolved and resolved.mouth or nil) then changed = true end
    return changed
end

function Facial.StripAllFromHumanVisual(humanVisual, activeSlotMap)
    if not humanVisual then return false end
    local changed = false
    if type(activeSlotMap) == "table" then
        for _, layerKey in ipairs({ "upper", "blink", "mouth" }) do
            local prevType = activeSlotMap[layerKey]
            if prevType then
                if removeBodyVisualSafe(humanVisual, prevType) then changed = true end
                activeSlotMap[layerKey] = nil
            end
        end
    end
    for _, gender in ipairs({ "male", "female" }) do
        local map = Catalog.ITEM_TYPES[gender]
        for _, layerKey in ipairs({ "upper", "blink", "mouth" }) do
            if removeBodyVisualSafe(humanVisual, map[layerKey]) then changed = true end
        end
    end
    return changed
end

I.nowMs = nowMs
I.isServerOnly = isServerOnly
I.isSpongieActive = isSpongieActive
I.localPlayer = localPlayer
I.nextBlinkDelayMs = nextBlinkDelayMs
I.METRICS = METRICS
I.BODY_PROVIDERS = BODY_PROVIDERS
I.BODY_PROVIDER_ORDER = BODY_PROVIDER_ORDER
I.ACTIVE_PORTRAITS = ACTIVE_PORTRAITS

require "PsychopatzCore/Performance/PsychopatzPerformanceFacial_World"

local function onVoicePlayed(info)
    if type(info) ~= "table" then return end
    local ev = info.voiceEvent or info.soundOrEvent
    local reflexID = Catalog.ResolveReflexForVoice(ev)
    if reflexID then
        Facial.TriggerReflexForActor(info.actorID, info.body, reflexID, { now = info.now })
        return
    end
    if type(ev) == "string" and string.lower(ev) == "action.smoke" and info.body then
        Facial.SetBodyActivity(info.body, "smoke", { now = info.now })
    end
end

local function ensureHooks()
    if isServerOnly() then return end
    if not tickInstalled then
        local okT, tickBus = pcall(require, "PsychopatzCore/Events/PC_TickBus")
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (okT and type(tickBus) == "table" and tickBus.TickBus) or nil
        if tickBus and type(tickBus.Subscribe) == "function" then
            tickBus.Subscribe(Facial.TICK_ID, Facial.Tick, { priority = 120, safeBoundary = true })
            tickInstalled = true
        end
    end
    if not voiceHookInstalled then
        local pb = VoicePlayback or (PsychopatzCore and PsychopatzCore.Voice and PsychopatzCore.Voice.Playback) or nil
        if pb and type(pb.RegisterPlayedHook) == "function" then
            pb.RegisterPlayedHook("core.performance_facial", onVoicePlayed)
            voiceHookInstalled = true
        end
    end
    if not resetHookInstalled then
        local okR, rtReset = pcall(require, "PsychopatzCore/ConvoEngine/ConvoRuntimeReset")
        rtReset = (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.RuntimeReset)
            or (okR and type(rtReset) == "table" and rtReset) or nil
        if rtReset and type(rtReset.Register) == "function" then
            rtReset.Register("core.performance_facial", Facial.Reset)
            resetHookInstalled = true
        end
    end
end

Facial.EnsureHooks = ensureHooks
ensureHooks()

return Facial
