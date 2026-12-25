-- Core Character Window tabs with 1:1 Project Hoomans visual & formatting parity.
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

local Graph = require "PsychopatzCore/Actors/PsychopatzRelationshipGraph"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.CharacterWindow = PsychopatzCore.CharacterWindow or {}

local CW = PsychopatzCore.CharacterWindow

local function tr(key, fallback)
    if type(getText) == "function" and type(key) == "string" and key ~= "" then
        local ok, value = pcall(getText, key)
        if ok and value and value ~= "" and value ~= key then return tostring(value) end
    end
    return tostring(fallback or key or "")
end

local function capitalize(value)
    value = tostring(value or "")
    if value == "" then return "" end
    return string.upper(string.sub(value, 1, 1)) .. string.sub(value, 2)
end

local function humanizeEnum(value, fallback)
    local text = tostring(value or "")
    if text == "" then return tostring(fallback or "Unknown") end
    text = string.gsub(text, "_", " ")
    local words = {}
    for w in string.gmatch(text, "%S+") do words[#words + 1] = capitalize(string.lower(w)) end
    return #words > 0 and table.concat(words, " ") or tostring(fallback or "Unknown")
end

local function attitudeLabel(approval, respect)
    if Graph and type(Graph.ResolveAttitude) == "function" then
        return capitalize(Graph.ResolveAttitude(approval, respect))
    end
    return "Indifferent"
end

local function signed(v) return string.format("%+.1f", tonumber(v) or 0) end

local function fontHeight(font)
    font = font or (UIFont and UIFont.Small)
    if getTextManager then
        local tm = getTextManager()
        if tm and tm.getFontHeight and font then return tm:getFontHeight(font) end
    end
    return (UIFont and font == UIFont.Medium) and 18 or 14
end

local function ellipsize(text, font, maxWidth)
    text = tostring(text or "")
    local layout = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.Layout or nil
    if layout and type(layout.Ellipsize) == "function" then return layout.Ellipsize(text, font, maxWidth) end
    return text
end

local function safeDrawText(view, text, x, y, r, g, b, a, font)
    if view and type(view.drawText) == "function" then
        view:drawText(tostring(text or ""), x, y, r, g, b, a, font or (UIFont and UIFont.Small))
    end
end

local function safeDrawTextRight(view, text, x, y, r, g, b, a, font)
    if view and type(view.drawTextRight) == "function" then
        view:drawTextRight(tostring(text or ""), x, y, r, g, b, a, font or (UIFont and UIFont.Small))
    else
        safeDrawText(view, text, x - #tostring(text or "") * 6, y, r, g, b, a, font)
    end
end

local function drawLabelValue(view, label, value, x, y, labelWidth, valueAlpha)
    safeDrawTextRight(view, tostring(label), x + labelWidth, y, 1, 1, 1, 1, UIFont and UIFont.Small)
    safeDrawText(view, tostring(value), x + labelWidth + 10, y, 1, 1, 1, valueAlpha or 0.62, UIFont and UIFont.Small)
    return y + fontHeight(UIFont and UIFont.Small) + 6
end

local function resolveThemeColors()
    local ui = PsychopatzCore and PsychopatzCore.UI or nil
    local colors = ui and ui.Theme and ui.Theme.colors or nil
    return {
        text = (colors and colors.text) or { r = 0.92, g = 0.94, b = 0.96, a = 1 },
        muted = (colors and colors.textMuted) or { r = 0.65, g = 0.70, b = 0.76, a = 1 },
        accent = (colors and colors.accent) or { r = 0.38, g = 0.68, b = 0.78, a = 1 },
        warn = (colors and colors.warning) or { r = 0.92, g = 0.74, b = 0.32, a = 1 },
    }
end

CW.CoreTabsInternal = {
    tr = tr,
    humanizeEnum = humanizeEnum,
    fontHeight = fontHeight,
    ellipsize = ellipsize,
    safeDrawText = safeDrawText,
    safeDrawTextRight = safeDrawTextRight,
    drawLabelValue = drawLabelValue,
}

require "PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow_CoreTabs_Info"

local function renderDisclaimer(def, view, _, _, topY)
    local colors = resolveThemeColors()
    local lh = fontHeight(UIFont and UIFont.Small) + 6
    local w = math.max(180, (view.width or 480) - 48)
    local boxX = 24
    local boxY = math.max(topY + 28, math.floor((view.height or 320) * 0.22))
    local boxH = lh * 5 + 36
    if view.drawRect then view:drawRect(boxX, boxY, w, boxH, 0.72, 0.08, 0.11, 0.14) end
    if view.drawRectBorder then view:drawRectBorder(boxX, boxY, w, boxH, 0.75, colors.warn.r, colors.warn.g, colors.warn.b) end
    local req = tostring(def.requiresMod or "Project Hoomans")
    safeDrawText(view, "REQUIRES " .. string.upper(req),
        boxX + 16, boxY + 14, colors.warn.r, colors.warn.g, colors.warn.b, 1, UIFont and UIFont.Medium)
    safeDrawText(view, tr(def.disclaimerKey, def.disclaimer or ("This tab requires " .. req .. " for a more immersive experience.")),
        boxX + 16, boxY + 18 + lh, colors.text.r, colors.text.g, colors.text.b, 1, UIFont and UIFont.Small)
    safeDrawText(view, tr("UI_PC_Character_CoreTabsActiveHint", "Info, Profile, and Interactions remain fully active."),
        boxX + 16, boxY + 22 + lh * 3, colors.muted.r, colors.muted.g, colors.muted.b, 1, UIFont and UIFont.Small)
    return boxY + boxH + 16
end

CW.RenderDisclaimer = renderDisclaimer

local function formatInteractionTitle(ev)
    local raw = tostring((ev and (ev.title or ev.interactionType or ev.actID or ev.kind)) or "CONVERSATION")
    raw = string.gsub(raw, "^core%.social%.", "")
    raw = string.gsub(raw, "_", " ")
    return string.upper(raw)
end

function CW.RenderEstablishedBond(view, y, pad, lineHeight, color, muted, established, current, opts)
    opts = type(opts) == "table" and opts or {}
    local SocialBonds = PsychopatzCore
        and (PsychopatzCore.SocialBonds or (PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds)) or nil
    local bond = type(current) == "table" and type(current.bond) == "table" and current.bond or nil
    local badge, desc = nil, nil
    if bond and SocialBonds and type(SocialBonds.FormatBadge) == "function" then
        badge, desc = SocialBonds.FormatBadge(bond, current)
    end
    if not established and (not badge or badge == "") then return y end

    local indent, gapAfter = tonumber(opts.indent) or 10, tonumber(opts.gapAfter) or 10
    local font = UIFont and UIFont.Small
    safeDrawText(view, tr(opts.headerKey or "UI_PC_EstablishedRelationship", "ESTABLISHED BOND"),
        pad, y, muted.r, muted.g, muted.b, muted.a or 1, font)
    y = y + lineHeight + 4
    local label = (badge and badge ~= "") and humanizeEnum(badge, badge)
        or humanizeEnum(established and established.kind or "bond", "Bond")
    local lr, lg, lb = color.r, color.g, color.b
    if desc then
        if desc.isEstranged or desc.bondClass == "enmity" then lr, lg, lb = 0.96, 0.38, 0.38
        elseif desc.bondClass == "lover" then lr, lg, lb = 0.98, 0.56, 0.78
        elseif desc.bondClass == "family" then lr, lg, lb = 0.42, 0.88, 0.96
        elseif desc.bondClass == "friend" then lr, lg, lb = 0.42, 0.92, 0.56 end
    end
    safeDrawText(view, label, pad, y, lr, lg, lb, 1, font)
    y = y + lineHeight
    if established then
        safeDrawText(view, tr(opts.outbreakKey or "UI_PC_KnownBeforeOutbreak",
            "Known since before the outbreak - Lifelong familiarity"),
            pad + indent, y, muted.r, muted.g, muted.b, muted.a or 1, font)
        y = y + lineHeight
    elseif bond and bond.source then
        safeDrawText(view, "Origin: " .. capitalize(string.gsub(tostring(bond.source), "_", " ")),
            pad + indent, y, muted.r, muted.g, muted.b, muted.a or 1, font)
        y = y + lineHeight
    end
    return y + gapAfter
end

function CW.RenderKeyMemories(view, y, pad, lineHeight, width, color, muted, current, opts)
    opts = type(opts) == "table" and opts or {}
    local memories = type(current) == "table" and type(current.memories) == "table" and current.memories or nil
    if not memories or #memories == 0 then return y end
    local indent, gapAfter = tonumber(opts.indent) or 10, tonumber(opts.gapAfter) or 10
    local maxRows = math.max(1, math.floor(tonumber(opts.limit) or 8))
    local font = UIFont and UIFont.Small
    safeDrawText(view, tr(opts.headerKey or "UI_PC_KeyMemories", "KEY MEMORIES"),
        pad, y, muted.r, muted.g, muted.b, muted.a or 1, font)
    y = y + lineHeight + 4
    for i = 1, math.min(maxRows, #memories) do
        local m = memories[i]
        local app, resp = tonumber(m.approvalEffect) or 0, tonumber(m.respectEffect) or 0
        local tag = m.permanent == true and "Anchor" or capitalize(tostring(m.sourceMode or "experienced"))
        local impact = (app ~= 0 or resp ~= 0) and (" (" .. signed(app) .. " App / " .. signed(resp) .. " Resp)") or ""
        local r, g, b = color.r, color.g, color.b
        if app > 0 or resp > 0 then r, g, b = 0.42, 0.90, 0.60
        elseif app < 0 or resp < 0 then r, g, b = 0.94, 0.44, 0.42 end
        safeDrawText(view, ellipsize(tostring(m.label or m.type or "Memory") .. " [" .. tag .. "]" .. impact, font, width),
            pad + indent, y, r, g, b, 1, font)
        y = y + lineHeight
    end
    return y + gapAfter
end

function CW.RenderSocialCircle(view, y, pad, lineHeight, width, color, muted, current, opts)
    opts = type(opts) == "table" and opts or {}
    local circle = type(current) == "table" and type(current.socialCircle) == "table" and current.socialCircle or nil
    if not circle or #circle == 0 then return y end
    local indent, gapAfter = tonumber(opts.indent) or 10, tonumber(opts.gapAfter) or 10
    local maxRows = math.max(1, math.floor(tonumber(opts.limit) or 8))
    local font = UIFont and UIFont.Small
    safeDrawText(view, tr(opts.headerKey or "UI_PC_SocialCircle", "SOCIAL CIRCLE"),
        pad, y, muted.r, muted.g, muted.b, muted.a or 1, font)
    y = y + lineHeight + 4
    for i = 1, math.min(maxRows, #circle) do
        local row = circle[i]
        local roleTag = (row.bondBadge and row.bondBadge ~= "") and humanizeEnum(row.bondBadge, row.bondBadge) or "Acquaintance"
        local status = row.deceased == true and " (Deceased)" or (" - " .. capitalize(tostring(row.attitude or "neutral")))
        local r, g, b = color.r, color.g, color.b
        local cls = type(row.bond) == "table" and tostring(row.bond.class or "") or ""
        if cls == "family" then r, g, b = 0.42, 0.88, 0.96
        elseif cls == "lover" then r, g, b = 0.98, 0.56, 0.78
        elseif cls == "enmity" then r, g, b = 0.96, 0.38, 0.38
        elseif cls == "friend" then r, g, b = 0.42, 0.92, 0.56 end
        safeDrawText(view, ellipsize(tostring(row.name or row.targetID) .. " : " .. roleTag .. status, font, width),
            pad + indent, y, r, g, b, 1, font)
        y = y + lineHeight
    end
    return y + gapAfter
end

local function buildDossierTab()
    return {
        id = "Dossier", labelKey = "UI_PC_Character_Tab_Profile", label = "Profile",
        order = 20, isCoreDefault = true,
        render = function(view, context, topY)
            local colors = resolveThemeColors()
            local pad, inset = 12, 10
            local scrollWidth = view.vscroll and view.vscroll.getWidth and view.vscroll:getWidth() or 0
            local contentWidth = math.max(120, (view.width or 480) - pad * 2 - scrollWidth)
            local y = topY + 8
            local smallH = fontHeight(UIFont and UIFont.Small)
            local rowHeight = smallH + 6
            local labelX = pad + inset
            local valueX = pad + math.min(210, math.floor(contentWidth * 0.43))
            local sections = {}
            if type(context and context.dossierSections) == "table" then
                sections = context.dossierSections
            elseif type(context and context.dossierRows) == "table" and #context.dossierRows > 0 then
                sections = { { title = tr("UI_PC_Character_Dossier_Profile", "PROFILE"), rows = context.dossierRows } }
            end
            if #sections == 0 then
                safeDrawText(view, tr("UI_PC_Character_NoObservations", "NO OBSERVATIONS YET"),
                    pad, y, colors.muted.r, colors.muted.g, colors.muted.b, 1, UIFont and UIFont.Small)
                y = y + rowHeight
                safeDrawText(view, ellipsize(tr("UI_PC_Character_DossierHint",
                    "Talk to, watch, or spend time with this character to build their dossier."),
                    UIFont and UIFont.Small, contentWidth), pad, y, colors.text.r, colors.text.g, colors.text.b, 1, UIFont and UIFont.Small)
                return y + rowHeight + pad
            end
            for s = 1, #sections do
                local section = sections[s]
                safeDrawText(view, tostring(section.title or ""), pad, y, colors.text.r, colors.text.g, colors.text.b, 1)
                y = y + rowHeight
                if view.drawRect then view:drawRect(pad, y - 3, contentWidth, 1, 0.35, colors.muted.r, colors.muted.g, colors.muted.b) end
                local rows = section.rows or {}
                for i = 1, #rows do
                    local row = rows[i]
                    safeDrawText(view, ellipsize(tostring(row.label or ""), UIFont and UIFont.Small, valueX - labelX - inset),
                        labelX, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
                    local availW = pad + contentWidth - valueX
                    if row.bar and view.drawRect then
                        local barW, barH = math.min(170, math.floor(availW * 0.65)), 10
                        local barY = y + math.floor((smallH - barH) / 2)
                        view:drawRect(valueX, barY, barW, barH, 0.65, 0.12, 0.15, 0.17)
                        view:drawRect(valueX + 1, barY + 1, math.floor((barW - 2) * math.max(0, math.min(1, row.bar))),
                            barH - 2, row.qualifier and 0.55 or 0.95, 0.38, 0.66, 0.69)
                        if view.drawRectBorder then view:drawRectBorder(valueX, barY, barW, barH, 0.7, 0.39, 0.47, 0.51) end
                        if row.qualifier then
                            safeDrawText(view, ellipsize(tostring(row.qualifier), UIFont and UIFont.Small, availW - barW - 8),
                                valueX + barW + 8, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
                        end
                    else
                        safeDrawText(view, ellipsize(tostring(row.value or ""), UIFont and UIFont.Small, availW),
                            valueX, y, colors.text.r, colors.text.g, colors.text.b, 1)
                    end
                    y = y + rowHeight
                end
                y = y + pad
            end
            return y
        end,
    }
end

local function buildInteractionsTab()
    return {
        id = "Interactions", labelKey = "UI_PC_Character_Tab_Interactions", label = "Interactions",
        order = 30, isCoreDefault = true,
        render = function(view, context, topY)
            local colors = resolveThemeColors()
            local pad, lineHeight = 12, 18
            local width = math.max(100, (view.width or 480) - pad * 2)
            local y = topY + 6
            local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
            local st = (context and context.socialState)
                or ((socialClient and type(socialClient.GetState) == "function") and socialClient.GetState(view.actorID) or nil)
            local diary = (context and context.diary)
                or ((socialClient and type(socialClient.GetDiary) == "function") and socialClient.GetDiary(view.actorID) or {})

            y = CW.RenderEstablishedBond(view, y, pad, lineHeight, colors.text, colors.muted, context and context.establishedRelationship or nil, st)
            safeDrawText(view, tr("UI_PC_CurrentRelationship", "CURRENT RELATION"), pad, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
            y = y + lineHeight + 4
            local approval = st and (tonumber(st.approval) or 0) or 0
            local respect = st and (tonumber(st.respect) or 0) or 0
            local familiarity = st and (tonumber(st.familiarity) or 0) or 0
            safeDrawText(view, attitudeLabel(approval, respect), pad, y, colors.text.r, colors.text.g, colors.text.b, 1)
            y = y + lineHeight
            safeDrawText(view, tr("UI_PC_RelationshipApproval", "Approval") .. " " .. signed(approval)
                .. "   " .. tr("UI_PC_RelationshipRespect", "Respect") .. " " .. signed(respect),
                pad + 10, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
            y = y + lineHeight
            safeDrawText(view, tr("UI_PC_RelationshipFamiliarity", "Familiarity") .. " " .. signed(familiarity),
                pad + 10, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
            y = y + lineHeight + 12

            y = CW.RenderKeyMemories(view, y, pad, lineHeight, width, colors.text, colors.muted, st)
            y = CW.RenderSocialCircle(view, y, pad, lineHeight, width, colors.text, colors.muted, st)
            if #diary == 0 then
                safeDrawText(view, tr("UI_PC_NoPlayerInteractions", "NO PLAYER INTERACTIONS RECORDED"),
                    pad, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
                y = y + lineHeight * 2
                safeDrawText(view, tr("UI_PC_InteractionHistoryHint", "Conversation choices, gifts, and recruitment attempts"),
                    pad, y, colors.text.r, colors.text.g, colors.text.b, 1)
                return y + lineHeight + pad
            end
            safeDrawText(view, tr("UI_PC_PlayerNPCInteractions", "PLAYER / NPC INTERACTIONS"),
                pad, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
            y = y + lineHeight + 4
            for i = #diary, 1, -1 do
                local ev = diary[i] or {}
                local delta = ev.appliedDelta or ev.delta or {}
                local dApp, dRes, dFam = tonumber(delta.approval) or 0, tonumber(delta.respect) or 0, tonumber(delta.familiarity) or 0
                local positive = (dApp + dRes + dFam) >= 0
                if view.drawRect then view:drawRect(pad, y - 3, width, 1, 0.55, 0.45, 0.45, 0.45) end
                safeDrawText(view, formatInteractionTitle(ev), pad, y, colors.text.r, colors.text.g, colors.text.b, 1)
                y = y + lineHeight
                if ev.playerText then
                    safeDrawText(view, ellipsize("YOU: " .. tostring(ev.playerText), UIFont and UIFont.Small, width),
                        pad + 10, y, 0.35, 0.92, 0.72, 1)
                    y = y + lineHeight
                end
                if ev.npcText then
                    safeDrawText(view, ellipsize("NPC: " .. tostring(ev.npcText), UIFont and UIFont.Small, width),
                        pad + 10, y, colors.text.r, colors.text.g, colors.text.b, 1)
                    y = y + lineHeight
                end
                if ev.itemSummary then
                    safeDrawText(view, ellipsize("Items: " .. tostring(ev.itemSummary), UIFont and UIFont.Small, width),
                        pad + 10, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
                    y = y + lineHeight
                end
                safeDrawText(view, ellipsize(
                    "Reputation: Approval " .. signed(dApp) .. "   Respect " .. signed(dRes) .. "   Familiarity " .. signed(dFam),
                    UIFont and UIFont.Small, width), pad + 10, y,
                    positive and 0.42 or 0.92, positive and 0.88 or 0.42, positive and 0.58 or 0.42, 1)
                y = y + lineHeight + 8
            end
            return y + pad
        end,
    }
end

function CW.RegisterCoreTabs()
    CW.RegisterTab(CW.CoreTabsInternal.buildInfoTab())
    CW.RegisterTab(buildDossierTab())
    CW.RegisterTab(buildInteractionsTab())
    local phTabs = {
        { id = "Skills", labelKey = "UI_PC_Character_Tab_Skills", label = "Skills", order = 40,
            disclaimerKey = "UI_PC_Character_RequiresPH_Skills",
            disclaimer = "Detailed skill progression and XP require Project Hoomans for a more immersive experience." },
        { id = "Health", labelKey = "UI_PC_Character_Tab_Health", label = "Health", order = 50,
            disclaimerKey = "UI_PC_Character_RequiresPH_Health",
            disclaimer = "Body-part wounds, bandages, and infection tracking require Project Hoomans for a more immersive experience." },
        { id = "Protection", labelKey = "UI_PC_Character_Tab_Protection", label = "Protection", order = 60,
            disclaimerKey = "UI_PC_Character_RequiresPH_Protection",
            disclaimer = "Armor and bite/scratch defense stats require Project Hoomans for a more immersive experience." },
        { id = "Temperature", labelKey = "UI_PC_Character_Tab_Temperature", label = "Temperature", order = 70,
            disclaimerKey = "UI_PC_Character_RequiresPH_Temperature",
            disclaimer = "Warmth, wetness, and insulation simulation require Project Hoomans for a more immersive experience." },
    }
    for i = 1, #phTabs do
        local def = phTabs[i]
        def.requiresMod, def.isPlaceholder, def.isCoreDefault = "Project Hoomans", true, true
        if not CW._tabs or not CW._tabs[def.id] then CW.RegisterTab(def) end
    end
end

return CW
