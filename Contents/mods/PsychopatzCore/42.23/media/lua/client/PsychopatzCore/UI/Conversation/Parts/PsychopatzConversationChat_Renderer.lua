local Chat = PsychopatzConversationChat
local Internal = Chat.Internal
local Text = Internal.Text
local Typing = Internal.Typing
local TextReveal = Internal.TextReveal
local traceTypingRender = Internal.traceTypingRender
local fontHeight = Internal.fontHeight
local textWidth = Internal.textWidth
local drawFormattedLine = Internal.drawFormattedLine

local function resolveSpeakerLabelForLayout(part, layout)
    local speaker = layout.message and layout.message.speaker or layout.speaker
    local isPlayer = speaker == "player"
    local ctx = part.owner and part.owner.spec and part.owner.spec.context or nil
    if isPlayer then
        local selfLabel = ctx and ctx.playerSelfLabel
        if type(selfLabel) ~= "string" or selfLabel == "" then
            local candidate = ctx and (ctx.playerName or ctx.playerFullName)
            local lower = type(candidate) == "string" and string.lower(candidate) or ""
            if lower ~= "" and lower ~= "stranger" and lower ~= "unknown" then
                selfLabel = candidate
            end
        end
        return string.upper(selfLabel or Text.Resolve({
            key = "UI_PsychopatzConversation_You",
            fallback = "YOU",
        }))
    end
    local npcName = ctx and ctx.npcName
        or Text.Resolve({
            key = "UI_PsychopatzConversation_NPC",
            fallback = "NPC",
        })
    if layout.message then
        local msgSpeakerID = layout.message.speakerID or layout.message.npcUUID
        local activeNpcID = part.owner and part.owner.spec and part.owner.spec.npcID
        local resolver = ctx and ctx.resolveSpeakerName
        if type(resolver) == "function" and msgSpeakerID then
            local ok, resolved = pcall(resolver, msgSpeakerID)
            if ok and type(resolved) == "string" and resolved ~= "" then
                npcName = resolved
            end
        elseif ctx and ctx.identityNameKnown == false
            and (not activeNpcID or not msgSpeakerID
                or tostring(msgSpeakerID) == tostring(activeNpcID))
        then
            -- Never leak a stale persisted speakerName when live
            -- knowledge says the player does not know this person yet.
            npcName = ctx.npcName or npcName
        elseif layout.message.speakerName then
            npcName = layout.message.speakerName
        end
    end
    return string.upper(tostring(npcName))
end

local function speakerContextSig(part)
    local spec = part.owner and part.owner.spec or nil
    local ctx = spec and spec.context or nil
    return tostring(ctx and ctx.npcName or "")
        .. "\031" .. tostring(ctx and ctx.identityNameKnown)
        .. "\031" .. tostring(ctx and (ctx.playerSelfLabel or ctx.playerName or ctx.playerFullName) or "")
        .. "\031" .. tostring(spec and spec.npcID or "")
        .. "\031" .. tostring(ctx and ctx.resolveSpeakerName or "")
end

function Internal.renderRow(part, layout, contentAlpha, lineH, headerHeight)
    local typingLayout
    local typingX
    local typingY
    local speaker = layout.message and layout.message.speaker or layout.speaker
    local player = speaker == "player"
    local x = player and (part.width - layout.width - 14) or 14
    local y = layout.y - (part.maximumScroll - (part.scrollOffset or 0))
    local color = player
        and { r = 0.055, g = 0.235, b = 0.19 }
        or { r = 0.125, g = 0.145, b = 0.135 }
    local accent = player
        and { r = 0.25, g = 0.92, b = 0.70 }
        or part:getAccentColor()

    local clipTop = headerHeight + 2
    local clipBottom = part.height - 3
    if y + layout.height > clipTop and y < clipBottom then
        local drawTop = math.max(y, clipTop)
        local drawBottom = math.min(y + layout.height, clipBottom)
        local drawH = drawBottom - drawTop
        if not layout.typing and drawH > 0 then
            local shadowTop = math.max(y + 4, clipTop)
            local shadowBottom = math.min(y + 4 + layout.height, clipBottom)
            if shadowBottom > shadowTop then
                part:drawRect(x + 3, shadowTop, layout.width, shadowBottom - shadowTop,
                    contentAlpha * 0.38, 0, 0, 0)
            end
            part:drawRect(x, drawTop, layout.width, drawH, contentAlpha * 0.92,
                color.r, color.g, color.b)
            part:drawRectBorder(
                x, drawTop, layout.width, drawH,
                contentAlpha * 0.44, accent.r, accent.g, accent.b
            )
            local tailY = y + layout.height - 10
            if tailY >= clipTop and tailY + 6 <= clipBottom then
                local tailX = player and x + layout.width - 8 or x - 5
                part:drawRect(tailX, tailY, 8, 6,
                    contentAlpha * 0.9, color.r, color.g, color.b)
            end
            local railX = player and x + layout.width - 3 or x
            part:drawRect(railX, drawTop, 3, drawH, contentAlpha * 0.92,
                accent.r, accent.g, accent.b)
        end
        if layout.typing then
            typingLayout = layout
            typingX = x
            typingY = y
        end
        local speakerUpper = layout.speakerLabelUpper
        if not speakerUpper then
            speakerUpper = resolveSpeakerLabelForLayout(part, layout)
            layout.speakerLabelUpper = speakerUpper
        end
        if y + 4 >= clipTop and y + 4 + lineH <= clipBottom + 2 then
            part:drawText(
                speakerUpper,
                x + 10,
                y + 4,
                accent.r,
                accent.g,
                accent.b,
                contentAlpha * 0.9,
                UIFont.Small
            )
        end
        if layout.typing then
            local ty = y + 20
            if ty >= clipTop and ty + lineH <= clipBottom + 2 then
                part:drawText(
                    Typing.GetText(),
                    x + 10,
                    ty,
                    0.74,
                    0.91,
                    0.82,
                    contentAlpha,
                    UIFont.Small
                )
            end
        else
            local revealState = layout.message and layout.message._revealState or nil
            if revealState and not revealState.complete and TextReveal then
                local visibleWords, _, _, _, isComplete = TextReveal.Sample(revealState)
                if isComplete then
                    layout.message.revealComplete = true
                    layout.message._revealState = nil
                    if part._activeReveal == revealState then
                        part._activeReveal = nil
                    end
                    local lineIndex
                    for lineIndex = 1, #layout.lines do
                        local ly = y + 20 + (lineIndex - 1) * lineH
                        if ly >= clipTop - 1 and ly + lineH <= clipBottom + 2 then
                            drawFormattedLine(
                                part,
                                layout.lines[lineIndex],
                                x + 10,
                                ly,
                                { r = 0.93, g = 0.95, b = 0.92 },
                                accent,
                                contentAlpha,
                                type(layout.lines[lineIndex]) == "table"
                                    and layout.lines[lineIndex].kind or nil
                            )
                        end
                    end
                else
                    TextReveal.DrawFormattedLines(
                        part,
                        layout.lines,
                        x + 10,
                        y + 20,
                        lineH,
                        clipTop,
                        clipBottom,
                        { r = 0.93, g = 0.95, b = 0.92 },
                        accent,
                        contentAlpha,
                        visibleWords,
                        true,
                        nil,
                        textWidth
                    )
                end
            else
                local lineIndex
                for lineIndex = 1, #layout.lines do
                    local ly = y + 20 + (lineIndex - 1) * lineH
                    if ly >= clipTop - 1 and ly + lineH <= clipBottom + 2 then
                        drawFormattedLine(
                            part,
                            layout.lines[lineIndex],
                            x + 10,
                            ly,
                            { r = 0.93, g = 0.95, b = 0.92 },
                            accent,
                            contentAlpha,
                            type(layout.lines[lineIndex]) == "table"
                                and layout.lines[lineIndex].kind or nil
                        )
                    end
                end
            end
        end
        return typingLayout, typingX, typingY
    end
    return nil, nil, nil
