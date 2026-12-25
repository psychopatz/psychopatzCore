-- Affordance_Realization: localized text resolution, style selection, role rendering.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local Affordance = ConvoEngine.Affordance
local Internal = Affordance.Internal
local TextBinding = ConvoEngine.TextBinding
local activeLanguage = Internal.ActiveLanguage
local stableIndex = Internal.StableIndex

local function lookupExternalKey(key, fallback)
    if type(key) ~= "string" or key == "" then
        return nil
    end
    local core = PsychopatzCore
    local tr = type(core) == "table" and core.Translation or nil
    if type(tr) == "table" and type(tr.GetKey) == "function" then
        local ok, value = pcall(tr.GetKey, key, fallback)
        if ok and type(value) == "string" and value ~= "" and value ~= key then
            return value
        end
    end
    return nil
end

local function resolveLocalizedList(translations, fallback, language, seed, explicitIndex, key, variantCount)
    local tbl = type(translations) == "table" and translations or {}
    local list = tbl[language] or tbl.EN
    if type(list) == "table" and #list > 0 then
        local idx = tonumber(explicitIndex)
        if not idx then
            idx = stableIndex(seed, #list)
        else
            idx = ((math.floor(idx) - 1) % #list) + 1
        end
        return list[idx]
    end
    if type(list) == "string" and list ~= "" then
        return list
    end
    local count = tonumber(variantCount) or 1
    if count > 1 and type(key) == "string" and key ~= "" then
        local idx = tonumber(explicitIndex)
        if not idx then
            idx = stableIndex(seed, count)
        else
            idx = ((math.floor(idx) - 1) % count) + 1
        end
        local indexed = lookupExternalKey(key .. "." .. tostring(idx), nil)
        if indexed then return indexed end
    end
    local resolved = lookupExternalKey(key, nil)
    if resolved then return resolved end
    return type(fallback) == "string" and fallback ~= "" and fallback or nil
end

local function selectRealizationTemplate(sayBlock, options)
    if type(sayBlock) ~= "table" or type(sayBlock.realizations) ~= "table" then
        return nil
    end
    local rkey = tostring((type(options) == "table" and options.realizationKey) or "")
    local keyOrder = type(sayBlock.keyOrder) == "table" and sayBlock.keyOrder or nil
    if rkey == "" then
        if keyOrder and #keyOrder > 0 then
            local seed = type(options) == "table" and options.seed or ""
            if type(options) == "table" and options.realizationIndex ~= nil then
                local idx = ((math.floor(tonumber(options.realizationIndex) or 1) - 1) % #keyOrder) + 1
                rkey = tostring(keyOrder[idx])
            else
                rkey = tostring(keyOrder[stableIndex(seed, #keyOrder)])
            end
        else
            rkey = "1"
        end
    end
    local realization = sayBlock.realizations[rkey] or sayBlock.realizations["1"]
    if type(realization) ~= "table" or type(realization.variants) ~= "table" then
        return nil
    end
    local wanted = tostring((type(options) == "table" and options.style) or "neutral")
    local chosen, neutralVar = nil, nil
    for _, v in ipairs(realization.variants) do
        if type(v) == "table" then
            if tostring(v.id or "") == wanted then chosen = v break end
            if neutralVar == nil and tostring(v.id or "") == "neutral" then neutralVar = v end
        end
    end
    return chosen or neutralVar or realization.variants[1], rkey
end

local function renderTemplateText(rawText, context, bindings)
    if type(rawText) ~= "string" or rawText == "" then
        return nil, "role_text_missing"
    end
    if string.find(rawText, "{", 1, true) then
        local tb = ConvoEngine.TextBinding or TextBinding
        return tb.Render(rawText, context or {}, bindings)
    end
    return rawText
end

function Affordance.RenderRoleText(planOrFamily, role, context, options)
    local family = type(planOrFamily) == "table"
        and (planOrFamily.exchangeFamily or planOrFamily)
        or nil
    if type(family) ~= "table" then
        return nil, "exchange_family_missing"
    end
    local language = activeLanguage(options)
    local seed = type(options) == "table" and options.seed or family.familyID
    local explicitIndex = type(options) == "table" and options.index or nil
    local bindings = family.bindings

    if role == "button_label" then
        local aff = family.affordance
        if type(aff) ~= "table" then
            return nil, "button_label_missing"
        end
        local raw = resolveLocalizedList(aff.translations, aff.labelFallback, language, seed, 1, aff.labelKey, 1)
        if not raw then return nil, "button_label_missing" end
        return renderTemplateText(raw, context, bindings)
    elseif role == "spoken_action" then
        local chosen = selectRealizationTemplate(family.initiatingSay, options)
        if type(chosen) ~= "table" then
            return nil, "spoken_action_missing"
        end
        local raw = resolveLocalizedList(chosen.translations, chosen.fallback, language, seed, explicitIndex, chosen.templateID, chosen.variantCount)
        if not raw then return nil, "spoken_action_missing" end
        return renderTemplateText(raw, context, bindings)
    elseif role == "response" then
        local outcome = type(options) == "table" and tostring(options.outcome or "") or ""
        local replies = type(family.replies) == "table" and family.replies or nil
        local branch = replies and replies[outcome] or nil
        if type(branch) ~= "table" then
            return nil, "response_outcome_missing"
        end
        local chosen = nil
        if type(branch.say) == "table" then
            chosen = selectRealizationTemplate(branch.say, options)
        elseif type(branch.variants) == "table" then
            local wanted = tostring((type(options) == "table" and options.style) or "neutral")
            local neutralVar = nil
            for _, v in ipairs(branch.variants) do
                if type(v) == "table" then
                    if tostring(v.id or "") == wanted then chosen = v break end
                    if neutralVar == nil and tostring(v.id or "") == "neutral" then neutralVar = v end
                end
            end
            chosen = chosen or neutralVar or branch.variants[1]
        end
        if type(chosen) ~= "table" then
            return nil, "response_text_missing"
        end
        local raw = resolveLocalizedList(chosen.translations, chosen.fallback, language, seed, explicitIndex, chosen.templateID, chosen.variantCount)
        if not raw then return nil, "response_text_missing" end
        return renderTemplateText(raw, context, bindings)
    end
    return nil, "unknown_text_role"
end
