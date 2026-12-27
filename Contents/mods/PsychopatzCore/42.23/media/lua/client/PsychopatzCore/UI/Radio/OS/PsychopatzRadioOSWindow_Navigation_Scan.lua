-- Auto-scan state machine and erratic dial sweep for the Radio OS window.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Window = OS.Window
local Nav = Window.NavInternal
local safeDeviceCall = Nav.safeDeviceCall
local syncDeviceState = Nav.syncDeviceState
local snapChannelKhz = Nav.snapChannelKhz
local FREQ_STEP_KHZ = Nav.FREQ_STEP_KHZ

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
    local isHam = Signals.IsHamContext and Signals.IsHamContext(self.context) == true
    local lvl = Signals.GetTrackingLevel(self.context and self.context.player)
    local swirlMs = Signals.SwirlStepMs(lvl)
    if isHam then swirlMs = math.max(24, math.floor(swirlMs * 0.75)) end
    local pauseMs = Signals.ListenPauseMs(lvl)
    if isHam then pauseMs = math.max(45, math.floor(pauseMs * 0.75)) end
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
        Signals.DrainBattery(self.context, 0.002)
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

    if scan.phase == "pause" then
        scan.phase = "swirl"
        if randFloat() < 0.80 then
            scan.burstDir = -(scan.burstDir or 1)
        end
        scan.burstRemaining = randInt(3, 8)
        scan.nextStepAt = now + scan.swirlMs
        return true
    end

    if scan.phase == "homing" and scan.target then
        local dir = scan.burstDir or 1
        self._knobDetents = self._knobDetents or {}
        self._knobDetents["tune"] = (tonumber(self._knobDetents["tune"]) or 0) + dir
        self._knobAnim = self._knobAnim or {}
        self._knobAnim["tune"] = nil

        scan.homingSteps = (tonumber(scan.homingSteps) or 1) - 1
        if scan.homingSteps <= 0 then
            if scan.overshoot then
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

    local dir = scan.burstDir or 1
    self._knobDetents = self._knobDetents or {}
    self._knobDetents["tune"] = (tonumber(self._knobDetents["tune"]) or 0) + dir
    self._knobAnim = self._knobAnim or {}
    self._knobAnim["tune"] = nil

    local nextFreq = snapChannelKhz(curFreq + dir * FREQ_STEP_KHZ, scan.minFreq, scan.maxFreq, FREQ_STEP_KHZ)
    scan.displayFreq = nextFreq
    scan.burstRemaining = (tonumber(scan.burstRemaining) or 1) - 1

    if scan.burstRemaining <= 0 then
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
            end
        end
        local isHam = Signals and Signals.IsHamContext and Signals.IsHamContext(self.context) == true
        local burstChance = (Signals and Signals.BurstLockChance and Signals.BurstLockChance(lvl, isHam)) or 0.5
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
