-- Core Character Window tabs with 1:1 Project Hoomans visual & formatting parity:
--  1. Info     — portrait, Name + right-aligned Role/Archetype, divider,
--                right-aligned labels (Faction, Traits icons, Status, Health,
--                Stamina, Carry Weight, Weapon, Combat, Recruited, Owner,
--                Inventory items) — ZERO raw developer IDs.
--  2. Profile  — section headers with dividers, indented rows, bar support.
--  3. Interactions — CURRENT RELATION (via Core RelationshipGraph attitude),
--                PLAYER / NPC INTERACTIONS formatted identically to PH.
--  4–7. Disclaimer stubs for Skills/Health/Protection/Temperature (replaced
--       automatically when Project Hoomans is loaded).
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

local Graph = require "PsychopatzCore/Actors/PsychopatzRelationshipGraph"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.CharacterWindow = PsychopatzCore.CharacterWindow or {}

local CW = PsychopatzCore.CharacterWindow

local DEFAULT_TRAIT_ICON = "media/ui/Traits/trait_generic.png"
local TRAIT_ICON_SIZE = 18

local function tr(key, fallback)
    if type(getText) == "function" and type(key) == "string" and key ~= "" then
        local ok, value = pcall(getText, key)
        if ok and value and value ~= "" and value ~= key then
            return tostring(value)
        end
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
    for w in string.gmatch(text, "%S+") do
        words[#words + 1] = capitalize(string.lower(w))
    end
    return #words > 0 and table.concat(words, " ") or tostring(fallback or "Unknown")
end

local function attitudeLabel(approval, respect)
    if Graph and type(Graph.ResolveAttitude) == "function" then
        return capitalize(Graph.ResolveAttitude(approval, respect))
    end
    return "Indifferent"
end

local function signed(v)
    return string.format("%+.1f", tonumber(v) or 0)
end

local function fontHeight(font)
    font = font or (UIFont and UIFont.Small)
    if getTextManager then
        local tm = getTextManager()
        if tm and tm.getFontHeight and font then
            return tm:getFontHeight(font)
        end
    end
    return (UIFont and font == UIFont.Medium) and 18 or 14
end

local function ellipsize(text, font, maxWidth)
    text = tostring(text or "")
    local layout = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.Layout or nil
    if layout and type(layout.Ellipsize) == "function" then
        return layout.Ellipsize(text, font, maxWidth)
    end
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

local function drawTraitIcons(view, entries, x, y, availableWidth)
    if type(entries) ~= "table" or #entries == 0 or availableWidth <= 0 then
        return 0
    end
    local gap = 3
    local columns = math.max(1, math.floor((availableWidth + gap) / (TRAIT_ICON_SIZE + gap)))
    local drawn = 0
    view.traitIconHitboxes = {}
    for i = 1, #entries do
        local entry = entries[i]
        local texture = nil
        if type(getTexture) == "function" then
            if type(entry.iconPath) == "string" and entry.iconPath ~= "" then
                texture = getTexture(entry.iconPath)
            end
            if not texture then
                texture = getTexture(DEFAULT_TRAIT_ICON)
            end
        end
        if texture then
            local col = drawn % columns
            local row = math.floor(drawn / columns)
            local iconX = x + col * (TRAIT_ICON_SIZE + gap)
            local iconY = y + row * (TRAIT_ICON_SIZE + gap)
            if view.drawTextureScaledAspect then
                view:drawTextureScaledAspect(texture, iconX, iconY, TRAIT_ICON_SIZE, TRAIT_ICON_SIZE, 1, 1, 1, 1)
            elseif view.drawTextureScaled then
                view:drawTextureScaled(texture, iconX, iconY, TRAIT_ICON_SIZE, TRAIT_ICON_SIZE, 1, 1, 1, 1)
            end
            view.traitIconHitboxes[#view.traitIconHitboxes + 1] = {
                x = iconX, y = iconY, width = TRAIT_ICON_SIZE, height = TRAIT_ICON_SIZE, entry = entry,
            }
            drawn = drawn + 1
        end
    end
    if drawn == 0 then return 0 end
    return math.ceil(drawn / columns) * (TRAIT_ICON_SIZE + gap) - gap
end

local function hideTraitTooltip(view)
    local tooltip = view and view.traitTooltip or nil
    if tooltip and tooltip.getIsVisible and tooltip:getIsVisible() then
        tooltip:setVisible(false)
        tooltip:removeFromUIManager()
    end
end

local function updateTraitTooltip(view)
    local hitboxes = view and view.traitIconHitboxes or {}
    if #hitboxes == 0 or not ISToolTip then
        hideTraitTooltip(view)
        return
    end
    local x = view and view.getMouseX and tonumber(view:getMouseX()) or -1
    local y = view and view.getMouseY and tonumber(view:getMouseY()) or -1
    local entry
    for i = #hitboxes, 1, -1 do
        local hb = hitboxes[i]
        if x >= hb.x and x <= hb.x + hb.width and y >= hb.y and y <= hb.y + hb.height then
            entry = hb.entry
            break
        end
    end
    if not entry then
        hideTraitTooltip(view)
        return
    end
    if not view.traitTooltip then
        view.traitTooltip = ISToolTip:new()
        view.traitTooltip:setOwner(view)
        view.traitTooltip:setVisible(false)
        view.traitTooltip:setAlwaysOnTop(true)
        view.traitTooltip.maxLineWidth = 1000
    end
    if not view.traitTooltip:getIsVisible() then
        view.traitTooltip:addToUIManager()
        view.traitTooltip:setVisible(true)
    end
    if view.traitTooltip.setName then
        view.traitTooltip:setName(tostring(entry.label or entry.id or "Trait"))
    end
    view.traitTooltip.description = tostring(entry.description or entry.label or "")
    view.traitTooltip:setX(x + 23)
    view.traitTooltip:setY(y + 23)
end

local function renderDisclaimer(def, view, _, _, topY)
    local colors = resolveThemeColors()
    local lh = fontHeight(UIFont and UIFont.Small) + 6
    local w = math.max(180, (view.width or 480) - 48)
    local boxX = 24
    local boxY = math.max(topY + 28, math.floor((view.height or 320) * 0.22))
    local boxH = lh * 5 + 36
    if view.drawRect then
        view:drawRect(boxX, boxY, w, boxH, 0.72, 0.08, 0.11, 0.14)
    end
    if view.drawRectBorder then
        view:drawRectBorder(boxX, boxY, w, boxH, 0.75, colors.warn.r, colors.warn.g, colors.warn.b)
    end
    local req = tostring(def.requiresMod or "Project Hoomans")
    safeDrawText(view, "REQUIRES " .. string.upper(req),
        boxX + 16, boxY + 14, colors.warn.r, colors.warn.g, colors.warn.b, 1, UIFont and UIFont.Medium)
    safeDrawText(view, tr(def.disclaimerKey, def.disclaimer or ("This tab requires " .. req .. " for a more immersive experience.")),
        boxX + 16, boxY + 18 + lh, colors.text.r, colors.text.g, colors.text.b, 1, UIFont and UIFont.Small)
    safeDrawText(view, tr("UI_PC_Character_CoreTabsActiveHint",
        "Info, Profile, and Interactions remain fully active."),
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

-- Shared social presentation section renderers used by both PsychopatzCore's
-- Core Interactions tab (standalone DynamicTrading traders) and ProjectHoomans'
-- Interactions tab so there is zero split rendering logic.
function CW.RenderEstablishedBond(view, y, pad, lineHeight, color, muted, established, current, opts)
    opts = type(opts) == "table" and opts or {}
    local SocialBonds = PsychopatzCore
        and (PsychopatzCore.SocialBonds or (PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds))
        or nil
    local bond = type(current) == "table" and type(current.bond) == "table" and current.bond or nil
    local badge, desc = nil, nil
    if bond and SocialBonds and type(SocialBonds.FormatBadge) == "function" then
        badge, desc = SocialBonds.FormatBadge(bond, current)
    end
    if not established and (not badge or badge == "") then return y end

    local indent = tonumber(opts.indent) or 10
    local gapAfter = tonumber(opts.gapAfter) or 10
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
        local src = string.gsub(tostring(bond.source), "_", " ")
        safeDrawText(view, "Origin: " .. capitalize(src),
            pad + indent, y, muted.r, muted.g, muted.b, muted.a or 1, font)
        y = y + lineHeight
    end
    return y + gapAfter
end

function CW.RenderKeyMemories(view, y, pad, lineHeight, width, color, muted, current, opts)
    opts = type(opts) == "table" and opts or {}
    local memories = type(current) == "table" and type(current.memories) == "table" and current.memories or nil
    if not memories or #memories == 0 then return y end
    local indent = tonumber(opts.indent) or 10
    local gapAfter = tonumber(opts.gapAfter) or 10
    local maxRows = math.max(1, math.floor(tonumber(opts.limit) or 8))
    local font = UIFont and UIFont.Small
    safeDrawText(view, tr(opts.headerKey or "UI_PC_KeyMemories", "KEY MEMORIES"),
        pad, y, muted.r, muted.g, muted.b, muted.a or 1, font)
    y = y + lineHeight + 4
    local limit = math.min(maxRows, #memories)
    for i = 1, limit do
        local m = memories[i]
        local app = tonumber(m.approvalEffect) or 0
        local resp = tonumber(m.respectEffect) or 0
        local tag = m.permanent == true and "Anchor"
            or capitalize(tostring(m.sourceMode or "experienced"))
        local impact = ""
        if app ~= 0 or resp ~= 0 then
            impact = " (" .. signed(app) .. " App / " .. signed(resp) .. " Resp)"
        end
        local line = tostring(m.label or m.type or "Memory") .. " [" .. tag .. "]" .. impact
        local r, g, b = color.r, color.g, color.b
        if app > 0 or resp > 0 then r, g, b = 0.42, 0.90, 0.60
        elseif app < 0 or resp < 0 then r, g, b = 0.94, 0.44, 0.42 end
        safeDrawText(view, ellipsize(line, font, width),
            pad + indent, y, r, g, b, 1, font)
        y = y + lineHeight
    end
    return y + gapAfter
end

function CW.RenderSocialCircle(view, y, pad, lineHeight, width, color, muted, current, opts)
    opts = type(opts) == "table" and opts or {}
    local circle = type(current) == "table" and type(current.socialCircle) == "table" and current.socialCircle or nil
    if not circle or #circle == 0 then return y end
    local indent = tonumber(opts.indent) or 10
    local gapAfter = tonumber(opts.gapAfter) or 10
    local maxRows = math.max(1, math.floor(tonumber(opts.limit) or 8))
    local font = UIFont and UIFont.Small
    safeDrawText(view, tr(opts.headerKey or "UI_PC_SocialCircle", "SOCIAL CIRCLE"),
        pad, y, muted.r, muted.g, muted.b, muted.a or 1, font)
    y = y + lineHeight + 4
    local limit = math.min(maxRows, #circle)
    for i = 1, limit do
        local row = circle[i]
        local roleTag = (row.bondBadge and row.bondBadge ~= "") and humanizeEnum(row.bondBadge, row.bondBadge)
            or "Acquaintance"
        local status = row.deceased == true and " (Deceased)"
            or (" - " .. capitalize(tostring(row.attitude or "neutral")))
        local line = tostring(row.name or row.targetID) .. " : " .. roleTag .. status
        local r, g, b = color.r, color.g, color.b
        local cls = type(row.bond) == "table" and tostring(row.bond.class or "") or ""
        if cls == "family" then r, g, b = 0.42, 0.88, 0.96
        elseif cls == "lover" then r, g, b = 0.98, 0.56, 0.78
        elseif cls == "enmity" then r, g, b = 0.96, 0.38, 0.38
        elseif cls == "friend" then r, g, b = 0.42, 0.92, 0.56 end
        safeDrawText(view, ellipsize(line, font, width),
            pad + indent, y, r, g, b, 1, font)
        y = y + lineHeight
    end
    return y + gapAfter
end

function CW.RegisterCoreTabs()
    -- 1. Info Tab (exact Project Hoomans layout; zero raw dev IDs)
    CW.RegisterTab({
        id = "Info",
        labelKey = "UI_PC_Character_Tab_Info",
        label = "Info",
        order = 10,
        isCoreDefault = true,
        create = function(view)
            -- Only mount 3D portrait panel once context.portraitSpec exists
            -- so unbound UI3DModel never throws SetForceDir NPEs.
            view.portraitPanel = nil
            view.traitIconHitboxes = {}
        end,
        setContext = function(view, context)
            view.traitIconHitboxes = {}
            local spec = context and context.portraitSpec or nil
            if not spec then
                if view.portraitPanel and view.portraitPanel.setVisible then
                    view.portraitPanel:setVisible(false)
                end
                return
            end
            if not view.portraitPanel then
                local ok, panelMod = pcall(require, "PsychopatzCore/UI/Components/PsychopatzPortraitPanel")
                local cls = (ok and type(panelMod) == "table" and panelMod.new and panelMod)
                    or (PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.PortraitPanel)
                if cls and type(cls.new) == "function" then
                    local panel = cls:new(12, 12, 132, 264, {
                        zoom = -3, yOffset = 0, stateName = "idle", animate = true,
                        animSetName = false,
                        direction = IsoDirections and IsoDirections.S,
                    })
                    if panel.initialise then panel:initialise() end
                    if panel.instantiate then panel:instantiate() end
                    if view.addChild then view:addChild(panel) end
                    view.portraitPanel = panel
                end
            end
            if view.portraitPanel then
                local ok = view.portraitPanel:setTarget(context.character, spec, true)
                if view.portraitPanel.setVisible then
                    view.portraitPanel:setVisible(ok ~= false)
                end
            end
        end,
        layout = function(view)
            if not view.portraitPanel then return end
            local layout = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.Layout or nil
            local scale = (layout and layout.Scale and layout.Scale()) or 1
            local pad = 12 * scale
            local pw = math.max(118, math.min(170, math.floor((view.width or 480) * 0.31)))
            local ph = math.min(math.max(230, (view.height or 360) - pad * 2), 310)
            if view.portraitPanel.setPortraitBounds then
                view.portraitPanel:setPortraitBounds(math.floor(pad), math.floor(pad), pw, math.floor(ph))
            end
        end,
        onMouseMove = function(view) updateTraitTooltip(view) end,
        onMouseMoveOutside = function(view) hideTraitTooltip(view) end,
        render = function(view, context, topY)
            local padding = 12
            local hasPortrait = view.portraitPanel and view.portraitPanel.isVisible and view.portraitPanel:isVisible()
            local portraitRight = hasPortrait
                and ((view.portraitPanel.getRight and view.portraitPanel:getRight())
                    or ((view.portraitPanel.x or 12) + (view.portraitPanel.width or 132)))
                or 0
            local x = hasPortrait and (portraitRight + padding) or padding
            local width = math.max(100, (view.width or 480) - x - padding)
            local labelWidth = math.min(112, math.floor(width * 0.42))
            local y = topY

            local name = tostring((context and (context.displayName or context.name)) or tr("UI_PC_Character_Info_Unknown", "Unknown"))
            local archetype = tostring((context and (context.archetype or context.roleLabel or context.role)) or "")
            if archetype ~= "" then archetype = humanizeEnum(archetype, archetype) end
            local archetypeWidth = math.floor(width * 0.42)
            local medH = fontHeight(UIFont and UIFont.Medium)
            local smallH = fontHeight(UIFont and UIFont.Small)

            safeDrawText(view, ellipsize(name, UIFont and UIFont.Medium, width - archetypeWidth - 10),
                x, y, 1, 1, 1, 1, UIFont and UIFont.Medium)
            if archetype ~= "" then
                safeDrawTextRight(view, ellipsize(archetype, UIFont and UIFont.Small, archetypeWidth),
                    x + width, y + 2, 1, 1, 1, 1, UIFont and UIFont.Small)
            end
            y = y + medH + 3
            if view.drawRect then
                view:drawRect(x, y, width, 1, 0.8, 0.5, 0.5, 0.5)
            end
            y = y + 14

            local unknown = tr("UI_PC_Character_Info_Unknown", "Unknown")
            local faction = (context and context.factionName and context.factionName ~= "")
                and tostring(context.factionName) or unknown
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Faction", "Faction"), faction, x, y, labelWidth)

            -- Traits row (matches PH icon grid + tooltip, Unknown / None fallback)
            local traits = context and type(context.traits) == "table" and context.traits or nil
            local traitLabel = tr("UI_PC_Character_Traits", "Traits")
            local traitY = y
            safeDrawTextRight(view, traitLabel, x + labelWidth, traitY, 1, 1, 1, 1, UIFont and UIFont.Small)
            local iconHeight = 0
            if traits == nil then
                safeDrawText(view, unknown, x + labelWidth + 10, traitY, 1, 1, 1, 0.62, UIFont and UIFont.Small)
            elseif #traits == 0 then
                safeDrawText(view, tr("UI_PC_Character_Traits_None", "None"),
                    x + labelWidth + 10, traitY, 1, 1, 1, 0.62, UIFont and UIFont.Small)
            else
                iconHeight = drawTraitIcons(view, traits, x + labelWidth + 10, traitY, width - labelWidth - 10)
                if iconHeight == 0 then
                    local names = {}
                    for i = 1, #traits do
                        names[#names + 1] = tostring(traits[i].label or traits[i].id or traits[i])
                    end
                    safeDrawText(view, ellipsize(table.concat(names, ", "), UIFont and UIFont.Small, width - labelWidth - 10),
                        x + labelWidth + 10, traitY, 1, 1, 1, 0.62, UIFont and UIFont.Small)
                end
            end
            updateTraitTooltip(view)
            y = traitY + math.max(smallH + 6, iconHeight > 0 and (iconHeight + 4) or 0)

            local statusText = (context and context.statusLabel and context.statusLabel ~= "")
                and tostring(context.statusLabel) or "Idle"
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Status", "Status"), statusText, x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Health", "Health"),
                (context and context.healthText) or unknown, x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Stamina", "Stamina"),
                (context and context.staminaText) or unknown, x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_CarryWeight", "Carry Weight"),
                (context and context.carryWeightText) or unknown, x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Weapon", "Weapon"),
                (context and context.weaponText) or tr("UI_PC_Character_Info_BareHands", "Bare hands"), x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Combat", "Combat"),
                (context and context.combatText) or "Melee", x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Recruited", "Recruited"),
                (context and context.recruited == true) and "Yes" or "No", x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Owner", "Owner"),
                (context and context.ownerName and context.ownerName ~= "") and tostring(context.ownerName) or "-", x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_ItemCount", "Inventory items"),
                tostring((context and context.itemCount) or 0), x, y, labelWidth)

            if context and type(context.extraInfoRows) == "table" then
                for i = 1, #context.extraInfoRows do
                    local r = context.extraInfoRows[i]
                    if r and r.label and r.value ~= nil and tostring(r.value) ~= "" then
                        y = drawLabelValue(view, tostring(r.label), tostring(r.value), x, y, labelWidth)
                    end
                end
            end
            local portraitBottom = (hasPortrait and view.portraitPanel.getBottom and view.portraitPanel:getBottom())
                or (hasPortrait and 280) or y
            return math.max(y, portraitBottom) + padding
        end,
    })

    -- 2. Profile / Dossier Tab (matches PH section/divider/bar layout)
    CW.RegisterTab({
        id = "Dossier",
        labelKey = "UI_PC_Character_Tab_Profile",
        label = "Profile",
        order = 20,
        isCoreDefault = true,
        render = function(view, context, topY)
            local colors = resolveThemeColors()
            local pad = 12
            local inset = 10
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
                    UIFont and UIFont.Small, contentWidth),
                    pad, y, colors.text.r, colors.text.g, colors.text.b, 1, UIFont and UIFont.Small)
                return y + rowHeight + pad
            end
            for s = 1, #sections do
                local section = sections[s]
                safeDrawText(view, tostring(section.title or ""), pad, y, colors.text.r, colors.text.g, colors.text.b, 1)
                y = y + rowHeight
                if view.drawRect then
                    view:drawRect(pad, y - 3, contentWidth, 1, 0.35, colors.muted.r, colors.muted.g, colors.muted.b)
                end
                local rows = section.rows or {}
                for i = 1, #rows do
                    local row = rows[i]
                    safeDrawText(view, ellipsize(tostring(row.label or ""), UIFont and UIFont.Small, valueX - labelX - inset),
                        labelX, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
                    local availW = pad + contentWidth - valueX
                    if row.bar and view.drawRect then
                        local barW = math.min(170, math.floor(availW * 0.65))
                        local barH = 10
                        local barY = y + math.floor((smallH - barH) / 2)
                        view:drawRect(valueX, barY, barW, barH, 0.65, 0.12, 0.15, 0.17)
                        view:drawRect(valueX + 1, barY + 1, math.floor((barW - 2) * math.max(0, math.min(1, row.bar))),
                            barH - 2, row.qualifier and 0.55 or 0.95, 0.38, 0.66, 0.69)
                        if view.drawRectBorder then
                            view:drawRectBorder(valueX, barY, barW, barH, 0.7, 0.39, 0.47, 0.51)
                        end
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
    })

    -- 3. Interactions Tab (matches PH CURRENT RELATION + PLAYER / NPC INTERACTIONS)
    CW.RegisterTab({
        id = "Interactions",
        labelKey = "UI_PC_Character_Tab_Interactions",
        label = "Interactions",
        order = 30,
        isCoreDefault = true,
        render = function(view, context, topY)
            local colors = resolveThemeColors()
            local pad = 12
            local lineHeight = 18
            local width = math.max(100, (view.width or 480) - pad * 2)
            local y = topY + 6
            local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
            local st = (context and context.socialState)
                or ((socialClient and type(socialClient.GetState) == "function") and socialClient.GetState(view.actorID) or nil)
            local diary = (context and context.diary)
                or ((socialClient and type(socialClient.GetDiary) == "function") and socialClient.GetDiary(view.actorID) or {})

            local established = context and context.establishedRelationship or nil
            y = CW.RenderEstablishedBond(view, y, pad, lineHeight, colors.text, colors.muted, established, st)

            safeDrawText(view, tr("UI_PC_CurrentRelationship", "CURRENT RELATION"),
                pad, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
            y = y + lineHeight + 4
            local approval = st and (tonumber(st.approval) or 0) or 0
            local respect = st and (tonumber(st.respect) or 0) or 0
            local familiarity = st and (tonumber(st.familiarity) or 0) or 0
            safeDrawText(view, attitudeLabel(approval, respect),
                pad, y, colors.text.r, colors.text.g, colors.text.b, 1)
            y = y + lineHeight
            safeDrawText(view,
                tr("UI_PC_RelationshipApproval", "Approval") .. " " .. signed(approval)
                    .. "   " .. tr("UI_PC_RelationshipRespect", "Respect") .. " " .. signed(respect),
                pad + 10, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
            y = y + lineHeight
            safeDrawText(view,
                tr("UI_PC_RelationshipFamiliarity", "Familiarity") .. " " .. signed(familiarity),
                pad + 10, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
            y = y + lineHeight + 12

            y = CW.RenderKeyMemories(view, y, pad, lineHeight, width, colors.text, colors.muted, st)
            y = CW.RenderSocialCircle(view, y, pad, lineHeight, width, colors.text, colors.muted, st)

            if #diary == 0 then
                safeDrawText(view, tr("UI_PC_NoPlayerInteractions", "NO PLAYER INTERACTIONS RECORDED"),
                    pad, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
                y = y + lineHeight * 2
                safeDrawText(view, tr("UI_PC_InteractionHistoryHint",
                    "Conversation choices, gifts, and recruitment attempts"),
                    pad, y, colors.text.r, colors.text.g, colors.text.b, 1)
                return y + lineHeight + pad
            end

            safeDrawText(view, tr("UI_PC_PlayerNPCInteractions", "PLAYER / NPC INTERACTIONS"),
                pad, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
            y = y + lineHeight + 4
            for i = #diary, 1, -1 do
                local ev = diary[i] or {}
                local delta = ev.appliedDelta or ev.delta or {}
                local dApp = tonumber(delta.approval) or 0
                local dRes = tonumber(delta.respect) or 0
                local dFam = tonumber(delta.familiarity) or 0
                local positive = (dApp + dRes + dFam) >= 0
                if view.drawRect then
                    view:drawRect(pad, y - 3, width, 1, 0.55, 0.45, 0.45, 0.45)
                end
                safeDrawText(view, formatInteractionTitle(ev),
                    pad, y, colors.text.r, colors.text.g, colors.text.b, 1)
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
                    UIFont and UIFont.Small, width),
                    pad + 10, y,
                    positive and 0.42 or 0.92,
                    positive and 0.88 or 0.42,
                    positive and 0.58 or 0.42,
                    1)
                y = y + lineHeight + 8
            end
            return y + pad
        end,
    })

    -- 4–7. Disclaimer placeholder tabs (seamlessly replaced by Project Hoomans when loaded)
    local phTabs = {
        {
            id = "Skills",
            labelKey = "UI_PC_Character_Tab_Skills",
            label = "Skills",
            order = 40,
            disclaimerKey = "UI_PC_Character_RequiresPH_Skills",
            disclaimer = "Detailed skill progression and XP require Project Hoomans for a more immersive experience.",
        },
        {
            id = "Health",
            labelKey = "UI_PC_Character_Tab_Health",
            label = "Health",
            order = 50,
            disclaimerKey = "UI_PC_Character_RequiresPH_Health",
            disclaimer = "Body-part wounds, bandages, and infection tracking require Project Hoomans for a more immersive experience.",
        },
        {
            id = "Protection",
            labelKey = "UI_PC_Character_Tab_Protection",
            label = "Protection",
            order = 60,
            disclaimerKey = "UI_PC_Character_RequiresPH_Protection",
            disclaimer = "Armor and bite/scratch defense stats require Project Hoomans for a more immersive experience.",
        },
        {
            id = "Temperature",
            labelKey = "UI_PC_Character_Tab_Temperature",
            label = "Temperature",
            order = 70,
            disclaimerKey = "UI_PC_Character_RequiresPH_Temperature",
            disclaimer = "Warmth, wetness, and insulation simulation require Project Hoomans for a more immersive experience.",
        },
    }
    for i = 1, #phTabs do
        local def = phTabs[i]
        def.requiresMod = "Project Hoomans"
        def.isPlaceholder = true
        def.isCoreDefault = true
        if not CW._tabs or not CW._tabs[def.id] then
            CW.RegisterTab(def)
        end
    end
end

return CW
