-- Mod-agnostic Radio OS Signal & Scan Debug Inspector.
--
-- Displays active radio RF telemetry (range, condition, Tracking level, scan
-- phase), all registered SignalProviders across loaded mods, and every exposed
-- signal (both in-range and out-of-range) with Tune / Refresh / Clear Discovery
-- controls for rapid testing.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.RadioOS = PsychopatzCore.RadioOS or {}

local OS = PsychopatzCore.RadioOS
local SignalDebug = OS.SignalDebug or {}
OS.SignalDebug = SignalDebug

local Panel = ISCollapsableWindow:derive("PsychopatzRadioOSSignalDebugPanel")
SignalDebug.Panel = Panel

local function safeCall(target, method, ...)
    if not target or type(target[method]) ~= "function" then return nil end
    local ok, value = pcall(target[method], target, ...)
    if ok then return value end
    return nil
end

function SignalDebug.CanOpen(player)
    local Debug = PsychopatzCore and PsychopatzCore.Debug
    if not Debug or type(Debug.CanUse) ~= "function" then
        return false
    end
    local target = player or (getPlayer and getPlayer() or nil)
    local ok, allowed = pcall(Debug.CanUse, target)
    return ok and allowed == true
end

function Panel:new(x, y, width, height, radioWindow)
    local o = ISCollapsableWindow:new(x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    o.title = "Radio OS - Signal & Scan Debug"
    o.resizable = true
    o.radioWindow = radioWindow
    o.backgroundColor = { r = 0.08, g = 0.10, b = 0.12, a = 0.94 }
    o.borderColor = { r = 0.30, g = 0.42, b = 0.34, a = 0.9 }
    o._lastRefreshAt = 0
    return o
end

function Panel:createChildren()
    ISCollapsableWindow.createChildren(self)
    local top = self:titleBarHeight() + 146
    local btnH = 24
    local pad = 10
    local listH = math.max(120, self.height - top - btnH - pad * 2)

    self.listBox = ISScrollingListBox:new(pad, top, self.width - pad * 2, listH)
    self.listBox:initialise()
    self.listBox:instantiate()
    self.listBox.itemheight = 22
    self.listBox.selected = 1
    self.listBox.font = UIFont.Small
    self.listBox.backgroundColor = { r = 0.06, g = 0.08, b = 0.09, a = 0.95 }
    self.listBox.borderColor = { r = 0.25, g = 0.34, b = 0.28, a = 0.85 }
    self.listBox.doDrawItem = function(listSelf, y, item, alt)
        local row = item and item.item or nil
        if listSelf.selected == item.index then
            listSelf:drawRect(0, y, listSelf:getWidth(), listSelf.itemheight,
                0.35, 0.25, 0.55, 0.35)
        elseif alt then
            listSelf:drawRect(0, y, listSelf:getWidth(), listSelf.itemheight,
                0.15, 1, 1, 1)
        end
        local r, g, b = 0.78, 0.86, 0.80
        if row and not row.inRange then
            r, g, b = 0.55, 0.52, 0.50
        elseif row and row.persistence == "ephemeral" then
            r, g, b = 0.92, 0.78, 0.42
        elseif row and row.discovered then
            r, g, b = 0.52, 0.92, 0.62
        end
        listSelf:drawText(tostring(item.text or ""), 8, y + 3, r, g, b, 1, listSelf.font)
        return y + listSelf.itemheight
    end
    self:addChild(self.listBox)

    local btnY = self.height - btnH - pad
    local btnW = math.floor((self.width - pad * 7) / 6)
    self.btnTune = ISButton:new(pad, btnY, btnW, btnH, "Tune Selected", self, Panel.onTuneSelected)
    self.btnTune:initialise()
    self:addChild(self.btnTune)

    self.btnHail = ISButton:new(pad * 2 + btnW, btnY, btnW, btnH, "Hail / Intercept", self, Panel.onHailSelected)
    self.btnHail:initialise()
    self:addChild(self.btnHail)

    self.btnWear = ISButton:new(pad * 3 + btnW * 2, btnY, btnW, btnH, "Test Wear (-1)", self, Panel.onTestWear)
    self.btnWear:initialise()
    self:addChild(self.btnWear)

    self.btnRepair = ISButton:new(pad * 4 + btnW * 3, btnY, btnW, btnH, "Repair (+1)", self, Panel.onTestRepair)
    self.btnRepair:initialise()
    self:addChild(self.btnRepair)

    self.btnRefresh = ISButton:new(pad * 5 + btnW * 4, btnY, btnW, btnH, "Refresh", self, Panel.refreshData)
    self.btnRefresh:initialise()
    self:addChild(self.btnRefresh)

    self.btnClear = ISButton:new(pad * 6 + btnW * 5, btnY, btnW, btnH, "Clear Discovered", self, Panel.onClearDiscovered)
    self.btnClear:initialise()
    self:addChild(self.btnClear)

    self:refreshData()
end

function Panel:activeContext()
    local win = self.radioWindow
    if win and not win._closed and win.context then
        return win, win.context
    end
    local openWin = OS and OS.GetOpenWindow and OS.GetOpenWindow(0) or nil
    if openWin and not openWin._closed and openWin.context then
        self.radioWindow = openWin
        return openWin, openWin.context
    end
    return nil, nil
end

function Panel:refreshData()
    local win, ctx = self:activeContext()
    local Signals = OS and OS.Signals
    self.listBox:clear()
    self._summaryLines = {}
    if not ctx or not Signals then
        self._summaryLines[1] = "No active Radio OS window."
        return
    end
    local info = win.readRadioTelemetry and win:readRadioTelemetry() or {}
    local allSignals, effRange, lvl = Signals.QueryAll(ctx)
    local providers = Signals.ListProviders and Signals.ListProviders() or {}
    local modNames = {}
    for _, p in ipairs(providers) do
        modNames[#modNames + 1] = tostring(p.ownerModID or p.id)
    end
    local scanPhase = win._scanState and string.upper(tostring(win._scanState.phase or "swirl")) or "IDLE"
    local burstRem = win._scanState and tonumber(win._scanState.burstRemaining) or nil
    local baseRange = tonumber(safeCall(ctx.deviceData, "getTransmitRange")) or 0
    local burstChance = Signals.BurstLockChance and Signals.BurstLockChance(lvl) or 0
    local fringeChance = Signals.FringeLockChance and Signals.FringeLockChance(lvl) or 0
    local swirlMs = Signals.SwirlStepMs and Signals.SwirlStepMs(lvl) or 0
    local pauseMs = Signals.ListenPauseMs and Signals.ListenPauseMs(lvl) or 0
    local overshootPct = (lvl < 5) and 55 or 0
    local durInfo = (PsychopatzCore and PsychopatzCore.ItemDurability and ctx.device)
        and PsychopatzCore.ItemDurability.Get(ctx.device) or nil
    local condRatio = durInfo and tonumber(durInfo.ratio) or tonumber(ctx.conditionRatio)
    if condRatio == nil then
        local c = tonumber(ctx.condition)
        local cm = tonumber(ctx.conditionMax)
        condRatio = (c ~= nil and cm ~= nil and cm > 0) and math.max(0, math.min(1, c / cm)) or 1.0
    end
    local condMult = 0.70 + 0.30 * condRatio
    local skillMult = 1.0 + 0.025 * lvl
    local inRangeCount = 0
    for _, sig in ipairs(allSignals) do
        if sig.inRange then inRangeCount = inRangeCount + 1 end
    end
    self._summaryLines[1] = string.format(
        "Device: %s | Freq: %.1f MHz | Scan: %s%s",
        tostring(ctx.fullType or "?"),
        (tonumber(info.freq) or 0) / 1000,
        scanPhase,
        burstRem and string.format(" (burst %d)", burstRem) or ""
    )
    self._summaryLines[2] = string.format(
        "Tracking Lv %d | BurstLock: %.0f%% | Fringe(1b): %.0f%% | Step: %dms / Pause: %dms | Overshoot: %d%%",
        lvl,
        burstChance * 100,
        fringeChance * 100,
        swirlMs,
        pauseMs,
        overshootPct
    )
    self._summaryLines[3] = string.format(
        "Range: %.0f = %.0f * %.2f(cond %.0f%%) * %.3f(skill +%d%%) | Providers (%d): %s",
        effRange,
        baseRange,
        condMult,
        condRatio * 100,
        skillMult,
        math.floor(lvl * 2.5 + 0.5),
        #providers,
        #modNames > 0 and table.concat(modNames, ", ") or "none"
    )
    local last = win._lastScanDebug
    local rollLine
    if last then
        if last.roll ~= nil then
            rollLine = string.format(
                "Last Roll: %s | rolled %.1f%% <= %.0f%%%s",
                tostring(last.outcome),
                last.roll * 100,
                (tonumber(last.chance) or 0) * 100,
                last.targetFreqKhz and string.format(" (%.1f MHz %db)", last.targetFreqKhz / 1000, last.targetBars or 0) or ""
            )
        else
            rollLine = string.format("Last Roll: %s (no eligible in-range target)", tostring(last.outcome))
        end
    else
        rollLine = "Last Roll: (start SCAN to observe Tracking rolls)"
    end
    self._summaryLines[4] = string.format(
        "Signals: %d total (%d in range, %d OOR) | %s",
        #allSignals, inRangeCount, #allSignals - inRangeCount, rollLine
    )
    local maintLvl = Signals.GetMaintenanceLevel and Signals.GetMaintenanceLevel(ctx.player) or 0
    local wearPct, baseWearPct, maintMult, trackMult = 0, 0, 1, 1
    if Signals.EffectiveScanWearChance then
        wearPct, baseWearPct, maintMult, trackMult = Signals.EffectiveScanWearChance(lvl, maintLvl)
    end
    local durInfo = (PsychopatzCore and PsychopatzCore.ItemDurability and ctx.device)
        and PsychopatzCore.ItemDurability.Get(ctx.device) or nil
    self._summaryLines[5] = string.format(
        "Wear/Burst: %.2f%% = %.1f%% * M:%.2f[Lv%d] * T:%.2f[Lv%d] | Cond: %s",
        wearPct,
        baseWearPct,
        maintMult,
        maintLvl,
        trackMult,
        lvl,
        durInfo and string.format("%d/%d (%.0f%% %s)", durInfo.current, durInfo.max, durInfo.ratio * 100, tostring(durInfo.kind)) or "n/a"
    )
    local wdbg = self._lastDurDebug or win._lastWearDebug
    if type(wdbg) == "table" then
        if wdbg.rollPct ~= nil then
            self._summaryLines[6] = string.format(
                "Durability [%s]: %s | rolled %.2f%% < %.2f%%%s",
                tostring(wdbg.source or "scan"),
                tostring(wdbg.status or "?"),
                wdbg.rollPct,
                tonumber(wdbg.effectivePct) or 0,
                (wdbg.previous ~= nil and wdbg.current ~= nil)
                    and string.format(" | %d->%d/%d (%s)", wdbg.previous, wdbg.current, wdbg.max or 0, tostring(wdbg.kind or "?"))
                    or ""
            )
        else
            self._summaryLines[6] = string.format(
                "Durability [%s]: %s | delta=%+d | %s->%s/%s | kind=%s",
                tostring(wdbg.source or "debug"),
                tostring(wdbg.status or "?"),
                tonumber(wdbg.delta) or 0,
                tostring(wdbg.previous or "?"),
                tostring(wdbg.current or "?"),
                tostring(wdbg.max or "?"),
                tostring(wdbg.kind or "?")
            )
        end
    else
        self._summaryLines[6] = "Durability: (click Test Wear (-1) / Repair (+1) or run SCAN to inspect wear math)"
    end
    local player = ctx.player
    for _, sig in ipairs(allSignals) do
        local discovered = Signals.IsDiscovered and Signals.IsDiscovered(player, sig.id) == true
        sig.discovered = discovered
        local statusTag = sig.inRange
            and string.format("%d/4", sig.bars)
            or "OOR"
        local effLockPct = 0
        if sig.inRange then
            effLockPct = (sig.bars >= 2 and burstChance or (burstChance * fringeChance)) * 100
        end
        local kindTag = (sig.persistence == "ephemeral") and "TEMP" or "PERM"
        local discTag = discovered and "KNOWN" or "NEW"
        local distText = sig.global and "GLOBAL" or string.format("%.0ft", sig.distance)
        local line = string.format(
            "[%s] %.1f MHz | Lk:%2.0f%% | %-18s [%s|%s|%s] %s (%s)",
            statusTag,
            sig.freqKhz / 1000,
            effLockPct,
            string.sub(tostring(sig.title or sig.id), 1, 18),
            kindTag,
            discTag,
            tostring(sig.ownerModID or sig.providerID),
            distText,
            tostring(sig.id)
        )
        self.listBox:addItem(line, sig)
    end
    if #allSignals == 0 then
        self.listBox:addItem("(No signals registered by loaded mods)", nil)
    end
    self._lastRefreshAt = getTimeInMillis and tonumber(getTimeInMillis()) or 0
end

function Panel:onTuneSelected()
    local win, ctx = self:activeContext()
    if not win or not ctx or not ctx.deviceData then return end
    local item = self.listBox.items[self.listBox.selected]
    local sig = item and item.item or nil
    if not sig or not sig.freqKhz then return end
    if win.cancelAutoScan then win:cancelAutoScan() end
    if win.tuneToFrequency then
        win:tuneToFrequency(sig.freqKhz, string.format("DEBUG TUNE %.1f MHZ", sig.freqKhz / 1000))
    end
    self:refreshData()
end

function Panel:onHailSelected()
    local win, ctx = self:activeContext()
    if not win or not ctx then return end
    local item = self.listBox.items[self.listBox.selected]
    local sig = item and item.item or nil
    if not sig or not sig.freqKhz then return end
    if win.cancelAutoScan then win:cancelAutoScan() end
    if win.tuneToFrequency then
        win:tuneToFrequency(sig.freqKhz)
    end
    if sig.persistence == "ephemeral" then
        if type(win.handleFrequencyLock) == "function" then
            pcall(win.handleFrequencyLock, win, sig)
        elseif type(sig.onLock) == "function" then
            pcall(sig.onLock, ctx, win, sig)
        end
    elseif type(sig.onContact) == "function" then
        pcall(sig.onContact, ctx, win, sig)
    end
    self:refreshData()
end

function Panel:applyDebugDurability(delta)
    local win, ctx = self:activeContext()
    local target = ctx and (ctx.device or ctx.activatedDevice) or nil
    local durability = (PsychopatzCore and PsychopatzCore.ItemDurability)
        or (pcall(require, "PsychopatzCore/Inventory/PsychopatzItemDurability")
            and PsychopatzCore.ItemDurability or nil)
    if not target or not durability or type(durability.Mutate) ~= "function" then
        self._lastDurDebug = { source = "debug", status = "unavailable", delta = delta }
        self:refreshData()
        return
    end
    local before = durability.Get(target)
    local ok, status, res = durability.Mutate(target, delta, {
        player = ctx and ctx.player or nil,
        minCondition = 0,
        allowBreak = false,
        silent = true,
        reason = "radio_debug_test",
    })
    local entry = {
        source = "debug",
        status = ok and tostring(status or "applied") or ("err:" .. tostring(status)),
        delta = delta,
        previous = (type(res) == "table" and res.previous) or (before and before.current) or nil,
        current = (type(res) == "table" and res.current) or (before and before.current) or nil,
        max = (type(res) == "table" and res.max) or (before and before.max) or nil,
        kind = (type(res) == "table" and res.kind) or (before and before.kind) or nil,
    }
    if win then
        win._lastWearDebug = entry
        self._lastDurDebug = nil
    else
        self._lastDurDebug = entry
    end
    if win and PsychopatzCore.RadioOS
        and type(PsychopatzCore.RadioOS.RefreshWindowCondition) == "function"
    then
        PsychopatzCore.RadioOS.RefreshWindowCondition(win)
    elseif win and win.context and type(res) == "table" then
        win.context.condition = res.current
        win.context.conditionMax = res.max
        win.context.conditionRatio = res.ratio
    end
    if win and type(res) == "table" and res.broken == true then
        if type(win.enforceBrokenState) == "function" then
            win:enforceBrokenState(true)
        elseif ctx and ctx.deviceData then
            safeCall(ctx.deviceData, "setIsTurnedOn", false)
            if win.showToast then win:showToast("RADIO BROKEN", 2000) end
        end
    end
    self:refreshData()
end

function Panel:onTestWear()
    self:applyDebugDurability(-1)
end

function Panel:onTestRepair()
    self:applyDebugDurability(1)
end

function Panel:onClearDiscovered()
    local _, ctx = self:activeContext()
    local player = ctx and ctx.player or nil
    local modData = player and safeCall(player, "getModData") or nil
    if type(modData) == "table" then
        modData.pcRadioDiscovered = {}
    end
    self:refreshData()
end

function Panel:prerender()
    ISCollapsableWindow.prerender(self)
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if now > 0 and (now - (self._lastRefreshAt or 0)) >= 750 then
        self:refreshData()
    end
    local y = self:titleBarHeight() + 8
    for _, line in ipairs(self._summaryLines or {}) do
        self:drawText(line, 12, y, 0.84, 0.92, 0.86, 1, UIFont.Small)
        y = y + 18
    end
end

function Panel:close()
    if SignalDebug._instance == self then
        SignalDebug._instance = nil
    end
    ISCollapsableWindow.close(self)
end

function SignalDebug.Open(radioWindow)
    local player = radioWindow and radioWindow.context and radioWindow.context.player
        or (getPlayer and getPlayer() or nil)
    if not SignalDebug.CanOpen(player) then
        return nil
    end
    local existing = SignalDebug._instance
    if existing and existing.isVisible and existing:isVisible() then
        existing.radioWindow = radioWindow or existing.radioWindow
        existing:refreshData()
        existing:bringToTop()
        return existing
    end
    local w, h = 760, 490
    local sw = getCore and getCore():getScreenWidth() or 1280
    local sh = getCore and getCore():getScreenHeight() or 720
    local panel = Panel:new(math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h, radioWindow)
    panel:initialise()
    panel:addToUIManager()
    panel:bringToTop()
    SignalDebug._instance = panel
    return panel
end

local DebugHub = PsychopatzCore and PsychopatzCore.DebugHub
local Text = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"
if DebugHub and type(DebugHub.RegisterTool) == "function" then
    DebugHub.RegisterTool({
        id = "psychopatz.radioSignals",
        source = "Psychopatz Core",
        order = 36,
        title = Text.Get("UI_PsychopatzCore_Radio_SignalDebug", "Radio Signal Debug"),
        description = Text.Get("UI_PsychopatzCore_Radio_SignalDebugDesc",
            "Inspect registered radio signal providers, range math, and Tracking scan state."),
        available = function()
            return SignalDebug.CanOpen(getPlayer and getPlayer() or nil)
        end,
        action = function()
            local openWin = OS and OS.GetOpenWindow and OS.GetOpenWindow(0) or nil
            return SignalDebug.Open(openWin)
        end,
    })
end

return SignalDebug
