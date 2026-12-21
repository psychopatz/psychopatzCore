-- Core Character Window tabs: Info, Profile (Dossier), Interactions, plus
-- declarative disclaimer stubs for Project Hoomans-only immersive tabs.
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.CharacterWindow = PsychopatzCore.CharacterWindow or {}

local CW = PsychopatzCore.CharacterWindow

local function tr(key, fallback)
    if type(getText) == "function" and type(key) == "string" and key ~= "" then
        local ok, value = pcall(getText, key)
        if ok and value and value ~= "" and value ~= key then
            return tostring(value)
        end
    end
    return tostring(fallback or key or "")
end

local function attitudeLabel(approval, respect)
    approval = tonumber(approval) or 0
    respect = tonumber(respect) or 0
    if approval <= -25 then return "Hostile" end
    if approval <= -10 then return "Wary" end
    if approval >= 40 and respect >= 20 then return "Trusted" end
    if approval >= 25 then return "Friendly" end
    if approval >= 10 then return "Warm" end
    return "Neutral"
end

local function signed(v)
    return string.format("%+.1f", tonumber(v) or 0)
end

local function safeDrawText(view, text, x, y, r, g, b, a, font)
    if view and type(view.drawText) == "function" then
        view:drawText(tostring(text or ""), x, y, r, g, b, a, font or (UIFont and UIFont.Small))
    end
end

local function canDebug()
    local dbg = PsychopatzCore and PsychopatzCore.DebugClient or PsychopatzCore and PsychopatzCore.ActorDebugClient
    if dbg and type(dbg.CanUseDebug) == "function" then
        return dbg.CanUseDebug() == true
    end
    local player = (getSpecificPlayer and getSpecificPlayer(0)) or (getPlayer and getPlayer()) or nil
    if not player then return true end
    if PsychopatzCore and PsychopatzCore.Debug and type(PsychopatzCore.Debug.CanUse) == "function" then
        return PsychopatzCore.Debug.CanUse(player) == true
    end
    return false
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

local function lineHeightOf()
    if getTextManager then
        local tm = getTextManager()
        if tm and tm.getFontHeight and UIFont then
            return tm:getFontHeight(UIFont.Small) + 6
        end
    end
    return 20
end

local function renderDisclaimer(def, view, _, _, topY)
    local colors = resolveThemeColors()
    local lh = lineHeightOf()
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

