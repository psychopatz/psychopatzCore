-- Zero-byte directional kin, shared-history, and role-leverage token hydrator (E6).
-- Internal cohesive slice owned by PsychopatzCore.ConvoEngine.EpistemicReference.
-- Direction invariant: on edge Speaker -> Listener, bondKind describes what
-- Listener is to Speaker (e.g., Mother -> Son has bondKind="son", so
-- SocialBonds.ResolveReciprocal("son", speakerIsFemale=true) == "mother"!).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero hot-path closures, 0 save bytes).

local KinRoles = {}

local _socialBondsMod = nil
local function getSocialBonds()
    if _socialBondsMod ~= nil then return _socialBondsMod or nil end
    local mod = PsychopatzCore and (PsychopatzCore.SocialBonds or (PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds)) or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialBonds")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _socialBondsMod = mod
    return mod or nil
end

local _vprMod = nil
local function getVPR()
    if _vprMod ~= nil then return _vprMod or nil end
    local mod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.VoiceProfileRegistry or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/VoiceProfileRegistry")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _vprMod = mod
    return mod or nil
end

local function normLower(v)
    if type(v) ~= "string" then return "" end
    return (string.gsub(string.gsub(string.lower(v), "^%s+", ""), "%s+$", ""))
end

local function speakerIsFemale(ctx, speakerObj)
    if type(speakerObj) == "table" then
        if speakerObj.isFemale == true or speakerObj.female == true then return true end
        if speakerObj.isFemale == false or speakerObj.female == false then return false end
        local g = normLower(speakerObj.gender)
        if g == "female" or g == "f" then return true end
        if g == "male" or g == "m" then return false end
    end
    if type(ctx) == "table" then
        if ctx.isFemale == true or ctx.female == true then return true end
        local g = normLower(ctx.speakerGender or ctx.gender)
        if g == "female" or g == "f" then return true end
        if g == "male" or g == "m" then return false end
    end
    return nil
end

local PARENT_ROLES = { mother = true, father = true, grandmother = true, grandfather = true }
local CHILD_ROLES = { son = true, daughter = true, grandson = true, granddaughter = true }
local SIBLING_ROLES = { sister = true, brother = true }
local SPOUSE_LOVER_ROLES = { wife = true, husband = true, spouse = true, partner = true }

-- Resolves strictly speaker-relative `{speaker.kin_role}` from directed edge Speaker -> Listener.
function KinRoles.ResolveSpeakerKinRole(ctx, speakerObj)
    ctx = type(ctx) == "table" and ctx or {}
    local rel = type(ctx.relationship) == "table" and ctx.relationship or nil
    local bond = type(ctx.bond) == "table" and ctx.bond or (rel and type(rel.bond) == "table" and rel.bond or nil)
    local rawKind = normLower(
        (bond and bond.kind) or ctx.bondKind
        or (ctx.relBond ~= "member" and ctx.relBond ~= "stranger" and ctx.relBond ~= "acquaintance" and ctx.relBond)
        or ""
    )
    local bClass = normLower((bond and bond.class) or ctx.bondClass or "")
    local isFem = speakerIsFemale(ctx, speakerObj)

    if rawKind == "" and bClass == "lover" then rawKind = "lover" end
    if rawKind == "" then return nil end

    if rawKind == "spouse" then
        if isFem == true then return "wife"
        elseif isFem == false then return "husband"
        else return "spouse" end
    end
    if rawKind == "lover" then return "partner" end
    if rawKind == "ex_lover" then return "ex" end

    local sb = getSocialBonds()
    if sb and type(sb.ResolveReciprocal) == "function" then
        local recip = sb.ResolveReciprocal(rawKind, isFem == true)
        if type(recip) == "string" and recip ~= "" then
            if recip == "spouse" then
                return (isFem == true and "wife") or (isFem == false and "husband") or "spouse"
            elseif recip == "lover" then
                return "partner"
            elseif recip == "friend" or recip == "close_friend" or recip == "rival" or recip == "nemesis" then
                return nil
            end
            return recip
        end
    end

    -- Minimal fallback when SocialBonds isn't loaded yet
    if rawKind == "son" or rawKind == "daughter" then return (isFem == false) and "father" or "mother" end
    if rawKind == "mother" or rawKind == "father" then return (isFem == true) and "daughter" or "son" end
    if rawKind == "brother" or rawKind == "sister" then return (isFem == true) and "sister" or "brother" end
    if rawKind == "grandson" or rawKind == "granddaughter" then return (isFem == false) and "grandfather" or "grandmother" end
    return nil
end

