-- Info tab registration and trait-icon rendering for PsychopatzCharacterWindow_CoreTabs.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.CharacterWindow = PsychopatzCore.CharacterWindow or {}

local CW = PsychopatzCore.CharacterWindow
local I = CW.CoreTabsInternal
local tr, humanizeEnum, fontHeight, ellipsize = I.tr, I.humanizeEnum, I.fontHeight, I.ellipsize
local safeDrawText, safeDrawTextRight, drawLabelValue = I.safeDrawText, I.safeDrawTextRight, I.drawLabelValue

local DEFAULT_TRAIT_ICON = "media/ui/Traits/trait_generic.png"
local TRAIT_ICON_SIZE = 18

local function drawTraitIcons(view, entries, x, y, availableWidth)
    if type(entries) ~= "table" or #entries == 0 or availableWidth <= 0 then return 0 end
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
            if not texture then texture = getTexture(DEFAULT_TRAIT_ICON) end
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
    if #hitboxes == 0 or not ISToolTip then hideTraitTooltip(view); return end
    local x = view and view.getMouseX and tonumber(view:getMouseX()) or -1
    local y = view and view.getMouseY and tonumber(view:getMouseY()) or -1
    local entry
    for i = #hitboxes, 1, -1 do
        local hb = hitboxes[i]
        if x >= hb.x and x <= hb.x + hb.width and y >= hb.y and y <= hb.y + hb.height then
            entry = hb.entry; break
        end
    end
    if not entry then hideTraitTooltip(view); return end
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
    if view.traitTooltip.setName then view.traitTooltip:setName(tostring(entry.label or entry.id or "Trait")) end
    view.traitTooltip.description = tostring(entry.description or entry.label or "")
    view.traitTooltip:setX(x + 23)
    view.traitTooltip:setY(y + 23)
end

function I.buildInfoTab()
    return {
        id = "Info",
        labelKey = "UI_PC_Character_Tab_Info",
        label = "Info",
        order = 10,
        isCoreDefault = true,
        create = function(view)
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
                        animSetName = false, direction = IsoDirections and IsoDirections.S,
                    })
                    if panel.initialise then panel:initialise() end
                    if panel.instantiate then panel:instantiate() end
                    if view.addChild then view:addChild(panel) end
                    view.portraitPanel = panel
                end
            end
            if view.portraitPanel then
                local ok = view.portraitPanel:setTarget(context.character, spec, true)
                if view.portraitPanel.setVisible then view.portraitPanel:setVisible(ok ~= false) end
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
            if view.drawRect then view:drawRect(x, y, width, 1, 0.8, 0.5, 0.5, 0.5) end
            y = y + 14

            local unknown = tr("UI_PC_Character_Info_Unknown", "Unknown")
            local faction = (context and context.factionName and context.factionName ~= "")
                and tostring(context.factionName) or unknown
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Faction", "Faction"), faction, x, y, labelWidth)

            local traits = context and type(context.traits) == "table" and context.traits or nil
            local traitY = y
            safeDrawTextRight(view, tr("UI_PC_Character_Traits", "Traits"), x + labelWidth, traitY, 1, 1, 1, 1, UIFont and UIFont.Small)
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
                    for i = 1, #traits do names[#names + 1] = tostring(traits[i].label or traits[i].id or traits[i]) end
                    safeDrawText(view, ellipsize(table.concat(names, ", "), UIFont and UIFont.Small, width - labelWidth - 10),
                        x + labelWidth + 10, traitY, 1, 1, 1, 0.62, UIFont and UIFont.Small)
                end
            end
            updateTraitTooltip(view)
            y = traitY + math.max(smallH + 6, iconHeight > 0 and (iconHeight + 4) or 0)

            local statusText = (context and context.statusLabel and context.statusLabel ~= "")
                and tostring(context.statusLabel) or "Idle"
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Status", "Status"), statusText, x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Health", "Health"), (context and context.healthText) or unknown, x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Stamina", "Stamina"), (context and context.staminaText) or unknown, x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_CarryWeight", "Carry Weight"), (context and context.carryWeightText) or unknown, x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Weapon", "Weapon"),
                (context and context.weaponText) or tr("UI_PC_Character_Info_BareHands", "Bare hands"), x, y, labelWidth)
            y = drawLabelValue(view, tr("UI_PC_Character_Info_Combat", "Combat"), (context and context.combatText) or "Melee", x, y, labelWidth)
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
    }
end
