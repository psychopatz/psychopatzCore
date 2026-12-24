-- Page navigation and app/contact actions for the Radio OS window.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Text = require
    "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"
local Window = OS.Window

function Window:beginPowerTransition(powered)
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    self._lastPoweredVisual = powered == true
    if not now then
        self._powerAnim = nil
        return
    end
    self._powerAnim = {
        mode = powered and "on" or "off",
        startMs = now,
        durationMs = powered and 240 or 220,
    }
end

local syncDeviceState

function Window:isDeviceBroken()
    local device = self.context and (self.context.device or self.context.activatedDevice) or nil
    if not device then return false end
    local durability = PsychopatzCore and PsychopatzCore.ItemDurability or nil
    if not durability or type(durability.Get) ~= "function" then return false end
    local info = durability.Get(device)
    if not info then return false end
    self.context.conditionRatio = info.ratio
    self.context.condition = info.current
    self.context.conditionMax = info.max
    return info.broken == true or (tonumber(info.current) or 1) <= 0
end

function Window:enforceBrokenState(showToast)
    local data = self.context and self.context.deviceData or nil
    if data and type(data.setIsTurnedOn) == "function" then
        pcall(data.setIsTurnedOn, data, false)
        syncDeviceState(self, data)
    end
    if self._powerSwitchVisual == nil and self.context and self.context.powered == true then
        self._powerSwitchVisual = true
    end
    if self.context then
        self.context.powered = false
    end
    self._lastPoweredVisual = false
    self._powerAnim = nil
    self._pttPulseUntil = nil
    self._pttHeld = false
    if self.cancelAutoScan then self:cancelAutoScan() end
    local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
    local inline = convo and convo.Inline or nil
    local active = inline and inline.GetActive and inline.GetActive() or nil
    if active and active.isRadio and inline.Close then
        inline.Close("radio_broken")
    end
    if showToast ~= false then
        self:showToast("RADIO BROKEN", 2000)
    end
    return true
end

function Window:refreshPowerState(force)
    local data = self.context and self.context.deviceData
    if not data or type(data.getIsTurnedOn) ~= "function" then return false end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    if not force and now and self._lastPowerPoll
        and now - self._lastPowerPoll < 250
    then
        return false
    end
    if now then self._lastPowerPoll = now end
    if OS and type(OS.RefreshWindowCondition) == "function" then
        OS.RefreshWindowCondition(self)
    end
    if self:isDeviceBroken() then
        local wasPowered = self.context and self.context.powered == true
        local okA, actualA = pcall(data.getIsTurnedOn, data)
        if wasPowered or (okA and actualA == true) or self._powerAnim ~= nil then
            self:enforceBrokenState(wasPowered)
        else
            self.context.powered = false
            self._lastPoweredVisual = false
            self._powerAnim = nil
        end
        return true
    end
    local ok, actual = pcall(data.getIsTurnedOn, data)
    if not ok then return false end
    self._powerSwitchVisual = nil
    self._switchAnim = nil
    local powered = actual == true
    if self._lastPoweredVisual ~= nil and self._lastPoweredVisual ~= powered then
        self:beginPowerTransition(powered)
    else
        self._lastPoweredVisual = powered
    end
    self.context.powered = powered
    return true
end

local FREQ_STEP_KHZ = 200
local DEFAULT_MIN_KHZ = 88000
local DEFAULT_MAX_KHZ = 108000

local function safeDeviceCall(target, method, ...)
    if not target or type(target[method]) ~= "function" then return nil end
    local ok, value = pcall(target[method], target, ...)
    return ok and value or nil
end

function Window:showToast(message, durationMs)
    if not message or tostring(message) == "" then
        self._toastText = nil
        self._toastExpiresAt = nil
        return
    end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    self._toastText = tostring(message)
    self._toastExpiresAt = now + (tonumber(durationMs) or 1800)
end

function Window:activeToast()
    if not self._toastText then return nil end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if self._toastExpiresAt and now > 0 and now >= self._toastExpiresAt then
        self._toastText = nil
        self._toastExpiresAt = nil
        return nil
    end
    return self._toastText
end

