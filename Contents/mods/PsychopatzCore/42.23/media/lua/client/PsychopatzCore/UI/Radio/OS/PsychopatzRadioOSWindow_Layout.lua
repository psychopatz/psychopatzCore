-- Measured LCD typography and responsive row geometry.
-- Keep layout math out of the renderer so every app and hit-test shares the
-- same clipped, resolution-aware metrics.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Window = OS.Window

local function safeMeasure(method, font, value)
    if not getTextManager then return nil end
    local manager = getTextManager()
    if not manager or type(manager[method]) ~= "function" then return nil end
    local ok, result = pcall(manager[method], manager, font, tostring(value or ""))
    return ok and tonumber(result) or nil
end

function Window:screenFont()
    local scale = tonumber(self.scale) or 1
    if scale < 1.25 and UIFont and UIFont.Tiny then
        return UIFont.Tiny
    end
    return (UIFont and UIFont.Small) or self._font
end

function Window:textWidth(value)
    value = tostring(value or "")
    local font = self:screenFont()
    local measured = safeMeasure("MeasureStringX", font, value)
    if measured then return math.max(1, measured) end
    return math.max(1, #value * 6)
end

function Window:ellipsizeText(value, width)
    value = tostring(value or "")
    width = math.max(1, tonumber(width) or 1)
    if self:textWidth(value) <= width then return value end
    local suffix = "..."
    if self:textWidth(suffix) > width then
        for length = #value, 1, -1 do
            local candidate = string.sub(value, 1, length)
            if self:textWidth(candidate) <= width then return candidate end
        end
        return ""
    end
    for length = #value, 0, -1 do
        local candidate = string.sub(value, 1, length) .. suffix
        if self:textWidth(candidate) <= width then return candidate end
    end
    return suffix
end

function Window:wrapText(value, width, maxLines)
    value = tostring(value or "")
    width = math.max(1, tonumber(width) or 1)
    maxLines = math.max(1, math.floor(tonumber(maxLines) or 1))
    if value == "" then return { "" } end

    local lines = {}
    local current = ""
    local truncated = false
    local function appendLine(line)
        if line == "" then return end
        lines[#lines + 1] = line
    end
    local function fitWord(word)
        if self:textWidth(word) <= width then return { word } end
        local chunks = {}
        local chunk = ""
        for index = 1, #word do
            local candidate = chunk .. string.sub(word, index, index)
            if chunk ~= "" and self:textWidth(candidate) > width then
                chunks[#chunks + 1] = chunk
                chunk = string.sub(word, index, index)
            else
                chunk = candidate
            end
        end
        if chunk ~= "" then chunks[#chunks + 1] = chunk end
        return chunks
    end

    for word in string.gmatch(value, "%S+") do
        local chunks = fitWord(word)
        for _, chunk in ipairs(chunks) do
            local candidate = current == "" and chunk
                or current .. " " .. chunk
            if current ~= "" and self:textWidth(candidate) > width then
                appendLine(current)
                current = chunk
            else
                current = candidate
            end
            if #lines >= maxLines then
                truncated = true
                break
            end
        end
        if truncated then break end
    end
    if not truncated then appendLine(current) end
    if #lines == 0 then lines[1] = "" end
    if #lines > maxLines then
        while #lines > maxLines do table.remove(lines) end
        truncated = true
    end
    if truncated then
        lines[maxLines] = self:ellipsizeText(lines[maxLines], width)
    end
    return lines
end

function Window:fitText(value, width, maxChars)
    local lines = self:wrapText(value, width, 1)
    local result = lines[1] or ""
    if maxChars and #result > tonumber(maxChars) then
        result = string.sub(result, 1, math.max(1, tonumber(maxChars) - 3))
            .. "..."
    end
    return result
end

function Window:screenMetrics()
    local screen = self:screenRect()
    local scale = tonumber(self.scale) or 1
    local font = self:screenFont()
    local fontHeight = safeMeasure("MeasureStringY", font, "Ag")
        or (font == (UIFont and UIFont.Tiny) and 10 or 14)
    -- Inset clear of the baked inner LCD bezel shadow on all device families.
    local padX = math.max(8, math.floor(screen.w * 0.055))
    local padY = math.max(6, math.floor(screen.h * 0.065))
    local innerW = math.max(1, screen.w - padX * 2)
    local innerH = math.max(1, screen.h - padY * 2)
    local lineHeight = math.max(fontHeight + math.max(2, math.floor(scale * 2)),
        math.floor(12 * scale))
    local footerHeight = innerH >= fontHeight * 5 and (fontHeight + 4) or 0
    local lineCount = math.max(1, math.floor((innerH - footerHeight)
        / math.max(1, lineHeight)))
    return {
        screen = screen,
        scale = scale,
        font = font,
        fontHeight = fontHeight,
        padding = padY,
        padX = padX,
        padY = padY,
        footerHeight = footerHeight,
        lineHeight = lineHeight,
        lineCount = lineCount,
        x = screen.x + padX,
        y = screen.y + padY,
        width = innerW,
        height = innerH,
    }
end

function Window:headerLayout(subtitle, options)
    options = options or {}
    local metrics = self:screenMetrics()
    local screen = metrics.screen
    local headerHeight = metrics.fontHeight + 5
    local lines = 1
    local showSubtitleInline = subtitle and options.showSubtitle == true
        and metrics.lineCount >= 4
    if showSubtitleInline then
        local subtitleLines = self:wrapText(subtitle, metrics.width, 1)
        lines = 1 + math.max(1, #subtitleLines)
        headerHeight = headerHeight + metrics.lineHeight
    end
    return {
        contentY = screen.y + metrics.padY + headerHeight,
        headerBottomY = screen.y + metrics.padY + headerHeight - 2,
        footerY = screen.y + screen.h - metrics.padY - metrics.footerHeight,
        subtitle = subtitle,
        metrics = metrics,
        lines = lines,
    }
end

function Window:screenListLayout(itemCount, preferredRows, selectedIndex, header)
    local metrics = self:screenMetrics()
    header = header or self._headerLayout
    local startY = header and header.contentY
        or (metrics.screen.y + metrics.padY)
    local bottomY = metrics.screen.y + metrics.screen.h - metrics.padY
        - metrics.footerHeight
    local gap = math.max(2, math.floor(3 * metrics.scale))
    local available = math.max(1, bottomY - startY)
    local minRowHeight = metrics.fontHeight + 5
    local desiredRows = preferredRows and math.max(1, tonumber(preferredRows) or 1) or 3
    local idealRowHeight = math.max(minRowHeight,
        math.min(metrics.fontHeight + 11, math.floor((available - gap * (desiredRows - 1)) / desiredRows)))
    local rowHeight = idealRowHeight + gap
    local maxRows = math.max(1, math.floor((available + gap) / math.max(1, rowHeight)))
    local targetRows = preferredRows and math.min(desiredRows, maxRows) or maxRows
    local visible = math.min(math.max(0, tonumber(itemCount) or 0), targetRows)
    local selected = math.max(1, tonumber(selectedIndex) or 1)
    local first = visible > 0
        and (math.floor((selected - 1) / visible) * visible + 1) or 1
    return {
        first = first,
        visible = visible,
        rowHeight = rowHeight,
        gap = gap,
        x = metrics.x,
        width = metrics.width,
        y = startY,
        metrics = metrics,
    }
end

function Window:screenRowRect(layout, offset)
    if not layout then return nil end
    local row = tonumber(offset) or 0
    local gap = layout.gap or math.max(2, math.floor(3 * layout.metrics.scale))
    return {
        x = layout.x,
        y = layout.y + row * layout.rowHeight,
        w = layout.width,
        h = math.max(1, layout.rowHeight - gap),
    }
end

return Window
