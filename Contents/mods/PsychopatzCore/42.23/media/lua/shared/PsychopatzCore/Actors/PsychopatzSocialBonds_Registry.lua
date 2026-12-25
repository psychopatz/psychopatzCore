-- Bond kind registration and context contributor registry for PsychopatzSocialBonds.
return function(SocialBonds, Internal)
    local CLASS_ALIASES = Internal.CLASS_ALIASES
    local normStr = Internal.normStr
    local boundedString = Internal.boundedString
    local appendSortedUnique = Internal.appendSortedUnique
    local normalizeTransitionSet = Internal.normalizeTransitionSet

    ---Registers (or updates) a directed social bond kind in the unified schema.
    function SocialBonds.RegisterKind(kindID, spec)
        local id = normStr(kindID)
        if id == "" or type(spec) ~= "table" then return false, "invalid_bond_kind_spec" end
        local cls = normStr(spec.class)
        cls = CLASS_ALIASES[cls] or cls
        if cls == "" or cls == "none" then return false, "bond_class_required" end

        local rec = spec.reciprocal
        local recTable = nil
        if type(rec) == "string" then
            local rk = normStr(rec)
            if rk ~= "" then recTable = { male = rk, female = rk } end
        elseif type(rec) == "table" then
            local rm = normStr(rec.male or rec.default or "")
            local rf = normStr(rec.female or rec.default or "")
            if rm ~= "" or rf ~= "" then
                recTable = { male = rm ~= "" and rm or rf, female = rf ~= "" and rf or rm }
            end
        end

        local ageGap = nil
        if type(spec.ageGap) == "table" then
            ageGap = {
                min = tonumber(spec.ageGap.min),
                max = tonumber(spec.ageGap.max),
                maxAbs = tonumber(spec.ageGap.maxAbs),
                reason = tostring(spec.ageGap.reason or (id .. "_age_gap_invalid")),
            }
        end

        local standing = type(spec.defaultStanding) == "table" and {
            approval = tonumber(spec.defaultStanding.approval) or 0,
            respect = tonumber(spec.defaultStanding.respect) or 0,
            familiarity = tonumber(spec.defaultStanding.familiarity) or 50,
            state = tostring(spec.defaultStanding.state or "neutral"),
        } or { approval = 0, respect = 0, familiarity = 50, state = "neutral" }

        local def = {
            id = id,
            class = cls,
            relBond = normStr(spec.relBond or id),
            vocative = type(spec.vocative) == "string" and spec.vocative ~= "" and spec.vocative or nil,
            noun = type(spec.noun) == "string" and spec.noun ~= "" and spec.noun or nil,
            femaleNoun = type(spec.femaleNoun) == "string" and spec.femaleNoun ~= "" and spec.femaleNoun or nil,
            maleNoun = type(spec.maleNoun) == "string" and spec.maleNoun ~= "" and spec.maleNoun or nil,
            kinTitle = type(spec.kinTitle) == "string" and spec.kinTitle ~= "" and spec.kinTitle or nil,
            badge = type(spec.badge) == "string" and spec.badge ~= "" and spec.badge or string.upper(string.gsub(id, "_", " ")),
            reciprocal = recTable,
            ageGap = ageGap,
            symmetry = spec.symmetry == "directed" and "directed" or "reciprocal",
            immutable = spec.immutable == true,
            allowRomance = spec.allowRomance ~= false,
            rippleScale = tonumber(spec.rippleScale) or 0,
            estrangedThreshold = tonumber(spec.estrangedThreshold),
            defaultStanding = standing,
            transitionsTo = normalizeTransitionSet(spec.transitionsTo),
        }

        SocialBonds._kinds[id] = def
        appendSortedUnique(SocialBonds._kindOrder, id)

        SocialBonds.VALID_CLASSES[cls] = true
        SocialBonds.CLASS_FOR_KIND[id] = cls
        if cls == "family" then SocialBonds.VALID_FAMILY_KINDS[id] = true
        elseif cls == "lover" then SocialBonds.VALID_LOVER_KINDS[id] = true
        elseif cls == "friend" then SocialBonds.VALID_FRIEND_KINDS[id] = true
        elseif cls == "enmity" then SocialBonds.VALID_ENMITY_KINDS[id] = true end
        if spec.isClassDefault == true or not SocialBonds._classDefaults[cls] then
            if cls ~= "family" then SocialBonds._classDefaults[cls] = id end
        end

        if type(spec.aliases) == "table" then
            for i = 1, #spec.aliases do
                local al = normStr(spec.aliases[i])
                if al ~= "" then
                    SocialBonds._aliases[al] = id
                    SocialBonds.CLASS_FOR_KIND[al] = cls
                end
            end
        end
        return true, id
    end

    local function resolveKindKey(raw)
        local k = normStr(raw)
        if k == "" then return "" end
        return SocialBonds._aliases[k] or k
    end

    Internal.resolveKindKey = resolveKindKey

    function SocialBonds.GetKind(kindID)
        local k = resolveKindKey(kindID)
        return k ~= "" and SocialBonds._kinds[k] or nil
    end

    function SocialBonds.ListKinds(classFilter)
        local cf = classFilter and normStr(classFilter) or nil
        cf = cf and (CLASS_ALIASES[cf] or cf) or nil
        local out = {}
        for i = 1, #SocialBonds._kindOrder do
            local id = SocialBonds._kindOrder[i]
            local def = SocialBonds._kinds[id]
            if def and (not cf or def.class == cf) then out[#out + 1] = id end
        end
        return out
    end

    ---Registers an additive domain context contributor called at the end of BuildDialogueContext(spec).
    function SocialBonds.RegisterContextContributor(id, fn)
        local key = boundedString(id, 96)
        if not key or type(fn) ~= "function" then return false, "invalid_contributor" end
        SocialBonds._contextContributors[key] = fn
        appendSortedUnique(SocialBonds._contributorOrder, key)
        return true, key
    end

    function SocialBonds.UnregisterContextContributor(id)
        local key = tostring(id or "")
        if not SocialBonds._contextContributors[key] then return false end
        SocialBonds._contextContributors[key] = nil
        for i = #SocialBonds._contributorOrder, 1, -1 do
            if SocialBonds._contributorOrder[i] == key then
                table.remove(SocialBonds._contributorOrder, i)
            end
        end
        return true
    end
end