function CW.RegisterCoreTabs()
    -- 1. Info Tab (Core)
    CW.RegisterTab({
        id = "Info",
        labelKey = "UI_PC_Character_Tab_Info",
        label = "Info",
        order = 10,
        isCoreDefault = true,
        create = function(view)
            -- Only mount the 3D portrait panel when a portrait spec is actually
            -- available on context, avoiding unbound UI3DModel NPEs.
            view.portraitPanel = nil
        end,
        setContext = function(view, context)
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
                    local panel = cls:new(12, 12, 132, 240, {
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
            local pw = math.max(110, math.min(168, math.floor((view.width or 480) * 0.30)))
            local ph = math.max(200, math.min(300, (view.height or 360) - 24))
            if view.portraitPanel.setPortraitBounds then
                view.portraitPanel:setPortraitBounds(12, 12, pw, ph)
            end
        end,
        render = function(view, context, topY)
            local colors = resolveThemeColors()
            local lh = lineHeightOf()
            local leftX = (view.portraitPanel and view.portraitPanel.isVisible and view.portraitPanel:isVisible()) and 164 or 16
            local y = topY
            local name = tostring((context and (context.displayName or context.name)) or view.actorID or "Unknown")
            safeDrawText(view, name, leftX, y, colors.text.r, colors.text.g, colors.text.b, 1, UIFont and UIFont.Medium)
            y = y + lh + 4
            local rows = {
                { "Actor ID", tostring(view.actorID or "-") },
                { "Role", tostring((context and context.role) or "-") },
                { "Provider", tostring((context and context.provider) or "-") },
                { "State", tostring((context and context.presenceState) or "abstract") },
                { "Faction", tostring((context and context.factionName) or "-") },
            }
            local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
            local st = (socialClient and type(socialClient.GetState) == "function")
                and socialClient.GetState(view.actorID) or nil
            if st then
                rows[#rows + 1] = { "Attitude", attitudeLabel(st.approval, st.respect) }
            end
            for i = 1, #rows do
                safeDrawText(view, rows[i][1] .. ":", leftX, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
                safeDrawText(view, rows[i][2], leftX + 96, y, colors.text.r, colors.text.g, colors.text.b, 1)
                y = y + lh
            end
            if context and type(context.extraInfoRows) == "table" then
                for i = 1, #context.extraInfoRows do
                    local r = context.extraInfoRows[i]
                    safeDrawText(view, tostring(r.label or "") .. ":", leftX, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
                    safeDrawText(view, tostring(r.value or ""), leftX + 96, y, colors.text.r, colors.text.g, colors.text.b, 1)
                    y = y + lh
                end
            end
            return math.max(y + 12, view.portraitPanel and 270 or 0)
        end,
    })

    -- 2. Profile / Dossier Tab (Core)
    CW.RegisterTab({
        id = "Dossier",
        labelKey = "UI_PC_Character_Tab_Profile",
        label = "Profile",
        order = 20,
        isCoreDefault = true,
        render = function(view, context, topY)
            local colors = resolveThemeColors()
            local lh = lineHeightOf()
            local y = topY
            local knowledge = context and context.knowledge or nil
            local rows = {}
            if knowledge and type(knowledge.nameKnown) == "boolean" then
                rows[#rows + 1] = { "Name Known", knowledge.nameKnown and "Yes" or "No" }
            end
            if knowledge and type(knowledge.facts) == "table" then
                for k, v in pairs(knowledge.facts) do
                    rows[#rows + 1] = { tostring(k), tostring(v) }
                end
            end
            if type(context and context.dossierRows) == "table" then
                for i = 1, #context.dossierRows do
                    local r = context.dossierRows[i]
                    rows[#rows + 1] = { tostring(r.label or ""), tostring(r.value or "") }
                end
            end
            if #rows == 0 then
                safeDrawText(view, tr("UI_PC_Character_NoObservations", "NO OBSERVATIONS YET"),
                    16, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
                y = y + lh
                safeDrawText(view, tr("UI_PC_Character_DossierHint",
                    "Talk to or spend time with this character to discover more."),
                    16, y, colors.text.r, colors.text.g, colors.text.b, 1)
                return y + lh + 12
            end
            for i = 1, #rows do
                safeDrawText(view, rows[i][1], 16, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
                safeDrawText(view, rows[i][2], 180, y, colors.text.r, colors.text.g, colors.text.b, 1)
                y = y + lh
            end
            return y + 12
        end,
    })

    -- 3. Interactions Tab (Core — live social state + bounded diary ring)
    CW.RegisterTab({
        id = "Interactions",
        labelKey = "UI_PC_Character_Tab_Interactions",
        label = "Interactions",
        order = 30,
        isCoreDefault = true,
        render = function(view, context, topY)
            local colors = resolveThemeColors()
            local lh = lineHeightOf()
            local y = topY
            local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
            local st = (context and context.socialState)
                or ((socialClient and type(socialClient.GetState) == "function") and socialClient.GetState(view.actorID) or nil)
            local diary = (context and context.diary)
                or ((socialClient and type(socialClient.GetDiary) == "function") and socialClient.GetDiary(view.actorID) or {})

            safeDrawText(view, tr("UI_PC_CurrentRelationship", "CURRENT RELATION"),
                16, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
            y = y + lh
            if st then
                safeDrawText(view, attitudeLabel(st.approval, st.respect),
                    24, y, colors.accent.r, colors.accent.g, colors.accent.b, 1)
                y = y + lh
                if canDebug() then
                    safeDrawText(view,
                        "Approval " .. signed(st.approval)
                            .. "   Respect " .. signed(st.respect)
                            .. "   Familiarity " .. signed(st.familiarity)
                            .. "   Hostility " .. tostring(tonumber(st.hostilityCount) or 0),
                        24, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
                    y = y + lh
                end
            else
                safeDrawText(view, "Neutral", 24, y, colors.text.r, colors.text.g, colors.text.b, 1)
                y = y + lh
            end
            y = y + 8
            safeDrawText(view, tr("UI_PC_InteractionHistory", "RECENT INTERACTIONS"),
                16, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
            y = y + lh
            if #diary == 0 then
                safeDrawText(view, tr("UI_PC_NoPlayerInteractions", "NO PLAYER INTERACTIONS RECORDED"),
                    24, y, colors.muted.r, colors.muted.g, colors.muted.b, 1)
                return y + lh + 12
            end
            for i = #diary, 1, -1 do
                local ev = diary[i]
                local line = tostring(ev.actID or ev.kind or "EVENT")
                if ev.appliedDelta and canDebug() then
                    line = line .. " (app " .. signed(ev.appliedDelta.approval)
                        .. ", res " .. signed(ev.appliedDelta.respect) .. ")"
                elseif ev.outcome then
                    line = line .. " - " .. tostring(ev.outcome)
                end
                safeDrawText(view, line, 24, y, colors.text.r, colors.text.g, colors.text.b, 1)
                y = y + lh
            end
            return y + 12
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
