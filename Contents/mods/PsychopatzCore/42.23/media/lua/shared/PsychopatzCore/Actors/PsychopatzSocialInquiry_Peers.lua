-- Peer resolution, provider registration, name matching, and personality impression composer.
-- Loaded by PsychopatzSocialInquiry.lua; attaches public Inquiry peer APIs.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SocialInquiry = PsychopatzCore.SocialInquiry or {}

local Inquiry = PsychopatzCore.SocialInquiry
local I = Inquiry.Internal

function Inquiry.RegisterAspect(aspectID, spec)
    aspectID = I.lowerTrim(aspectID)
    if aspectID == "" or type(spec) ~= "table" or type(spec.evaluate) ~= "function" then
        return false, "invalid_aspect_spec"
    end
    Inquiry._customAspects[aspectID] = spec
    local disc = I.getDisclosure()
    if disc and type(disc.BASE_PEER_GATES) == "table" and tonumber(spec.baseGate) ~= nil then
        disc.BASE_PEER_GATES[aspectID] = tonumber(spec.baseGate)
    end
    return true
end

function Inquiry.RegisterContextProvider(providerID, fn)
    providerID = I.trim(tostring(providerID or ""))
    if providerID == "" or type(fn) ~= "function" then return false end
    local existed = Inquiry._contextProviders[providerID] ~= nil
    Inquiry._contextProviders[providerID] = fn
    if not existed then
        Inquiry._providerOrder[#Inquiry._providerOrder + 1] = providerID
        PC_Util.sort(Inquiry._providerOrder)
    end
    return true
end

function Inquiry.UnregisterContextProvider(providerID)
    providerID = I.trim(tostring(providerID or ""))
    Inquiry._contextProviders[providerID] = nil
    for i = #Inquiry._providerOrder, 1, -1 do
        if Inquiry._providerOrder[i] == providerID then
            table.remove(Inquiry._providerOrder, i)
        end
    end
end

local function collectProviderContext(speakerActor, options, env)
    local merged = {
        peers = {},
        quirksByActorID = {},
        locationByActorID = {},
        roleHintByActorID = {},
    }
    for i = 1, #Inquiry._providerOrder do
        local pid = Inquiry._providerOrder[i]
        local fn = Inquiry._contextProviders[pid]
        if type(fn) == "function" then
            local ok, res = pcall(fn, speakerActor, options, env)
            if ok and type(res) == "table" then
                if type(res.peers) == "table" then
                    for p = 1, #res.peers do
                        merged.peers[#merged.peers + 1] = res.peers[p]
                    end
                end
                if type(res.quirksByActorID) == "table" then
                    for aid, q in pairs(res.quirksByActorID) do
                        if merged.quirksByActorID[aid] == nil then merged.quirksByActorID[aid] = q end
                    end
                end
                if type(res.locationByActorID) == "table" then
                    for aid, loc in pairs(res.locationByActorID) do
                        if merged.locationByActorID[aid] == nil then merged.locationByActorID[aid] = loc end
                    end
                end
                if type(res.roleHintByActorID) == "table" then
                    for aid, rh in pairs(res.roleHintByActorID) do
                        if merged.roleHintByActorID[aid] == nil then merged.roleHintByActorID[aid] = rh end
                    end
                end
            end
        end
    end
    return merged
end

function Inquiry.ResolvePeers(speakerActor, options, env)
    options = type(options) == "table" and options or {}
    local speakerID = I.extractActorID(speakerActor)
    local maxPeers = tonumber(options.maxPeers) or Inquiry.DEFAULT_MAX_PEERS
    local provCtx = collectProviderContext(speakerActor, options, env)

    local byID = {}
    local list = {}

    local function addCandidate(raw, priority)
        local actor = nil
        local aid = ""
        if type(raw) == "string" then
            aid = I.trim(raw)
            actor = I.lookupActorInRegistry(aid, env)
        elseif type(raw) == "table" then
            aid = I.extractActorID(raw)
            local regActor = (aid ~= "" and I.lookupActorInRegistry(aid, env)) or nil
            actor = regActor or raw
            if regActor and raw ~= regActor then
                local overlay = {}
                for k, v in pairs(regActor) do overlay[k] = v end
                for k, v in pairs(raw) do
                    if v ~= nil and overlay[k] == nil then overlay[k] = v end
                end
                if raw.roleID and not overlay.roleID then overlay.roleID = raw.roleID end
                if raw.roleLabel and not overlay.roleLabel then overlay.roleLabel = raw.roleLabel end
                if raw.quirk then overlay.quirk = raw.quirk end
                if raw.locationLabel then overlay.locationLabel = raw.locationLabel end
                actor = overlay
            end
        end
        if aid == "" or aid == speakerID then return end
        if string.match(aid, "^player:") or string.match(aid, "^steam:") then return end
        if byID[aid] then
            if priority < byID[aid].priority then byID[aid].priority = priority end
            return
        end
        if type(actor) ~= "table" then return end
        local first, full, nick = I.extractNames(actor)
        if not first then return end
        local roleID, roleLabel = I.extractRole(actor)
        local entry = {
            actorID = aid,
            name = first,
            fullName = full or first,
            nickname = nick,
            roleID = roleID,
            roleLabel = roleLabel,
            factionID = actor.factionID or (type(actor.identity) == "table" and actor.identity.factionID) or nil,
            factionName = actor.factionName or (type(actor.identity) == "table" and actor.identity.factionName) or nil,
            quirk = actor.quirk or provCtx.quirksByActorID[aid],
            locationLabel = actor.locationLabel or provCtx.locationByActorID[aid],
            roleHint = actor.roleHint or provCtx.roleHintByActorID[aid],
            priority = priority or 50,
            actor = actor,
        }
        byID[aid] = entry
        list[#list + 1] = entry
    end

    if type(options.roster) == "table" then
        for i = 1, #options.roster do
            addCandidate(options.roster[i], 10)
        end
    end

    for i = 1, #provCtx.peers do
        addCandidate(provCtx.peers[i], 15)
    end

    local social = type(speakerActor) == "table" and speakerActor.social or nil
    local rels = type(social) == "table" and social.relationships
        or (type(speakerActor) == "table" and speakerActor.relationships) or nil
    if type(rels) == "table" then
        for rawKey, rel in pairs(rels) do
            if type(rawKey) == "string" and type(rel) == "table" and rel.historical ~= true then
                if not string.match(rawKey, "^player:") and not string.match(rawKey, "^steam:") then
                    local cleanID = string.gsub(rawKey, "^npc:", "")
                    cleanID = string.gsub(cleanID, "^actor:", "")
                    local prio = (type(rel.bond) == "table" and rel.bond.class and rel.bond.class ~= "none") and 20 or 30
                    addCandidate(cleanID, prio)
                end
            end
        end
    end

    local speakerComm, speakerFaction = I.extractGroupFields(speakerActor)
    if (speakerComm and speakerComm ~= "") or (speakerFaction and speakerFaction ~= "") then
        local map = nil
        if type(env) == "table" and type(env.actorsByID) == "table" then
            map = env.actorsByID
        else
            local reg = (type(env) == "table" and env.registry) or I.getDefaultRegistry()
            if reg and type(reg.GetRecordsMap) == "function" then
                map = reg:GetRecordsMap()
            end
        end
        if type(map) == "table" then
            for _, other in pairs(map) do
                if type(other) == "table" then
                    local oid = I.extractActorID(other)
                    if oid ~= "" and oid ~= speakerID then
                        local oComm, oFac = I.extractGroupFields(other)
                        if speakerComm and speakerComm ~= "" and oComm == speakerComm then
                            addCandidate(other, 25)
                        elseif speakerFaction and speakerFaction ~= "" and oFac == speakerFaction then
                            addCandidate(other, 40)
                        end
                    end
                end
            end
        end
    end

    PC_Util.sort(list, I.comparePeers)
    if #list > maxPeers then
        local trimmed = {}
        for i = 1, maxPeers do trimmed[i] = list[i] end
        return trimmed, provCtx
    end
    return list, provCtx
end

function Inquiry.MatchPeerByName(peers, queryText)
    if type(peers) ~= "table" or #peers == 0 then return nil end
    local q = I.lowerTrim(queryText)
    if q == "" then return nil end
    for i = 1, #peers do
        local p = peers[i]
        local first = I.lowerTrim(p.name)
        local full = I.lowerTrim(p.fullName)
        local nick = I.lowerTrim(p.nickname)
        if full ~= "" and (q == full or string.find(q, full, 1, true) ~= nil) then
            return p
        end
        if first ~= "" and (q == first or I.containsWholeWord(q, first)) then
            return p
        end
        if nick ~= "" and (q == nick or I.containsWholeWord(q, nick)) then
            return p
        end
    end
    return nil
end

function Inquiry.ComposePersonalityImpression(targetActor, speakerBond, speakerContext, salt)
    local first = I.extractNames(targetActor) or "They"
    local p = I.pronounsFor(targetActor)
    local stats = I.extractPersonality(targetActor)
    local quirk = (type(targetActor) == "table" and targetActor.quirk)
        or (type(speakerContext) == "table" and speakerContext.quirk) or nil

    local ranked = {}
    for i = 1, #I.AXIS_ORDER do
        local axis = I.AXIS_ORDER[i]
        local val = stats[axis] or 50
        local band = "balanced"
        if val >= 65 then band = "high"
        elseif val <= 35 then band = "low" end
        ranked[#ranked + 1] = {
            axis = axis,
            value = val,
            dev = math.abs(val - 50),
            band = band,
        }
    end
    PC_Util.sort(ranked, I.compareAxesBySalience)

    local top1 = ranked[1]
    local top2 = ranked[2]
    local activeAxes = {}
    local mainLine = ""

    if top1 and top1.band ~= "balanced" and top2 and top2.band ~= "balanced" then
        activeAxes[1] = top1
        activeAxes[2] = top2
        local p1 = I.AXIS_PHRASES[top1.axis][top1.band]
        local p2 = I.AXIS_PHRASES[top2.axis][top2.band]
        local v1 = I.AXIS_VALENCE[top1.axis][top1.band]
        local v2 = I.AXIS_VALENCE[top2.axis][top2.band]
        local leadSpec, followSpec = p1, p2
        if v1 > 0 and v2 < 0 then
            leadSpec, followSpec = p2, p1
        end
        local conj = (v1 ~= v2) and ", but " or ", and "
        local leadText = I.fillPronouns(leadSpec.lead, p)
        local followText = I.fillPronouns(followSpec.follow, p)
        mainLine = first .. " " .. leadText .. conj .. followText .. "."
    elseif top1 and top1.band ~= "balanced" then
        activeAxes[1] = top1
        local p1 = I.AXIS_PHRASES[top1.axis][top1.band]
        mainLine = first .. " " .. I.fillPronouns(p1.lead, p) .. "."
    else
        local idx = (I.stableHash(tostring(salt or first)) % 2) + 1
        if idx == 1 then
            mainLine = first .. "'s pretty level-headed - doesn't rattle easy, doesn't start trouble."
        else
            mainLine = first .. "'s steady enough. Keeps " .. p.poss .. " head down and pulls " .. p.poss .. " weight."
        end
    end

    if type(speakerBond) == "table" then
        if speakerBond.relationQuadrant == "despise" or speakerBond.isEstranged == true then
            mainLine = "If you ask me, " .. mainLine
        elseif speakerBond.bondClass == "family" or speakerBond.bondClass == "lover" then
            local kin = I.formatKinNoun(speakerBond.kinNoun, first)
            mainLine = "Known " .. kin .. " long enough to tell you: " .. mainLine
        end
    end

    local hint = nil
    local quirkKey = I.lowerTrim(quirk)
    if quirkKey ~= "" and I.QUIRK_HINTS[quirkKey] then
        hint = I.capitalizeSentence(I.fillPronouns(I.QUIRK_HINTS[quirkKey], p))
    elseif activeAxes[1] then
        local hintSpec = I.AXIS_PHRASES[activeAxes[1].axis][activeAxes[1].band]
        if hintSpec and hintSpec.hint then
            hint = I.capitalizeSentence(I.fillPronouns(hintSpec.hint, p)) .. "."
        end
    end

    local fullText = hint and (mainLine .. " " .. hint) or mainLine
    return {
        text = fullText,
        axes = activeAxes,
        hint = hint,
        quirk = quirkKey ~= "" and quirkKey or nil,
        pronoun = p,
    }
end

return Inquiry
