-- Shared memory projection and social circle row builder.
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"

return function(Projections, Internal)
    local finiteNumber = Internal.finiteNumber

    local function compareSocialCircleRow(a, b)
        if a._rank ~= b._rank then return a._rank > b._rank end
        return tostring(a.name or "") < tostring(b.name or "")
    end

    Projections.MEMORY_LABELS = {
        saved_from_incapacitation = "Saved from incapacitation",
        protected_from_attacker = "Protected in combat",
        abandoned_in_combat = "Abandoned in combat",
        reconciled_difference = "Reconciled after tension",
        heated_argument = "Heated argument",
        shared_road_news = "Swapped road news",
        heartfelt_talk = "Heartfelt conversation",
        combat_debrief = "Post-combat debrief",
        camp_chitchat = "Camp conversation",
        friendship_established = "Became friends",
        romance_accepted = "Became partners",
        romance_rejected = "Turned down romance",
        harmed_bonded_kin = "Harmed a loved one",
        slain_bonded_kin = "Killed a loved one",
        social_gift = "Exchanged a gift",
        social_compliment = "Shared a compliment",
        social_thank = "Expressed gratitude",
        social_apology = "Cleared the air",
        social_insult = "Exchanged harsh words",
        social_hostile_remark = "Sharp words",
        social_threat = "Made a threat",
        social_complain = "Vented about the road",
        social_self_reflection = "Moment of reflection",
        conversation_outcome = "Memorable talk",
    }

    function Projections.HumanizeMemoryType(memType)
        local key = tostring(memType or "")
        if Projections.MEMORY_LABELS[key] then
            return Projections.MEMORY_LABELS[key]
        end
        local s = string.gsub(key, "^core%.social%.", "")
        s = string.gsub(s, "[_%.]+", " ")
        s = string.gsub(s, "^%s+", "")
        if s == "" then return "Shared memory" end
        return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
    end

    function Projections.ProjectMemories(rawMemories, opts)
        if type(rawMemories) ~= "table" or #rawMemories == 0 then return {} end
        opts = type(opts) == "table" and opts or {}
        local limit = math.max(1, math.floor(tonumber(opts.limit) or 12))
        local out = {}
        local startIdx = math.max(1, #rawMemories - limit + 1)
        for i = #rawMemories, startIdx, -1 do
            local m = rawMemories[i]
            if type(m) == "table" and tostring(m.type or "") ~= "" then
                out[#out + 1] = {
                    id = tostring(m.id or ("mem:" .. tostring(i))),
                    type = tostring(m.type),
                    label = Projections.HumanizeMemoryType(m.type),
                    approvalEffect = finiteNumber(m.approvalEffect),
                    respectEffect = finiteNumber(m.respectEffect),
                    createdAt = finiteNumber(m.createdAt),
                    permanent = m.permanent == true or m.retentionClass == "ANCHOR",
                    sourceMode = tostring(m.sourceMode or m.knowledgeSource or "experienced"),
                }
            end
        end
        return out
    end

    function Projections.ProjectSocialCircle(socialOrRecord, excludeKey, opts)
        opts = type(opts) == "table" and opts or {}
        local rels = nil
        if type(socialOrRecord) == "table" then
            if type(socialOrRecord.relationships) == "table" then
                rels = socialOrRecord.relationships
            elseif type(socialOrRecord.social) == "table"
                and type(socialOrRecord.social.relationships) == "table"
            then
                rels = socialOrRecord.social.relationships
            end
        end
        if type(rels) ~= "table" then return {} end

        local minFamiliarity = tonumber(opts.minFamiliarity) or 15
        local limit = math.max(1, math.floor(tonumber(opts.limit) or 8))
        local resolveActor = type(opts.resolveActor) == "function" and opts.resolveActor or nil
        local actorsMod = rawget(PsychopatzCore, "Actors")
        local registry = opts.registry
            or (type(actorsMod) == "table" and rawget(actorsMod, "DefaultRegistry"))
            or nil
        local graph = opts.graph
            or rawget(PsychopatzCore, "RelationshipGraph")
            or nil
        local excl = tostring(excludeKey or "")
        local rows = {}

        for targetKey, rel in pairs(rels) do
            local tKey = tostring(targetKey or "")
            if tKey ~= "" and tKey ~= excl and type(rel) == "table" then
                local prefix, otherID = string.match(tKey, "^([%w_]+):(.+)$")
                if otherID and (prefix == "npc" or prefix == "actor") then
                    local hasBond = type(rel.bond) == "table"
                        and tostring(rel.bond.class or "none") ~= "none"
                    local fam = finiteNumber(rel.familiarity)
                    if hasBond or fam >= minFamiliarity then
                        local resolvedName = nil
                        local deceased = false
                        if resolveActor then
                            local info = resolveActor(otherID, tKey)
                            if type(info) == "table" then
                                resolvedName = info.name or info.displayName
                                deceased = info.deceased == true or info.alive == false
                            elseif type(info) == "string" and info ~= "" then
                                resolvedName = info
                            end
                        elseif registry and type(registry.ProjectIdentity) == "function" then
                            local proj = registry:ProjectIdentity(otherID) or registry:ProjectIdentity(tKey)
                            if type(proj) == "table" then
                                resolvedName = proj.displayName or proj.name
                                deceased = proj.status == "RETIRED" and proj.reason == "dead"
                            end
                        end
                        local name = (type(resolvedName) == "string" and resolvedName ~= "" and resolvedName)
                            or (type(rel.historicalLabel) == "string" and rel.historicalLabel ~= "" and rel.historicalLabel)
                            or otherID
                        local app = finiteNumber(rel.approval)
                        local resp = finiteNumber(rel.respect)
                        local badge = nil
                        local bondCopy = nil
                        if hasBond then
                            bondCopy = {
                                class = tostring(rel.bond.class),
                                kind = rel.bond.kind,
                            }
                            if SocialBonds and type(SocialBonds.FormatBadge) == "function" then
                                badge = SocialBonds.FormatBadge(rel.bond, { approval = app, respect = resp })
                            else
                                badge = string.upper(tostring(rel.bond.kind or rel.bond.class))
                            end
                        end
                        local attitude = (graph and type(graph.ResolveAttitude) == "function")
                            and graph.ResolveAttitude(app, resp)
                            or Projections.ResolveAttitude(app, resp)
                        rows[#rows + 1] = {
                            targetID = otherID,
                            name = tostring(name),
                            bond = bondCopy,
                            bondBadge = badge,
                            attitude = attitude,
                            approval = app,
                            respect = resp,
                            familiarity = fam,
                            deceased = deceased,
                            _rank = (hasBond and 1000 or 0) + fam + math.abs(app),
                        }
                    end
                end
            end
        end

        if #rows > 1 then
            PCUtil.sort(rows, compareSocialCircleRow)
        end
        local out = {}
        for i = 1, math.min(limit, #rows) do
            rows[i]._rank = nil
            out[i] = rows[i]
        end
        return out
    end
end