-- Resolves 1st-person player-facing vocative for the speaker (used in repair chips:
-- "I'm sorry, Mom - I shouldn't have talked to you like that.").
function KinRoles.ResolvePlayerVocativeForSpeaker(ctx, speakerObj)
    ctx = type(ctx) == "table" and ctx or {}
    local isEstranged = ctx.isEstranged == true
        or (type(ctx.bond) == "table" and ctx.bond.estranged == true)
        or (type(ctx.relationship) == "table" and type(ctx.relationship.bond) == "table" and ctx.relationship.bond.estranged == true)
    if isEstranged then return nil end

    local kinRole = ctx.speakerKinRole or KinRoles.ResolveSpeakerKinRole(ctx, speakerObj)
    if kinRole == "mother" then return "Mom" end
    if kinRole == "father" then return "Dad" end
    if kinRole == "grandmother" then return "Grandma" end
    if kinRole == "grandfather" then return "Grandpa" end
    local speakerName = (type(ctx.tokens) == "table" and ctx.tokens["speaker.name"])
        or (type(speakerObj) == "table" and (speakerObj.firstName or speakerObj.name))
        or ctx.npcFirstName or ctx.npcName
    if type(speakerName) == "string" and speakerName ~= "" then
        local first = string.match(speakerName, "^%s*(%S+)")
        if first and first ~= "" then
            local bClass = normLower(ctx.bondClass or (type(ctx.bond) == "table" and ctx.bond.class) or "")
            if SPOUSE_LOVER_ROLES[kinRole] or SIBLING_ROLES[kinRole] or CHILD_ROLES[kinRole]
                or bClass == "lover" or bClass == "family" or bClass == "friend"
            then
                return first
            end
        end
    end
    return nil
end

-- Classifies one canonical bond profile for PAD curves, cutoff rules, and Dialogue nuance.
function KinRoles.ResolveBondProfile(ctx, rel, bond, actor)
    ctx = type(ctx) == "table" and ctx or {}
    rel = type(rel) == "table" and rel or (type(ctx.relationship) == "table" and ctx.relationship or {})
    bond = type(bond) == "table" and bond or (type(ctx.bond) == "table" and ctx.bond or (type(rel.bond) == "table" and rel.bond or {}))

    local isEstranged = (ctx.isEstranged == true) or (bond.isEstranged == true) or (bond.estranged == true)
    local bClass = normLower(ctx.bondClass or bond.bondClass or bond.class or "")
    local bKind = normLower(ctx.bondKind or bond.bondKind or bond.kind or "")
    if isEstranged or bKind == "ex_lover" or bClass == "enmity" or bKind == "rival" or bKind == "nemesis" then
        return "estranged_ex"
    end
    local kinRole = ctx.speakerKinRole or KinRoles.ResolveSpeakerKinRole({
        relationship = rel, bond = bond, bondKind = bKind, bondClass = bClass,
        relBond = ctx.relBond, gender = ctx.gender or ctx.speakerGender, isFemale = ctx.isFemale,
    }, actor or ctx.speakerActor or ctx.npcRecord)

    if PARENT_ROLES[kinRole] then return "parent_to_child" end
    if CHILD_ROLES[kinRole] then return "child_to_parent" end
    if SPOUSE_LOVER_ROLES[kinRole] or bClass == "lover" then return "spouse_lover" end
    if SIBLING_ROLES[kinRole] or bClass == "friend" or bKind == "friend" or bKind == "close_friend" then
        return "sibling_friend"
    end
    local role = normLower(ctx.role or ctx.actorRole or (type(actor) == "table" and (actor.role or actor.archetypeID)) or "")
    if ctx.isTrader == true or role == "trader" or role == "merchant" or (type(actor) == "table" and actor.isTrader == true) then
        return "trader"
    end
    if ctx.isCompanion == true or ctx.isColonist == true or ctx.relBond == "member"
        or role == "medic" or role == "guard" or role == "leader" or role == "farmer" or role == "companion" or role == "colonist"
    then
        return "companion_role"
    end
    return "stranger"
end

