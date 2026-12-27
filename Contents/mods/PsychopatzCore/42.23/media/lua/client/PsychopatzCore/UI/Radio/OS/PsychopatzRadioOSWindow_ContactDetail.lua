-- Contact detail and portrait presentation for the Core Radio OS window.
-- Strictly honors header.footerY so metadata and action pills NEVER collide
-- with the bottom hardware softkey bar at any resolution or zoom scale.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Text = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"
local Window = OS.Window

local function tr(key, fallback)
    return Text.Get(key, fallback)
end

local function text(value, fallback)
    value = tostring(value or "")
    return value ~= "" and value or fallback
end

function Window:contactDetailActions(entry)
    local out = {}
    for _, act in ipairs(type(entry and entry.actions) == "table" and entry.actions or {}) do
        if type(act) == "table" and act.id then
            out[#out + 1] = act
        end
    end
    if entry and tonumber(entry.freqKhz) and tonumber(entry.freqKhz) > 0 then
        out[#out + 1] = {
            id = "core:tune_contact",
            label = tr("UI_PsychopatzCore_Radio_Tune", "Tune"),
        }
        local Signals = OS and OS.Signals or nil
        local hasSlot = entry.isMemory == true
            or (Signals and type(Signals.FindMemorySlot) == "function"
                and Signals.FindMemorySlot(self.context, entry.freqKhz) ~= nil)
        if hasSlot then
            out[#out + 1] = {
                id = "core:delete_memory",
                label = tr("UI_PsychopatzCore_Radio_Del", "Del"),
            }
        end
    end
    return out
end

function Window:updatePortrait()
    local panel = self.portraitPanel
    local entry = self.selectedContact
    if not panel or not entry or not entry.portraitDescriptor then
        if panel then panel:setVisible(false) end
        return
    end
    local ok = false
    if type(panel.setTarget) == "function" then
        ok = pcall(panel.setTarget, panel, nil,
            entry.portraitDescriptor, true)
    end
    if ok then panel:setVisible(true) else panel:setVisible(false) end
end

function Window:layoutPortrait()
    local panel = self.portraitPanel
    if not panel then return end
    local screen = self:screenRect()
    local metrics = self:screenMetrics()
    local usableH = math.max(1, screen.h - metrics.padY * 2 - metrics.footerHeight - metrics.fontHeight - 8)
    local width = math.max(1, math.min(math.floor(screen.w * 0.36), usableH))
    if panel.setPortraitBounds then
        panel:setPortraitBounds(screen.x + metrics.padX,
            screen.y + metrics.padY + metrics.fontHeight + 6, width, usableH)
    else
        panel:setX(screen.x + metrics.padX)
        panel:setY(screen.y + metrics.padY + metrics.fontHeight + 6)
        panel:setWidth(width)
        panel:setHeight(usableH)
    end
end

function Window:drawContactDetail()
    local entry = self.selectedContact
    local screen = self:screenRect()
    local color = self:screenColors()
    local muted = { r = color.r * 0.72, g = color.g * 0.72, b = color.b * 0.72, a = 1 }
    local header = self:drawScreenHeader(
        entry and entry.title or tr("UI_PsychopatzCore_Radio_Contact", "CONTACT"),
        nil
    )
    local metrics = header.metrics
    local x = metrics.x
    if entry and entry.portraitDescriptor then
        x = screen.x + math.floor(screen.w * 0.42)
    end
    local width = math.max(1, (metrics.x + metrics.width) - x)
    local contentBottom = header.footerY - 3
    local y = header.contentY + 1

    -- Line 1: Frequency + Bearing/Distance metadata (when available)
    local metaParts = {}
    if entry and tonumber(entry.freqKhz) and tonumber(entry.freqKhz) > 0 then
        metaParts[#metaParts + 1] = string.format("%.1f MHz", tonumber(entry.freqKhz) / 1000)
    end
    if entry and entry.bearing and entry.bearing ~= "HERE" and entry.distBand then
        metaParts[#metaParts + 1] = tostring(entry.bearing) .. " " .. tostring(entry.distBand)
    elseif entry and entry.inRange == false then
        metaParts[#metaParts + 1] = "OUT OF RANGE"
    end
    if #metaParts > 0 and (y + metrics.fontHeight) <= contentBottom then
        self:drawTextClipped(table.concat(metaParts, "  "), x, y, width, color, nil, 1)
        y = y + metrics.lineHeight
    end

    -- Line 2: Live status or feedback (never overlaps pills or footer)
    local statusVal = self.statusText
        or text(entry and entry.status, tr("UI_PsychopatzCore_Radio_Ready", "READY"))
    if (y + metrics.fontHeight) <= contentBottom then
        self:drawTextClipped(string.upper(statusVal), x, y, width, muted, nil, 1)
        y = y + metrics.lineHeight
    end

    -- Action pill strip pinned cleanly above the hardware softkey footer
    local actions = self:contactDetailActions(entry)
    local pillH = math.max(metrics.fontHeight + 4, 14)
    local pillY = math.max(y + 2, contentBottom - pillH)
    if (pillY + pillH) > contentBottom then
        pillY = math.max(header.contentY, contentBottom - pillH)
    end
    if #actions == 0 then
        if (pillY + metrics.fontHeight) <= contentBottom then
            self:drawTextClipped(
                tr("UI_PsychopatzCore_Radio_NoAction", "NO ACTION"),
                x, pillY, width, muted, nil, 1)
        end
        return
    end

    local actionIndex = math.max(1, math.min(#actions, tonumber(self.contactActionIndex) or 1))
    self.contactActionIndex = actionIndex
    local gap = 3
    local count = #actions
    local pillW = math.max(24, math.floor((width - gap * (count - 1)) / count))
    for i = 1, count do
        local act = actions[i]
        local px = x + (i - 1) * (pillW + gap)
        local pw = (i == count) and math.max(1, (x + width) - px) or pillW
        local selected = (i == actionIndex)
        if selected then
            if self.drawRect then
                self:drawRect(px, pillY, pw, pillH, 0.28,
                    color.r * 0.5, color.g * 0.6, color.b * 0.5)
            end
            if self.drawRectBorder then
                self:drawRectBorder(px, pillY, pw, pillH, 0.85,
                    color.r, color.g, color.b)
            end
        elseif self.drawRectBorder then
            self:drawRectBorder(px, pillY, pw, pillH, 0.30,
                color.r, color.g, color.b)
        end
        local rawLabel = string.upper(tostring(act.label or act.id or "OK"))
        local label = selected and ("> " .. rawLabel) or rawLabel
        local lw = math.min(pw - 4, self:textWidth(label))
        local tx = px + math.max(2, math.floor((pw - lw) / 2))
        local ty = pillY + math.floor((pillH - metrics.fontHeight) / 2)
        self:drawTextClipped(label, tx, ty, math.max(1, pw - 4),
            selected and color or muted, nil, 1)
    end
end

function Window:contactDetailActionAt(x, y)
    if not self.selectedContact then return nil end
    local header = self:headerLayout(nil)
    if y >= header.contentY and y < header.footerY and self:isInside(header.metrics.screen, x, y) then
        return { kind = "contact_action" }
    end
    return nil
end

return Window
