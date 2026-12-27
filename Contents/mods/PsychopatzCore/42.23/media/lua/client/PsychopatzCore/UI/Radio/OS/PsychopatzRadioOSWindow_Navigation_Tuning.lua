-- Frequency telemetry, tuning, memory saving, and rotary dial control for Radio OS.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Window = OS.Window
local Nav = Window.NavInternal
local safeDeviceCall = Nav.safeDeviceCall
local syncDeviceState = Nav.syncDeviceState
local snapChannelKhz = Nav.snapChannelKhz
local FREQ_STEP_KHZ = Nav.FREQ_STEP_KHZ
local DEFAULT_MIN_KHZ = Nav.DEFAULT_MIN_KHZ
local DEFAULT_MAX_KHZ = Nav.DEFAULT_MAX_KHZ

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
    if type(sig.onSaveCheck) == "function" then
        local okChk, allowed, denyMsg = pcall(sig.onSaveCheck, self.context, sig)
        if okChk and allowed == false then
            self:showToast(tostring(denyMsg or "EARN TRUST FIRST"), 2200)
            return false
        end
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
    safeDeviceCall(info.data, "setChannel", nextFreq)
    syncDeviceState(self, info.data)
    self._signalCache = nil
    self:emitRadioFlavor("tune", nil, 1200)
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
    if not self._customPresetsEnsured and PsychopatzCore.CustomRadio
        and type(PsychopatzCore.CustomRadio.EnsureDevicePresets) == "function"
    then
        self._customPresetsEnsured = true
        pcall(PsychopatzCore.CustomRadio.EnsureDevicePresets, info.data)
        info = self:readRadioTelemetry()
    end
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
