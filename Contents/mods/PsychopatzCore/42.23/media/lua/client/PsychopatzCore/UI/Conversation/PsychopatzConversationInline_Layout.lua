-- Layout, title formatting, quick-reply shaping, and overhead speech for Conversation.Inline.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Conversation = PsychopatzCore.Conversation
local Inline = Conversation.Inline
local I = Inline.Internal

local DEFAULT_WIDTH = I.DEFAULT_WIDTH
local DEFAULT_HEIGHT = I.DEFAULT_HEIGHT
local MAX_QUICK_REPLIES = 6
local MAX_TRANSCRIPT = 8

function I.currentPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

function I.screenBounds()
    local core = type(getCore) == "function" and getCore() or nil
    local w = core and type(core.getScreenWidth) == "function" and tonumber(core:getScreenWidth()) or 1280
    local h = core and type(core.getScreenHeight) == "function" and tonumber(core:getScreenHeight()) or 720
    return w, h
end

function I.resolveSurfaceProfile(spec, channel)
    local explicit = type(spec) == "table" and spec.surfaceProfile or nil
    if explicit == "radio" or explicit == "world" then return explicit end
    if channel and channel.isRemote == true then return "radio" end
    return "world"
end

function I.formatTitle(spec, channel, speakerName, isRadio)
    if type(spec) == "table" and spec.inlineTitle ~= nil then
        if type(spec.inlineTitle) == "table" then return spec.inlineTitle end
        if tostring(spec.inlineTitle) ~= "" then return tostring(spec.inlineTitle) end
    end
    if not isRadio then return speakerName end
    local freqKhz = channel and channel.freqKhz or nil
    local tag = nil
    local sig = type(spec) == "table"
        and (spec.signalInfo or (spec.context and spec.context.signalInfo)) or nil
    if type(sig) == "table" then
        local parts = {}
        if tonumber(sig.bars) then
            parts[#parts + 1] = tostring(math.floor(tonumber(sig.bars))) .. "/4"
        end
        if sig.bearing and tostring(sig.bearing) ~= "" and tostring(sig.bearing) ~= "HERE" then
            parts[#parts + 1] = tostring(sig.bearing)
        end
        if sig.distBand and tostring(sig.distBand) ~= "" then
            parts[#parts + 1] = tostring(sig.distBand)
        end
        if sig.quality and (string.upper(tostring(sig.quality)) == "WEAK" or string.upper(tostring(sig.quality)) == "DEGRADED") then
            parts[#parts + 1] = string.upper(tostring(sig.quality))
        end
        if #parts > 0 then tag = "[" .. table.concat(parts, " ") .. "]" end
    end
    if freqKhz then
        if tag then return string.format("CH %.1f %s  %s", freqKhz / 1000, tag, speakerName) end
        return string.format("CH %.1f  %s", freqKhz / 1000, speakerName)
    end
    if tag then return "RADIO " .. tag .. "  " .. speakerName end
    return "RADIO  " .. speakerName
end

function I.speakOverhead(state, player, speakerKind, speakerName, text)
    local spec = state and state.host and state.host.spec or (state and state.spec or nil)
    if spec and type(spec.onSpeakOverhead) == "function" then
        pcall(spec.onSpeakOverhead, player, speakerKind, speakerName, text, state.isRadio)
        return
    end
    if not player or type(player.Say) ~= "function" then return end
    text = tostring(text or "")
    if text == "" then return end
    if speakerKind == "player" then
        pcall(player.Say, player, text)
        return
    end
    local prefix = state and state.isRadio
        and ("[Radio - " .. tostring(speakerName or "Signal") .. "] ")
        or ("[" .. tostring(speakerName or "Contact") .. "] ")
    pcall(player.Say, player, prefix .. text)
end

local function isFarewellChoice(id, choice, src)
    return src.semanticRole == "farewell"
        or src.isFarewell == true
        or src.variant == "danger"
        or choice.close == true
        or tostring(id or "") == "goodbye"
end

function I.buildQuickReplies(choices, maxReplies)
    local limit = math.max(1, tonumber(maxReplies) or MAX_QUICK_REPLIES)
    local regular = {}
    local farewell = nil
    for i = 1, #(choices or {}) do
        local choice = choices[i]
        if type(choice) == "table" then
            local id = tostring(choice.id or tostring(i))
            local label = Inline.ResolveText(choice.text, id)
            local src = type(choice.source) == "table" and choice.source or choice
            local row = {
                id = id, label = label, enabled = choice.enabled ~= false,
                tooltip = choice.tooltip, semanticRole = src.semanticRole,
                isFarewell = isFarewellChoice(id, choice, src),
                variant = src.variant, _choice = choice,
            }
            if row.isFarewell and not farewell then
                farewell = row
            elseif #regular < (farewell and (limit - 1) or limit) then
                regular[#regular + 1] = row
            end
        end
    end
    local rows = {}
    local regLimit = farewell and math.max(0, limit - 1) or limit
    for i = 1, math.min(#regular, regLimit) do rows[#rows + 1] = regular[i] end
    if farewell then rows[#rows + 1] = farewell end
    return rows
end

function I.radioBodyRect(win)
    if not win then return nil end
    if type(win.visibleBodyRect) == "function" then
        local r = win:visibleBodyRect()
        if type(r) == "table" and tonumber(r.x) and tonumber(r.y) then return r end
    end
    if win.getX and win.getY then
        return {
            x = tonumber(win:getX()) or 0, y = tonumber(win:getY()) or 0,
            w = tonumber(win.getWidth and win:getWidth() or win.width) or 300,
            h = tonumber(win.getHeight and win:getHeight() or win.height) or 420,
        }
    end
    return nil
end

function I.positionPart(part, forceAnchor, state)
    if not part then return end
    local sw, sh = I.screenBounds()
    local w = tonumber(part.width) or DEFAULT_WIDTH
    local h = tonumber(part.height) or DEFAULT_HEIGHT
    local actualW = math.max(w, tonumber(part.getWidth and part:getWidth()) or w)
    local actualH = math.max(h, tonumber(part.getHeight and part:getHeight()) or h)
    if state and state.isRadio then
        local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
        local win = radioOS and type(radioOS.GetOpenWindow) == "function" and radioOS.GetOpenWindow(0) or nil
        local body = (win and not win._closed) and I.radioBodyRect(win) or nil
        if body then
            local x, y
            local gap = 6
            if (body.x + body.w + gap + actualW + 8) <= sw then
                x = body.x + body.w + gap
            elseif (body.x - gap - actualW) >= 8 then
                x = body.x - gap - actualW
            else
                x = math.floor(body.x + (body.w - actualW) * 0.5)
                y = math.max(12, body.y - actualH - gap)
            end
            if not y then
                local lcd = type(win.screenRect) == "function" and win:screenRect() or nil
                if type(lcd) == "table" and tonumber(lcd.y) and tonumber(lcd.h) then
                    local winY = tonumber(win.getY and win:getY() or win.y) or body.y
                    y = math.floor((winY + lcd.y + lcd.h * 0.5) - actualH * 0.5)
                else
                    y = math.floor(body.y + (body.h - actualH) * 0.5)
                end
            end
            x = math.max(8, math.min(sw - actualW - 8, x))
            y = math.max(8, math.min(sh - actualH - 8, y))
            state._lastRadioRect = { x = body.x, y = body.y, w = body.w, h = body.h, pw = actualW, ph = actualH }
            if type(part.setX) == "function" then part:setX(x) end
            if type(part.setY) == "function" then part:setY(y) end
            return
        end
    end
    if part.userMoved == true and not forceAnchor then
        local x = math.max(8, math.min(sw - actualW - 8, tonumber(part.getX and part:getX() or part.x) or 0))
        local y = math.max(8, math.min(sh - actualH - 8, tonumber(part.getY and part:getY() or part.y) or 0))
        if type(part.setX) == "function" then part:setX(x) end
        if type(part.setY) == "function" then part:setY(y) end
        return
    end
    local spec = state and state.host and state.host.spec or nil
    if spec and type(spec.resolveInlinePosition) == "function" then
        local ok, px, py = pcall(spec.resolveInlinePosition, part, actualW, actualH, sw, sh, state)
        if ok and tonumber(px) and tonumber(py) then
            if type(part.setX) == "function" then part:setX(math.max(8, math.min(sw - actualW - 8, math.floor(px)))) end
            if type(part.setY) == "function" then part:setY(math.max(8, math.min(sh - actualH - 8, math.floor(py)))) end
            return
        end
    end
    local saved = Inline._savedPosition
    local x, y
    if saved and tonumber(saved.x) and tonumber(saved.y) then
        x = math.max(8, math.min(sw - actualW - 8, math.floor(tonumber(saved.x))))
        y = math.max(8, math.min(sh - actualH - 8, math.floor(tonumber(saved.y))))
    end
    if not x or not y then
        x = math.max(16, math.floor((sw - actualW) * 0.5))
        y = math.max(24, math.floor(sh - actualH - 104))
    end
    if type(part.setX) == "function" then part:setX(x) end
    if type(part.setY) == "function" then part:setY(y) end
end

function I.destroyPart(part)
    if not part then return end
    if type(part.blurInput) == "function" then
        pcall(part.blurInput, part)
    elseif part.entry and type(part.entry.unfocus) == "function" then
        pcall(part.entry.unfocus, part.entry)
    end
    if type(part.setVisible) == "function" then pcall(part.setVisible, part, false) end
    if type(part.removeFromUIManager) == "function" then pcall(part.removeFromUIManager, part) end
end

function I.appendTranscript(state, kind, name, text)
    if not state or tostring(text or "") == "" then return false end
    local list = state.transcript or {}
    local last = list[#list]
    if last and last.speaker == kind and last.name == name and last.text == text then return false end
    list[#list + 1] = { speaker = kind, name = name, text = text }
    while #list > MAX_TRANSCRIPT do table.remove(list, 1) end
    state.transcript = list
    if state.host then state.host._transcript = list end
    return true
end

function I.syncTitleForState(state)
    if not state or not state.part or not state.host then return false end
    state.speakerName = state.host:resolveSpeakerLabel()
    local titleVal = I.formatTitle(state.host.spec, state.host.channel, state.speakerName, state.isRadio)
    state.part.title = type(titleVal) == "table" and titleVal or { fallback = titleVal }
    state.part._refreshDirty = true
    state.dirty = true
    return true
end