end

function Internal.renderRows(part, contentAlpha, lineH, headerHeight)
    local typingLayout
    local typingX
    local typingY
    local sig = speakerContextSig(part)
    local layouts = part.messageLayout or {}
    if part._speakerContextSig ~= sig then
        for index = 1, #layouts do
            layouts[index].speakerLabelUpper = nil
        end
        part._speakerContextSig = sig
    end
    for index = 1, #layouts do
        local layout = layouts[index]
        local rowLayout, rowX, rowY = Internal.renderRow(
            part, layout, contentAlpha, lineH, headerHeight
        )
        if rowLayout then
            typingLayout = rowLayout
            typingX = rowX
            typingY = rowY
        end
    end
    return typingLayout, typingX, typingY
end

function Internal.renderScrollbar(part, contentAlpha, headerHeight)
    if part.maximumScroll > 0 then
        local trackY = headerHeight + 7
        local trackH = math.max(18, part.height - trackY - 8)
        local viewportH = math.max(1, part.height - headerHeight)
        local thumbH = math.max(18, trackH * (viewportH / part.contentHeight))
        local thumbY = trackY + (trackH - thumbH)
            * (1 - ((part.scrollOffset or 0) / part.maximumScroll))
        local accent = part:getAccentColor()
        part:drawRect(part.width - 7, trackY, 2, trackH,
            contentAlpha * 0.18, accent.r, accent.g, accent.b)
        part:drawRect(part.width - 8, thumbY, 4, thumbH,
            contentAlpha * 0.88, accent.r, accent.g, accent.b)
    end
end

function Internal.render(part)
    local contentAlpha = part:getContentOpacity()
    local lineH = fontHeight()
    if part.reveal <= 0 then
        if part.typingSpeaker then
            traceTypingRender(part, nil, nil, nil, false, contentAlpha, "reveal")
        end
        return
    end
    local headerHeight = part.headerHeight or 24
    local clipW = math.max(1, part.width - 5)
    local clipH = math.max(1, part.height - headerHeight - 5)
    local usedParentClamp = part.parent ~= nil and type(part.clampStencilRectToParent) == "function"
    if usedParentClamp then
        part:clampStencilRectToParent(2, headerHeight + 2, clipW, clipH)
    elseif type(part.setStencilRect) == "function" then
        part:setStencilRect(2, headerHeight + 2, clipW, clipH)
    end
    local typingLayout, typingX, typingY = Internal.renderRows(
        part, contentAlpha, lineH, headerHeight
    )
    if part.typingSpeaker then
        local visible = typingLayout ~= nil
        traceTypingRender(
            part,
            typingLayout,
            typingX,
            typingY,
            visible,
            contentAlpha,
            visible and "visible" or "clipped"
        )
    end
    if type(part.clearStencilRect) == "function" then
        part:clearStencilRect()
    end
    if part.parent and part.parent.psychopatzStencilActive == true
        and type(part.parent.setStencilRect) == "function"
    then
        part.parent:setStencilRect(0, 0, part.parent.width, part.parent.height)
    end
    Internal.renderScrollbar(part, contentAlpha, headerHeight)
end

return Internal