function KinRoles.ResolveSharedHistory(ctx, kinRole, bondProfile)
    ctx = type(ctx) == "table" and ctx or {}
    local gist = type(ctx.gist) == "table" and ctx.gist or nil
    if gist and gist.lastGoodTurnTag == "healed_me" then return "stitching you back together" end
    if gist and gist.lastGoodTurnTag == "saved_in_combat" then return "keeping you alive when things went sideways" end
    local anchor = normLower(ctx.topAnchorType or (type(ctx.relationship) == "table" and ctx.relationship.topAnchorType) or "")
    if anchor == "saved_from_incapacitation" or anchor == "saved_life" then
        return "everything I've done to keep you alive"
    end
    if anchor == "medical_aid" or anchor == "healed" then
        return "stitching you back together"
    end
    local day = tonumber(ctx.day) or math.floor((tonumber(ctx.worldAgeHours) or 0) / 24)
    if bondProfile == "parent_to_child" then
        return (day >= 14) and "everything I've done to keep you alive" or "raising you and keeping you breathing"
    elseif bondProfile == "child_to_parent" then
        return "everything we've been through as a family"
    elseif bondProfile == "spouse_lover" then
        return "everything we've been through together"
    elseif bondProfile == "sibling_friend" then
        return (kinRole == "sister" or kinRole == "brother")
            and "everything we've survived together"
            or "watching your back since day one"
    elseif bondProfile == "companion_role" then
        local role = normLower(ctx.role or ctx.actorRole or "")
        if role == "medic" then return "stitching you back together" end
        if role == "guard" then return "standing watch while you slept" end
        return "watching your back since day one"
    elseif bondProfile == "estranged_ex" then
        return "everything you already put me through"
    end
    return nil
end

function KinRoles.Hydrate(ctx, tokens, speakerObj)
    ctx = type(ctx) == "table" and ctx or {}
    tokens = type(tokens) == "table" and tokens or {}

    local kinRole = KinRoles.ResolveSpeakerKinRole(ctx, speakerObj)
    if kinRole and kinRole ~= "" then
        ctx.speakerKinRole = kinRole
        if tokens["speaker.kin_role"] == nil or tokens["speaker.kin_role"] == "" then
            tokens["speaker.kin_role"] = kinRole
        end
    end

    local bondProfile = KinRoles.ResolveBondProfile(ctx, ctx.relationship, ctx.bond, speakerObj)
    ctx.bondProfile = bondProfile

    local shared = KinRoles.ResolveSharedHistory(ctx, kinRole, bondProfile)
    if shared and (tokens["bond.shared_history"] == nil or tokens["bond.shared_history"] == "") then
        tokens["bond.shared_history"] = shared
    end

    local vpr = getVPR()
    local specRole = (type(speakerObj) == "table" and (speakerObj.role or speakerObj.archetypeID)) or nil
    local rawRole = ctx.role or ctx.actorRole or ctx.traderRole or specRole
    if normLower(rawRole or "") == "companion" and specRole and normLower(specRole) ~= "companion" then
        rawRole = specRole
    end
    if vpr and type(vpr.GetRoleLeverage) == "function" and rawRole then
        local lev = vpr.GetRoleLeverage(rawRole)
        if lev and (tokens["speaker.role_leverage"] == nil or tokens["speaker.role_leverage"] == "") then
            tokens["speaker.role_leverage"] = lev
        end
    end

    -- Safety: when speaker IS the parent, never address listener as "Mom"/"Dad"!
    if PARENT_ROLES[kinRole] then
        local curVoc = normLower(tokens["listener.vocative"] or "")
        if curVoc == "mom" or curVoc == "dad" or curVoc == "grandma" or curVoc == "grandpa" then
            tokens["listener.vocative"] = nil
        end
    end
    return kinRole, bondProfile
end

-- Kin-aware fallback vocative when the ~35% name cadence does not emit the player's first name.
-- Guarantees a mother/father calls their child "son"/"daughter"/"kid" (never "stranger" or "Mom")
-- and bonded family/lovers never call each other "stranger".
function KinRoles.FallbackVocative(ctx, listenerName, nameKnown)
    ctx = type(ctx) == "table" and ctx or {}
    if ctx.isEstranged == true then return nil end
    local kinRole = ctx.speakerKinRole
    if PARENT_ROLES[kinRole] then
        local bKind = normLower(ctx.bondKind or (type(ctx.bond) == "table" and ctx.bond.kind) or "")
        if bKind == "son" or bKind == "grandson" then return "son" end
        if bKind == "daughter" or bKind == "granddaughter" then return "daughter" end
        local lObj = type(ctx.listenerActor) == "table" and ctx.listenerActor or nil
        if lObj and (lObj.isFemale == true or lObj.female == true or normLower(lObj.gender) == "female") then
            return "daughter"
        elseif lObj and (lObj.isFemale == false or lObj.female == false or normLower(lObj.gender) == "male") then
            return "son"
        end
        return (nameKnown and type(listenerName) == "string" and listenerName ~= "") and listenerName or "kid"
    end
    if SPOUSE_LOVER_ROLES[kinRole] or normLower(ctx.bondClass or "") == "lover" then
        if nameKnown and type(listenerName) == "string" and listenerName ~= "" then return listenerName end
        return "hon"
    end
    if SIBLING_ROLES[kinRole] or CHILD_ROLES[kinRole] then
        if nameKnown and type(listenerName) == "string" and listenerName ~= "" then return listenerName end
    end
    return nil
end

return KinRoles