function Window:readRadioTelemetry()
    local data = self.context and self.context.deviceData or nil
    local scan = self._scanState
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    local pCache = self._presetCache
    local minFreq, maxFreq, presets
    if pCache and pCache.data == data and now > 0 and (now - (pCache.at or 0)) < 1500 then
        minFreq = pCache.minFreq
        maxFreq = pCache.maxFreq
        presets = pCache.presets
    else
        minFreq = tonumber(safeDeviceCall(data, "getMinChannelRange")) or DEFAULT_MIN_KHZ
        maxFreq = tonumber(safeDeviceCall(data, "getMaxChannelRange")) or DEFAULT_MAX_KHZ
        presets = {}
        local presetObj = safeDeviceCall(data, "getDevicePresets")
        local list = safeDeviceCall(presetObj, "getPresets")
        local count = tonumber(safeDeviceCall(list, "size")) or 0
        for index = 0, count - 1 do
            local entry = safeDeviceCall(list, "get", index)
            local pFreq = tonumber(safeDeviceCall(entry, "getFrequency"))
            local pName = safeDeviceCall(entry, "getName")
            if pFreq then
                presets[#presets + 1] = { freq = pFreq, name = tostring(pName or "") }
            end
        end
        self._presetCache = {
            data = data,
            at = now,
            minFreq = minFreq,
            maxFreq = maxFreq,
            presets = presets,
        }
    end
    local freq = (scan and tonumber(scan.displayFreq))
        or tonumber(safeDeviceCall(data, "getChannel"))
        or DEFAULT_MIN_KHZ
    local volume = tonumber(safeDeviceCall(data, "getDeviceVolume")) or 0.5
    local power = tonumber(safeDeviceCall(data, "getPower")) or 1.0
    local micMuted = safeDeviceCall(data, "getMicIsMuted") == true
    local presetName = nil
    for index = 1, #presets do
        local p = presets[index]
        if math.abs(p.freq - freq) < 50 then
            presetName = p.name
            break
        end
    end
    return {
        data = data,
        freq = freq,
        minFreq = minFreq,
        maxFreq = maxFreq,
        volume = math.max(0, math.min(1, volume)),
        power = math.max(0, math.min(1, power)),
        micMuted = micMuted,
        presets = presets,
        presetName = presetName,
    }
end

syncDeviceState = function(window, data)
    if not data then return end
    -- Propagate power/volume/channel/mute changes to PZ's audio emitter and
    -- multiplayer server (critical for placed world HAM IsoWaveSignal devices).
    if type(data.transmitState) == "function" then
        pcall(data.transmitState, data)
    end
    if type(data.updateMediaPlaying) == "function" then
        pcall(data.updateMediaPlaying, data)
    end
    if window and window.context and PsychopatzCore.RadioDeviceState then
        local rds = PsychopatzCore.RadioDeviceState
        window.context.active = rds.IsActive(data) == true
        window.context.audible = rds.IsAudible(data) == true
    end
end

local function snapChannelKhz(freq, minFreq, maxFreq, stepKhz)
    local step = math.max(1, math.floor(tonumber(stepKhz) or FREQ_STEP_KHZ))
    local lo = math.floor(tonumber(minFreq) or DEFAULT_MIN_KHZ)
    local hi = math.floor(tonumber(maxFreq) or DEFAULT_MAX_KHZ)
    if hi < lo then hi = lo end
    local value = math.floor(tonumber(freq) or lo)
    if value > hi then
        value = lo
    elseif value < lo then
        value = hi
    end
    -- Snap strictly to PZ's 200 kHz channel grid so vanilla presets and
    -- RWMChannel never receive an off-grid frequency.
    local offset = math.floor(((value - lo) / step) + 0.5) * step
    return math.max(lo, math.min(hi, lo + offset))
end

local FLAVOR_LINES = {
    power_on = { "<bzzt> *click*", "<wzzt> *hiss*" },
    power_off = { "*click*" },
    tune = { "<wzzt>", "*crackle*", "<bzzt>...", "*static*" },
    scan = { "*scanning...*", "<wzzt> *crackle*", "<bzzt> *static*" },
    lock = { "<bzzt> Signal locked!", "<wzzt> Got a signal!" },
    intercept = { "<wzzt> Faint chatter...", "<bzzt> Picking something up..." },
    idle_static = { "<wzzt>", "*crackle*", "*soft static*", "<bzzt>..." },
}

function Window:emitRadioFlavor(kind, customText, minIntervalMs)
    if self._closed or self.presentationState == "hidden" then return false end
    local player = self.context and self.context.player
    if not player or type(player.Say) ~= "function" then return false end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    local cooldown = tonumber(minIntervalMs) or 1400
    if now > 0 and self._lastFlavorAt and (now - self._lastFlavorAt) < cooldown then
        return false
    end
    local text = customText
    if not text then
        local pool = FLAVOR_LINES[kind]
        if not pool or #pool == 0 then return false end
        self._flavorIndex = ((tonumber(self._flavorIndex) or 0) % #pool) + 1
        text = pool[self._flavorIndex]
    end
    self._lastFlavorAt = now
    pcall(player.Say, player, tostring(text))
    return true
end

function Window:updateAmbientRadioFlavor()
    if self._closed or self.presentationState == "hidden" then return end
    if not (self.context and self.context.powered) then return end
    -- Don't spam overhead static chatter while the player is actively reading
    -- or typing inside a conversation UI.
    local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
    if convo and (convo.instance ~= nil
        or (convo.Inline and type(convo.Inline.IsActive) == "function" and convo.Inline.IsActive()))
    then
        return
    end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if now <= 0 then return end
    if self._scanState then
        self:emitRadioFlavor("scan", nil, 2400)
        return
    end
    if not self._nextIdleFlavorAt then
        self._nextIdleFlavorAt = now + 9000
        return
    end
    if now < self._nextIdleFlavorAt then return end
    self._nextIdleFlavorAt = now + 18000
    local sig = self.cachedChannelSignal and self:cachedChannelSignal() or nil
    if not sig or (tonumber(sig.bars) or 0) <= 1 then
        self:emitRadioFlavor("idle_static", nil, 6000)
    end
end

function Window:activeDiscoveryBanner()
    local b = self._discoveryBanner
    if not b then return nil end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if b.untilMs and now > 0 and now >= b.untilMs then
        self._discoveryBanner = nil
        return nil
    end
    return b.text
end

function Window:contactActiveSignal()
    if not (self.context and self.context.powered) then
        self:showToast("POWER OFF")
        return false
    end
    local info = self:readRadioTelemetry()
    local ev = self.cachedChannelSignal and self:cachedChannelSignal(info) or nil
    local sig = ev and ev.signal or nil
    if not sig or type(sig.onContact) ~= "function" then
        self:showToast("NO SIGNAL TO CONTACT", 1600)
        return false
    end
    local Signals = OS and OS.Signals
    local player = self.context and self.context.player
    if Signals and Signals.MarkIdentified then
        Signals.MarkIdentified(player, sig.id)
    end
    if Signals and Signals.RecordHeard then
        Signals.RecordHeard(player, sig)
    end
    if Signals and Signals.EmitRadioNoise then
        Signals.EmitRadioNoise(self.context, "hail")
    end
    if Signals and Signals.DrainBattery then
        Signals.DrainBattery(self.context, 0.008)
    end
    -- Upgrade saved memory slot label if this frequency is already saved on the device
    if Signals and Signals.FindMemorySlot and Signals.FindMemorySlot(self.context, sig.freqKhz) then
        Signals.SaveMemorySlot(self.context, sig.freqKhz, {
            label = sig.title,
            signalID = sig.id,
            providerID = sig.providerID,
        })
        if self.ensureContacts then self:ensureContacts(true) end
    end
    self._signalCache = nil
    self:emitRadioFlavor("lock", "<bzzt> Hailing channel...", 400)
    local ok, res, reason = pcall(sig.onContact, self.context, self, sig)
    if not ok or res == false then
        self:showToast(tostring(reason or "CONTACT UNAVAILABLE"), 1800)
        return false
    end
    self:showToast("HAILING...", 1600)
    return true
end

function Window:saveCurrentFrequency()
    local Signals = OS and OS.Signals
    if not Signals or type(Signals.SaveMemorySlot) ~= "function" then
        self:showToast("MEMORY UNAVAILABLE")
        return false
    end
    local info = self:readRadioTelemetry()
    if not info.data then return false end
    local ev = self.cachedChannelSignal and self:cachedChannelSignal(info) or nil
    local sig = ev and ev.signal or nil
    if not sig or sig.canSave == false then
        self:showToast("NO VALID SIGNAL", 1600)
        return false
    end
    local player = self.context and self.context.player
    local label = Signals.PublicLabel(player, sig)
    local ok, status, count, cap = Signals.SaveMemorySlot(self.context, info.freq, {
        label = label,
        signalID = sig.id,
        providerID = sig.providerID,
    })
    if ok then
        self:showToast(string.format("SAVED (%d/%d)", count or 1, cap or 6), 2000)
        if self.ensureContacts then self:ensureContacts(true) end
        return true
    end
    if status == "memory_full" then
        self:showToast(string.format("MEM FULL (%d/%d)", count or 0, cap or 0), 2200)
    else
        self:showToast("SAVE FAILED", 1600)
    end
    return false
end

function Window:handleFrequencyLock(signal)
    if type(signal) ~= "table" then return false end
    local Signals = OS and OS.Signals
    local player = self.context and self.context.player
    local isNew, xp = false, 0
    if Signals and Signals.RecordDiscovery then
        isNew, xp = Signals.RecordDiscovery(player, signal)
    end
    if Signals and Signals.RecordHeard then
        Signals.RecordHeard(player, signal)
    end
    if type(signal.onLock) == "function" then
        pcall(signal.onLock, self.context, self, signal)
    end
    local isEph = signal.persistence == "ephemeral"
    local freqMHz = (tonumber(signal.freqKhz) or 0) / 1000
    local publicName = Signals and Signals.PublicLabel
        and Signals.PublicLabel(player, signal)
        or string.format("SIGNAL %.1f", freqMHz)
    local tag = isEph and "CHATTER" or (isNew and "NEW SIGNAL" or "LOCKED")
    local bannerText = string.format("%s %.1f", tag, freqMHz)
    if signal.bearing and signal.bearing ~= "HERE" then
        bannerText = bannerText .. " " .. tostring(signal.bearing)
    end
    if isNew and xp > 0 then
        bannerText = bannerText .. string.format(" +%dXP", math.floor(xp + 0.5))
    end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    self._discoveryBanner = {
        text = bannerText,
        untilMs = now + 3200,
    }
    self:showToast(bannerText, 2600)
    self:emitRadioFlavor(isEph and "intercept" or "lock", nil, 600)
    if player and HaloTextHelper and type(HaloTextHelper.addText) == "function" then
        local haloMsg = isNew and xp > 0
            and string.format("Radio: %s (%.1f MHz) +%d Tracking XP", publicName, freqMHz, math.floor(xp + 0.5))
            or string.format("Radio: %s (%.1f MHz)", publicName, freqMHz)
        local color = HaloTextHelper.getColorGreen and HaloTextHelper.getColorGreen() or nil
        if color then
            pcall(HaloTextHelper.addText, player, haloMsg, color)
        else
            pcall(HaloTextHelper.addText, player, haloMsg)
        end
    end
    return isNew, xp
end

function Window:tuneToFrequency(freqKhz, toastText)
    local info = self:readRadioTelemetry()
    if not info.data then return false end
    local snapped = snapChannelKhz(freqKhz, info.minFreq, info.maxFreq, FREQ_STEP_KHZ)
    safeDeviceCall(info.data, "setChannel", snapped)
    syncDeviceState(self, info.data)
    self._signalCache = nil
    if toastText then self:showToast(toastText, 1600) end
    return true
end

function Window:tuneFrequency(deltaKhz)
    local info = self:readRadioTelemetry()
    if not info.data then return false end
    local delta = tonumber(deltaKhz) or FREQ_STEP_KHZ
    local nextFreq = snapChannelKhz(info.freq + delta, info.minFreq, info.maxFreq, FREQ_STEP_KHZ)
    -- Strictly update active VFO frequency only; never mutate DevicePresets.
    safeDeviceCall(info.data, "setChannel", nextFreq)
    syncDeviceState(self, info.data)
    self._signalCache = nil
    self:emitRadioFlavor("tune", nil, 1200)
    -- Manual tuning shares the exact same discovery + Tracking XP pipeline as Auto Scan.
    local Signals = OS and OS.Signals
    if Signals and type(Signals.EvaluateFrequency) == "function" then
        local ev = Signals.EvaluateFrequency(self.context, nextFreq, info.presets)
        if ev and ev.signal then
            if type(ev.signal.onTune) == "function" then
                pcall(ev.signal.onTune, self.context, self, ev.signal)
            end
            if not Signals.IsDiscovered(self.context and self.context.player, ev.signal.id) then
                self:handleFrequencyLock(ev.signal)
            elseif ev.signal.persistence == "ephemeral" and type(ev.signal.onLock) == "function" then
                pcall(ev.signal.onLock, self.context, self, ev.signal)
            end
        elseif type(Signals.FindNearbyCarrier) == "function"
            and Signals.FindNearbyCarrier(self.context, nextFreq, 400) ~= nil
        then
            self:emitRadioFlavor("intercept", "<wzzt> *faint carrier*", 900)
        end
    end
    return true
end

function Window:cyclePreset()
    local info = self:readRadioTelemetry()
    if not info.data then return false end
    -- Ensure custom broadcast presets are seeded once even when vanilla RWMChannel was bypassed.
    if not self._customPresetsEnsured and PsychopatzCore.CustomRadio
        and type(PsychopatzCore.CustomRadio.EnsureDevicePresets) == "function"
    then
        self._customPresetsEnsured = true
        pcall(PsychopatzCore.CustomRadio.EnsureDevicePresets, info.data)
        info = self:readRadioTelemetry()
    end
    -- Combine vanilla DevicePresets + discovered persistent signals (non-destructive).
    local combined = {}
    local seenFreq = {}
    for _, preset in ipairs(info.presets or {}) do
        local f = math.floor(tonumber(preset.freq) or 0)
        if f > 0 and not seenFreq[f] then
            seenFreq[f] = true
            combined[#combined + 1] = { freq = f, name = tostring(preset.name or "") }
        end
    end
    local Signals = OS and OS.Signals
    if Signals and type(Signals.QueryInRange) == "function" then
        local inRange = Signals.QueryInRange(self.context)
        local player = self.context and self.context.player
        for _, sig in ipairs(inRange or {}) do
            if sig.persistence == "persistent"
                and Signals.IsDiscovered(player, sig.id)
                and not seenFreq[sig.freqKhz]
            then
                seenFreq[sig.freqKhz] = true
                combined[#combined + 1] = { freq = sig.freqKhz, name = sig.title or "" }
            end
        end
    end
    if #combined == 0 then
        self:showToast("NO PRESETS")
        return false
    end
    local currentIdx = 0
    for index, preset in ipairs(combined) do
        if math.abs(preset.freq - info.freq) < 50 then
            currentIdx = index
            break
        end
    end
    local nextIdx = (currentIdx % #combined) + 1
    local nextPreset = combined[nextIdx]
    safeDeviceCall(info.data, "setChannel", math.floor(nextPreset.freq))
    syncDeviceState(self, info.data)
    self._signalCache = nil
    self._knobDetents = self._knobDetents or {}
    self._knobDetents["tune"] = (tonumber(self._knobDetents["tune"]) or 0) + 1
    local label = nextPreset.name ~= "" and string.upper(nextPreset.name)
        or string.format("%.1f MHZ", nextPreset.freq / 1000)
    if #combined == 1 and currentIdx == 1 then
        self:showToast("1 PRESET: " .. label)
    else
        self:showToast(string.format("[%d/%d] %s", nextIdx, #combined, label))
    end
    self:emitRadioFlavor("tune", nil, 800)
    return true
end

function Window:stepVolume(deltaStep)
    local info = self:readRadioTelemetry()
    if not info.data then return false end
    local current = math.floor(info.volume * 10 + 0.5)
    local nextStep = deltaStep and math.max(0, math.min(10, current + deltaStep))
        or ((current + 1) % 11)
    safeDeviceCall(info.data, "setDeviceVolume", nextStep / 10)
    syncDeviceState(self, info.data)
    self:showToast(string.format("VOL %d%%", nextStep * 10))
    return true
end

function Window:toggleMicMute()
    local info = self:readRadioTelemetry()
    if not info.data then return false end
    local nextMuted = not info.micMuted
    safeDeviceCall(info.data, "setMicIsMuted", nextMuted)
    syncDeviceState(self, info.data)
    self:showToast(nextMuted and "MIC MUTED" or "MIC LIVE")
    return true
end

function Window:cachedChannelSignal(info)
    if self._scanState then
        return { bars = 0, signal = nil, title = nil, persistence = "none" }
    end
    local Signals = OS and OS.Signals
    if not Signals or type(Signals.EvaluateFrequency) ~= "function" then
        return nil
    end
    info = info or self:readRadioTelemetry()
    local freq = math.floor(tonumber(info and info.freq) or 0)
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    local cache = self._signalCache
    if cache and cache.freq == freq and (now == 0 or (now - (cache.at or 0)) < 1000) then
        return cache.result
    end
    local result = Signals.EvaluateFrequency(self.context, freq, info and info.presets)
    self._signalCache = { freq = freq, at = now, result = result }
    return result
end

function Window:cancelAutoScan(toastMsg)
    local scan = self._scanState
    if not scan then return false end
    local data = self.context and self.context.deviceData or nil
    if data and tonumber(scan.displayFreq) ~= nil then
        safeDeviceCall(data, "setChannel", math.floor(scan.displayFreq))
        syncDeviceState(self, data)
    end
    self._scanState = nil
    self._signalCache = nil
    if toastMsg then self:showToast(toastMsg, 1200) end
    return true
end

local function randInt(lo, hi)
    if type(ZombRand) == "function" then
        return lo + ZombRand(math.max(1, hi - lo + 1))
    end
    if math and type(math.random) == "function" then
        return math.random(lo, hi)
    end
    return lo
end

local function randFloat()
    if type(ZombRand) == "function" then
        return ZombRand(10000) / 10000
    end
    if math and type(math.random) == "function" then
        return math.random()
    end
    return 0.5
end

function Window:startAutoScan(options)
    if not (self.context and self.context.powered) then
        self:showToast("POWER OFF")
        return false
    end
    local Signals = OS and OS.Signals
    if not Signals or type(Signals.SelectScanTarget) ~= "function" then
        self:showToast("SCAN UNAVAILABLE")
        return false
    end
    local info = self:readRadioTelemetry()
    if not info.data then return false end
    local lvl = Signals.GetTrackingLevel(self.context and self.context.player)
    local swirlMs = Signals.SwirlStepMs(lvl)
    local pauseMs = Signals.ListenPauseMs(lvl)
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    local firstDir = (randInt(0, 1) == 1) and 1 or -1
    local firstBurst = randInt(4, 8)
    self._scanState = {
        options = options,
        phase = "swirl",
        trackingLevel = lvl,
        swirlMs = swirlMs,
        pauseMs = pauseMs,
        minFreq = info.minFreq,
        maxFreq = info.maxFreq,
        displayFreq = info.freq,
        burstDir = firstDir,
        burstRemaining = firstBurst,
        target = nil,
        targetFreq = nil,
        homingSteps = 0,
        overshoot = false,
        nextStepAt = now + swirlMs,
    }
    self:setPage("home")
    self:showToast("SCANNING...", 2400)
    if Signals and Signals.EmitRadioNoise then
        Signals.EmitRadioNoise(self.context, "scan")
    end
    if Signals and Signals.DrainBattery then
        Signals.DrainBattery(self.context, 0.006)
    end
    self:emitRadioFlavor("scan", nil, 400)
    return true
end

function Window:stepAutoScan()
    local scan = self._scanState
    if not scan then return false end
    if self._closed or self.presentationState == "hidden"
        or self.presentationState == "hiding"
        or not (self.context and self.context.powered)
    then
        self._scanState = nil
        return false
    end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if now > 0 and scan.nextStepAt and now < scan.nextStepAt then
        return true
    end

    local info = self:readRadioTelemetry()
    if not info.data then
        self._scanState = nil
        return false
    end
    local curFreq = tonumber(scan.displayFreq) or info.freq

    -- Phase 1: Brief human listening pause between left/right dial twists
    if scan.phase == "pause" then
        scan.phase = "swirl"
        -- Erratic alternating left/right twists (80% flip direction, 20% continue)
        if randFloat() < 0.80 then
            scan.burstDir = -(scan.burstDir or 1)
        end
        scan.burstRemaining = randInt(3, 8)
        scan.nextStepAt = now + scan.swirlMs
        return true
    end

    -- Phase 2: Fast decisive homing swirl directly onto the acquired signal
    if scan.phase == "homing" and scan.target then
        local dir = scan.burstDir or 1
        self._knobDetents = self._knobDetents or {}
        self._knobDetents["tune"] = (tonumber(self._knobDetents["tune"]) or 0) + dir
        self._knobAnim = self._knobAnim or {}
        self._knobAnim["tune"] = nil

        scan.homingSteps = (tonumber(scan.homingSteps) or 1) - 1
        if scan.homingSteps <= 0 then
            if scan.overshoot then
                -- Low-Tracking human overshoot by 1 click, brief pause, then snap back
                scan.overshoot = false
                scan.burstDir = -dir
                scan.homingSteps = 1
                local overFreq = snapChannelKhz(
                    scan.targetFreq + dir * FREQ_STEP_KHZ,
                    scan.minFreq, scan.maxFreq, FREQ_STEP_KHZ)
                scan.displayFreq = overFreq
                scan.nextStepAt = now + math.max(90, math.floor(scan.pauseMs * 0.5))
                return true
            end
            local lockedFreq = math.floor(scan.target.freqKhz)
            self._scanState = nil
            safeDeviceCall(info.data, "setChannel", lockedFreq)
            syncDeviceState(self, info.data)
            self._signalCache = nil
            self:handleFrequencyLock(scan.target)
            return false
        end

        local diff = scan.targetFreq - curFreq
        if dir > 0 and diff <= 0 then
            diff = diff + math.max(FREQ_STEP_KHZ, scan.maxFreq - scan.minFreq)
        elseif dir < 0 and diff >= 0 then
            diff = diff - math.max(FREQ_STEP_KHZ, scan.maxFreq - scan.minFreq)
        end
        local stepKhz = math.floor((diff / (scan.homingSteps + 1)) / FREQ_STEP_KHZ + 0.5) * FREQ_STEP_KHZ
        if stepKhz == 0 then stepKhz = dir * FREQ_STEP_KHZ end
        scan.displayFreq = snapChannelKhz(curFreq + stepKhz, scan.minFreq, scan.maxFreq, FREQ_STEP_KHZ)
        scan.nextStepAt = now + scan.swirlMs
        return true
    end

    -- Phase 3: Erratic left/right fast swirl burst (pure Lua frequency sweep; zero Java spam)
    local dir = scan.burstDir or 1
    self._knobDetents = self._knobDetents or {}
    self._knobDetents["tune"] = (tonumber(self._knobDetents["tune"]) or 0) + dir
    self._knobAnim = self._knobAnim or {}
    self._knobAnim["tune"] = nil

    local nextFreq = snapChannelKhz(curFreq + dir * FREQ_STEP_KHZ, scan.minFreq, scan.maxFreq, FREQ_STEP_KHZ)
    scan.displayFreq = nextFreq
    scan.burstRemaining = (tonumber(scan.burstRemaining) or 1) - 1

    if scan.burstRemaining <= 0 then
        -- End of twist burst: roll Tracking-scaled lock chance against in-range targets
        local Signals = OS and OS.Signals
        local lvl = Signals and Signals.GetTrackingLevel(self.context and self.context.player) or scan.trackingLevel or 0
        scan.trackingLevel = lvl
        scan.swirlMs = Signals and Signals.SwirlStepMs(lvl) or scan.swirlMs
        scan.pauseMs = Signals and Signals.ListenPauseMs(lvl) or scan.pauseMs
        local found = Signals and Signals.SelectScanTarget
            and Signals.SelectScanTarget(self.context, nextFreq, scan.options) or nil
        if Signals and type(Signals.ApplyScanWear) == "function" then
            local worn, wearStatus, wearResult, wearMeta = Signals.ApplyScanWear(self.context, {
                trackingLevel = lvl,
            })
            if type(wearMeta) == "table" then
                self._lastWearDebug = {
                    source = "scan_burst",
                    status = tostring(wearStatus or (worn and "applied" or "no_wear")),
                    rollPct = wearMeta.rollPct,
                    effectivePct = wearMeta.effectivePct,
                    kind = type(wearResult) == "table" and wearResult.kind or nil,
                    previous = type(wearResult) == "table" and wearResult.previous or nil,
                    current = type(wearResult) == "table" and wearResult.current or nil,
                    max = type(wearResult) == "table" and wearResult.max or nil,
                }
            end
            if worn then
                if OS and type(OS.RefreshWindowCondition) == "function" then
                    OS.RefreshWindowCondition(self)
                end
                if type(wearResult) == "table" and wearResult.broken == true then
                    self:enforceBrokenState(true)
                    return false
                end
                self:showToast("STATIC WEAR", 1200)
            end
        end
        local burstChance = (Signals and Signals.BurstLockChance and Signals.BurstLockChance(lvl)) or 0.5
        local roll = randFloat()
        if found and roll <= burstChance then
            local overshootChance = (lvl < 5) and 0.55 or 0
            local willOvershoot = (lvl < 5) and (randFloat() < overshootChance)
            self._lastScanDebug = {
                outcome = willOvershoot and "LOCK+OVERSHOOT" or "LOCK",
                targetID = tostring(found.id or ""),
                targetFreqKhz = found.freqKhz,
                targetBars = found.bars,
                roll = roll,
                chance = burstChance,
                trackingLevel = lvl,
            }
            scan.phase = "homing"
            scan.target = found
            scan.targetFreq = found.freqKhz
            -- Pick shortest swirl direction to target
            local span = math.max(FREQ_STEP_KHZ, scan.maxFreq - scan.minFreq)
            local cw = (found.freqKhz - nextFreq) % span
            local ccw = (nextFreq - found.freqKhz) % span
            scan.burstDir = (cw <= ccw) and 1 or -1
            scan.homingSteps = math.max(3, math.min(6, math.floor(math.min(cw, ccw) / FREQ_STEP_KHZ + 0.5)))
            scan.overshoot = willOvershoot
            scan.nextStepAt = now + scan.swirlMs
            return true
        end
        self._lastScanDebug = {
            outcome = found and "MISS" or "NO_TARGET",
            targetID = found and tostring(found.id or "") or nil,
            targetFreqKhz = found and found.freqKhz or nil,
            targetBars = found and found.bars or nil,
            roll = found and roll or nil,
            chance = burstChance,
            trackingLevel = lvl,
        }
        scan.phase = "pause"
        scan.nextStepAt = now + scan.pauseMs
        return true
    end

    scan.nextStepAt = now + scan.swirlMs
    return true
end

function Window:setPage(page)
    page = tostring(page or "home")
    if page ~= "home" and page ~= "contacts"
        and page ~= "contact_detail" and page ~= "settings"
        and page ~= "custom"
    then
        page = "home"
    end
    self.page = page
    self._pressedControl = nil
    self.statusText = nil
    self._faceplateEditing = nil
    if page == "home" then
        self.activeApp = nil
        self._faceplateFocus = math.max(1, tonumber(self.homeIndex) or 1)
    end
    if page == "settings" then
        self.settingsIndex = math.max(1, tonumber(self.settingsIndex) or 1)
    end
    if page == "contacts" then
        self:ensureContacts(true)
    elseif page == "contact_detail" then
        self.contactActionIndex = 1
        self:updatePortrait()
    elseif page ~= "custom" and self.portraitPanel then
        self.portraitPanel:setVisible(false)
    end
end

function Window:faceplateFocusItems()
    if self.homeBottomButtons then
        return self:homeBottomButtons()
    end
    local apps = OS.ListApps(self.context)
    local items = {}
    for index, app in ipairs(apps) do
        items[#items + 1] = { kind = "tab", index = index, app = app }
    end
    return items
end

function Window:currentFaceplateFocus()
    local items = self:faceplateFocusItems()
    local count = #items
    if count == 0 then return nil, 1, items end
    local idx = tonumber(self._faceplateFocus)
    if not idx or idx < 1 or idx > count then
        idx = math.max(1, math.min(count, tonumber(self.homeIndex) or 1))
        self._faceplateFocus = idx
    end
    return items[idx], idx, items
end

function Window:moveSelection(delta)
    if self.page == "home" then
        if self._faceplateEditing == "freq" then
            self:tuneFrequency((tonumber(delta) or 0) * FREQ_STEP_KHZ)
            return
        elseif self._faceplateEditing == "vol" then
            self:stepVolume(tonumber(delta) or 0)
            return
        end
        local _, idx, items = self:currentFaceplateFocus()
        local count = #items
        if count > 0 then
            local nextIdx = ((idx - 1 + delta) % count) + 1
            self._faceplateFocus = nextIdx
            local item = items[nextIdx]
            if item and item.kind == "tab" then
                self.homeIndex = item.index
            end
        end
    elseif self.page == "contacts" then
        self:ensureContacts(false)
        if #self.contacts > 0 then
            self.contactIndex = ((self.contactIndex - 1 + delta)
                % #self.contacts) + 1
        end
    elseif self.page == "settings" then
        local count = #(self:settingsActions())
        if count > 0 then
            self.settingsIndex = ((self.settingsIndex - 1 + delta)
                % count) + 1
        end
    elseif self.page == "logs" then
        local Signals = OS and OS.Signals
        local entries = (Signals and type(Signals.ListHeard) == "function")
            and Signals.ListHeard(self.context and self.context.player) or {}
        if #entries > 0 then
            self.logsIndex = (((self.logsIndex or 1) - 1 + delta) % #entries) + 1
        end
    elseif self.page == "contact_detail" then
        local actions = self.contactDetailActions and self:contactDetailActions(self.selectedContact)
            or (self.selectedContact and self.selectedContact.actions or {})
        if #actions > 0 then
            self.contactActionIndex = ((self.contactActionIndex - 1 + delta)
                % #actions) + 1
        end
    elseif self.page == "custom" and self.activeApp
        and type(self.activeApp.onMove) == "function"
    then
        local ok, result = pcall(self.activeApp.onMove,
            self.context, self, delta, self.activeApp)
        if not ok then
            self.statusText = Text.Get(
                "UI_PsychopatzCore_Radio_AppError", "APP ERROR")
            print("[PsychopatzCore][RadioOS] app move failed: "
                .. tostring(result))
        end
    end
end

function Window:openSelectedApp()
    local apps = OS.ListApps(self.context)
    local app = apps[self.homeIndex]
    if not app then return false end
    self.activeApp = app
    if type(app.open) == "function" then
        local ok, result = pcall(app.open, self.context, self, app)
        if not ok or result == false then
            self.statusText = Text.Get(
                "UI_PsychopatzCore_Radio_AppUnavailable", "APP UNAVAILABLE")
            if not ok then
                print("[PsychopatzCore][RadioOS] app open failed: "
                    .. tostring(result))
            end
            return false
        end
        if type(result) == "string" then
            self:setPage(result)
        elseif app.page then
            self:setPage(app.page)
        end
        return true
    end
    if app.page then
        self:setPage(app.page)
        return true
    end
    self.statusText = Text.Get(
        "UI_PsychopatzCore_Radio_AppUnavailable", "APP UNAVAILABLE")
    return false
end

function Window:invokeSelectedContact()
    local entry = self.selectedContact
    local actions = self.contactDetailActions and self:contactDetailActions(entry)
        or (entry and entry.actions or {})
    local actionIndex = math.max(1, tonumber(self.contactActionIndex) or 1)
    local action = actions[actionIndex]
    if not entry or not action then
        self.statusText = Text.Get(
            "UI_PsychopatzCore_Radio_ActionUnavailable", "ACTION UNAVAILABLE")
        return false
    end
    if action.id == "core:tune_contact" and tonumber(entry.freqKhz) then
        local freq = tonumber(entry.freqKhz)
        self:tuneToFrequency(freq, string.format("TUNED %.1f", freq / 1000))
        self:setPage("home")
        return true
    end
    -- Tune the radio to the contact's frequency before hailing so the inline
    -- conversation's channel frequency matches the walkie LCD!
    if tonumber(entry.freqKhz) and tonumber(entry.freqKhz) > 0 then
        self:tuneToFrequency(tonumber(entry.freqKhz))
    end
    local ok, reason = OS.InvokeContact(entry.providerID, self.context,
        entry.id, action.id, entry)
    self.statusText = ok
        and Text.Get("UI_PsychopatzCore_Radio_RequestSent", "HAILING...")
        or Text.Format("UI_PsychopatzCore_Radio_Denied", "DENIED: %s",
            tostring(reason))
    return ok
end

function Window:activateSettingsAction(action)
    local id = type(action) == "table" and action.id or action
    if id == "logs" then
        self.logsIndex = 1
        self:setPage("logs")
        return true
    elseif id == "scan" then
        return self:startAutoScan()
    elseif id == "volume" then
        return self:stepVolume()
    elseif id == "mic" then
        return self:toggleMicMute()
    elseif id == "preset" then
        if not self:cyclePreset() then
            self:showToast("NO PRESETS")
            return false
        end
        return true
    end
    local changed
    if id == "zoom_in" then
        changed = self:zoomBy(1)
    elseif id == "zoom_out" then
        changed = self:zoomBy(-1)
    elseif id == "reset" then
        changed = self:resetScale()
    elseif id == "fit" then
        changed = self:fitToScreen()
    elseif id == "show_more" then
        changed = self:adjustVisibleFraction(0.05)
    elseif id == "show_less" then
        changed = self:adjustVisibleFraction(-0.05)
    elseif id == "layout" then
        if self.openLayoutEditor and self:openLayoutEditor() then
            self:showToast(Text.Get(
                "UI_PsychopatzCore_Radio_LayoutEditing", "LAYOUT EDITING"))
            return true
        end
        self:showToast(Text.Get(
            "UI_PsychopatzCore_Radio_ActionUnavailable", "ACTION UNAVAILABLE"))
        return false
    elseif id == "vanilla_ui" then
        local bridge = OS and OS.VanillaBridge
        local player = self.context and self.context.player
        local device = self.context and self.context.device
        if bridge and type(bridge.OpenVanillaDeviceOptions) == "function"
            and player and device
        then
            bridge.OpenVanillaDeviceOptions(player, device)
            return true
        end
        self:showToast(Text.Get(
            "UI_PsychopatzCore_Radio_ActionUnavailable", "ACTION UNAVAILABLE"))
        return false
    else
        return false
    end
    self:saveGeometry(true)
    if id == "show_more" or id == "show_less" then
        self:showToast(Text.Format(
            "UI_PsychopatzCore_Radio_BodyVisible", "BODY %.0f%%",
            (tonumber(changed) or 0) * 100))
    else
        self:showToast(Text.Format("UI_PsychopatzCore_Radio_Scale",
            "SCALE %.1f", changed))
    end
    return true
end

function Window:select()
    if self.page == "home" then
        if self._faceplateEditing then
            self._faceplateEditing = nil
            return true
        end
        local focused = self:currentFaceplateFocus()
        if focused and focused.kind == "signal_call" then
            return self:contactActiveSignal()
        elseif focused and focused.kind == "signal_save" then
            return self:saveCurrentFrequency()
        elseif focused and focused.kind == "signal_del" then
            local Signals = OS and OS.Signals
            if Signals and Signals.DeleteMemorySlot and focused.freqKhz then
                Signals.DeleteMemorySlot(self.context, focused.freqKhz)
                self:showToast("REMOVED", 1400)
                if self.ensureContacts then self:ensureContacts(true) end
                return true
            end
            return false
        elseif focused and focused.kind == "tab" and focused.index then
            self.homeIndex = focused.index
            return self:openSelectedApp()
        end
        return self:openSelectedApp()
    end
    if self.page == "contacts" then
        self:ensureContacts(false)
        local chosen = self.contacts[self.contactIndex]
        if chosen and chosen.isSaveAction then
            return self:saveCurrentFrequency()
        end
        if chosen and chosen.isPreset and chosen.freqKhz then
            local info = self:readRadioTelemetry()
            if info and info.data then
                safeDeviceCall(info.data, "setChannel", math.floor(chosen.freqKhz))
                syncDeviceState(self, info.data)
                self._signalCache = nil
                self._knobDetents = self._knobDetents or {}
                self._knobDetents["tune"] = (tonumber(self._knobDetents["tune"]) or 0) + 1
                self:setPage("home")
                local label = chosen.presetName and chosen.presetName ~= ""
                    and string.upper(chosen.presetName)
                    or string.format("%.1f MHZ", chosen.freqKhz / 1000)
                self:showToast(label, 1800)
                self:emitRadioFlavor("tune", nil, 800)
                return true
            end
            return false
        end
        self.selectedContact = chosen
        self:setPage(self.selectedContact and "contact_detail" or "contacts")
        return self.selectedContact ~= nil
    end
    if self.page == "contact_detail" then return self:invokeSelectedContact() end
    if self.page == "settings" then
        local actions = self:settingsActions()
        local action = actions[self.settingsIndex or 1]
        return self:activateSettingsAction(action)
    end
    if self.page == "logs" then
        return self:selectLogEntry()
    end
    if self.page == "custom" and self.activeApp
        and type(self.activeApp.onSelect) == "function"
    then
        local ok, result = pcall(self.activeApp.onSelect,
            self.context, self, self.activeApp)
        if not ok then
            self.statusText = Text.Get(
                "UI_PsychopatzCore_Radio_AppError", "APP ERROR")
            print("[PsychopatzCore][RadioOS] app select failed: "
                .. tostring(result))
            return false
        end
        return result ~= false
    end
    return false
end

function Window:selectLogEntry()
    local Signals = OS and OS.Signals
    local entries = (Signals and type(Signals.ListHeard) == "function")
        and Signals.ListHeard(self.context and self.context.player) or {}
    local entry = entries[self.logsIndex or 1]
    if not entry or not entry.freqKhz then return false end
    local mhz = (tonumber(entry.freqKhz) or 0) / 1000
    local tuned = self:tuneToFrequency(entry.freqKhz, string.format("TUNED %.1f", mhz))
    if tuned then
        self:setPage("home")
        self:emitRadioFlavor("tune", nil, 600)
    end
    return tuned
end

function Window:back()
    if self._scanState then
        self:cancelAutoScan("SCAN CANCELLED")
        return true
    end
    if self.page == "logs" then
        self:setPage("settings")
        return true
    end
    if self.page == "home" then
        if self._faceplateEditing then
            self._faceplateEditing = nil
            return true
        end
        -- The device has no close button.  On the home page Back is a
        -- consumed no-op; the downward presentation swipe is the only user
        -- dismissal gesture.
        return false
    elseif self.page == "contact_detail" then
        self:setPage("contacts")
    elseif self.page == "custom" and self.activeApp
        and type(self.activeApp.onBack) == "function"
    then
        local ok, result = pcall(self.activeApp.onBack,
            self.context, self, self.activeApp)
        if not ok then
            self.statusText = Text.Get(
                "UI_PsychopatzCore_Radio_AppError", "APP ERROR")
            print("[PsychopatzCore][RadioOS] app back failed: "
                .. tostring(result))
            self:setPage("home")
        elseif result ~= true then
            self:setPage("home")
        end
    else
        self:setPage("home")
    end
end

function Window:togglePower()
    local data = self.context and self.context.deviceData
    if not data or type(data.setIsTurnedOn) ~= "function"
        or type(data.getIsTurnedOn) ~= "function"
    then
        self.statusText = Text.Get(
            "UI_PsychopatzCore_Radio_ActionUnavailable", "POWER UNAVAILABLE")
        return false
    end
    if self:isDeviceBroken() then
        -- Allow the physical switch/dial to flip freely between OFF and ON
        -- even on a dead radio, while keeping electrical power strictly off.
        self._powerSwitchVisual = not (self._powerSwitchVisual == true)
        local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
        if now then
            self._switchAnim = { startMs = now, durationMs = 130 }
        end
        local okState, currentState = pcall(data.getIsTurnedOn, data)
        if okState and currentState == true then
            self:enforceBrokenState(true)
        else
            if self.context then self.context.powered = false end
            self._lastPoweredVisual = false
            self._powerAnim = nil
            self._pttPulseUntil = nil
            self._pttHeld = false
            if self.cancelAutoScan then self:cancelAutoScan() end
            self:emitRadioFlavor("power_off", nil, 300)
            self:showToast("RADIO BROKEN", 2000)
        end
        return false
    end
    self._powerSwitchVisual = nil
    self._switchAnim = nil
    local ok, current = pcall(data.getIsTurnedOn, data)
    if not ok then return false end
    local target = current ~= true
    ok = pcall(data.setIsTurnedOn, data, target)
    if not ok then return false end
    local changed, actual = pcall(data.getIsTurnedOn, data)
    if not changed or actual ~= target then
        self.statusText = Text.Get(
            "UI_PsychopatzCore_Radio_ActionUnavailable", "POWER UNAVAILABLE")
        return false
    end
    self.context.powered = actual == true
    if not self.context.powered then
        self:cancelAutoScan()
        self:emitRadioFlavor("power_off", nil, 300)
    else
        safeDeviceCall(data, "setMicIsMuted", false)
        self:emitRadioFlavor("power_on", nil, 300)
    end
    syncDeviceState(self, data)
    self:beginPowerTransition(self.context.powered)
    self._lastPowerPoll = getTimeInMillis
        and tonumber(getTimeInMillis()) or self._lastPowerPoll
    self.statusText = nil
    return true
end

function Window:activateControl(name)
    name = tostring(name or "")
    if self._scanState then
        self:cancelAutoScan("SCAN CANCELLED")
        if name == "back" then return true end
    end
    if name == "power" then return self:togglePower() end
    if not (self.context and self.context.powered)
        and name ~= "back" and name ~= "home"
    then
        return true
    end
    if name == "left" or name == "up" then
        self:moveSelection(-1)
    elseif name == "right" or name == "down" then
        self:moveSelection(1)
    elseif name == "back" then
        return self:back()
    elseif name == "home" then
        self._toastText = nil
        self._toastExpiresAt = nil
        self:setPage("home")
    elseif name == "ok" or name == "center" or name == "select" then
        self:select()
    elseif name == "ptt" then
        -- Agnostic: if an inline radio conversation is already active on this
        -- frequency/window, pulse TX and focus input without resetting history.
        local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
        local inline = convo and convo.Inline or nil
        local active = inline and inline.GetActive and inline.GetActive() or nil
        if active and active.isRadio then
            self:pulseTransmit(380)
            if active.part and active.part.entry and type(active.part.entry.focus) == "function" then
                pcall(active.part.entry.focus, active.part.entry)
            end
            return true
        end
        -- Quick-hail shortcut from CONTACTS: pressing physical PTT immediately
        -- hails the highlighted contact without entering the detail screen.
        if self.page == "contacts" then
            self:ensureContacts(false)
            local chosen = self.contacts and self.contacts[self.contactIndex] or nil
            if chosen and not chosen.isPreset and type(chosen.actions) == "table" and chosen.actions[1] then
                self.selectedContact = chosen
                self.contactActionIndex = 1
                self:pulseTransmit(420)
                return self:invokeSelectedContact()
            end
        end
        local ev = self.cachedChannelSignal and self:cachedChannelSignal() or nil
        if ev and ev.signal and type(ev.signal.onContact) == "function" then
            self:pulseTransmit(420)
            self:contactActiveSignal()
        end
    end
    return true
end

function Window:isTransmitActive()
    if self._pttHeld == true then return true end
    local untilMs = tonumber(self._pttPulseUntil) or 0
    if untilMs <= 0 then return false end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if now <= 0 then return false end
    if now < untilMs then return true end
    self._pttPulseUntil = nil
    return false
end

function Window:pulseTransmit(durationMs)
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if now <= 0 then return false end
    local dur = math.max(120, tonumber(durationMs) or 420)
    local target = now + dur
    if target > (tonumber(self._pttPulseUntil) or 0) then
        self._pttPulseUntil = target
    end
    return true
end

function Window:componentByID(id)
    for _, comp in ipairs(self.skin and self.skin.components or {}) do
        if comp.id == id then return comp end
    end
    return nil
end

function Window:turnRotaryControl(id, delta)
    local comp = self:componentByID(id)
    if not comp then return false end
    local steps = math.floor(tonumber(delta) or 0)
    if steps == 0 then return false end
    local detents = math.max(1, tonumber(comp.detents) or 8)
    local action = string.lower(tostring(comp.action or comp.id or ""))
    local isVol = (action == "volume" or action == "vol" or id == "volume")

    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    self._knobDetents = self._knobDetents or {}
    self._knobAnim = self._knobAnim or {}

    -- Always start from the exact live visual position (never a stale detent)
    local startPos
    local prevAnim = self._knobAnim[id]
    if prevAnim and now and prevAnim.startMs and prevAnim.durationMs
        and now < (tonumber(prevAnim.untilMs) or 0)
    then
        local t = math.max(0, math.min(1, (now - prevAnim.startMs) / math.max(1, prevAnim.durationMs)))
        local ease = 1 - (1 - t) * (1 - t) * (1 - t)
        startPos = (tonumber(prevAnim.from) or 0) + ((tonumber(prevAnim.to) or 0) - (tonumber(prevAnim.from) or 0)) * ease
    elseif isVol and ((self.context and self.context.powered)
        or self._knobDetents[id] == nil)
    then
        local info = self.readRadioTelemetry and self:readRadioTelemetry() or nil
        local vol = math.max(0, math.min(1, tonumber(info and info.volume) or 0.5))
        startPos = vol * (detents - 1)
    else
        startPos = tonumber(self._knobDetents[id]) or 0
    end

    local ok = true
    if self.context and self.context.powered then
        if action == "channel" or action == "tune" or action == "freq" then
            self:cancelAutoScan()
            ok = self:tuneFrequency(steps * FREQ_STEP_KHZ)
            self._signalCache = nil
        elseif isVol then
            ok = self:stepVolume(steps)
        elseif action == "preset" then
            ok = self:cyclePreset()
        end
    end

    local targetPos = startPos + steps
    if isVol then
        if self.context and self.context.powered then
            local info = self.readRadioTelemetry and self:readRadioTelemetry() or nil
            local vol = math.max(0, math.min(1, tonumber(info and info.volume) or 0.5))
            targetPos = vol * (detents - 1)
        else
            targetPos = math.max(0, math.min(detents - 1, targetPos))
        end
    end
    self._knobDetents[id] = targetPos

    local dist = math.abs(targetPos - startPos)
    -- Single-detent steps snap crisply with zero rebound; multi-detent jumps
    -- smoothly sweep through every intermediate detent from Point A to Point B.
    if now and dist > 1.05 then
        local duration = math.min(260, math.max(90, math.floor(65 + dist * 42)))
        self._knobAnim[id] = {
            from = startPos,
            to = targetPos,
            startMs = now,
            durationMs = duration,
            untilMs = now + duration,
            dir = targetPos > startPos and 1 or -1,
        }
    else
        self._knobAnim[id] = nil
    end
    return ok
end

function Window:pressControl(name)
    name = tostring(name or "")
    if self._scanState then
        self:cancelAutoScan("SCAN CANCELLED")
    end
    self._pressedControl = name
    if name == "ptt" then self._pttHeld = true end
    return true
end

function Window:releaseControl(name)
    name = tostring(name or self._pressedControl or "")
    if self._pressedControl ~= name then return false end
    if name == "ptt" then self._pttHeld = false end
    self._pressedControl = nil
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    if now then
        self._buttonAnim = { id = name, untilMs = now + 110 }
    end
    return self:activateControl(name)
end

function Window:triggerControl(name)
    self:pressControl(name)
    return self:releaseControl(name)
end

return Window
