-- Canonical built-in offense registrations and unforgivable kin-harm checks
-- for PsychopatzCore.SocialApology. Cohesive internal slice (Kahlua2-safe Lua 5.1).

local UNFORGIVABLE_MEMORIES = {
    killed_bonded_kin = true,
    killed_family = true,
    killed_lover = true,
    killed_friend = true,
    kin_killed = true,
    murdered_bond = true,
    player_killed_kin = true,
}

local function lookupRelationship(actorSocial, targetKey)
    if type(actorSocial) ~= "table" then return nil end
    local rels = type(actorSocial.relationships) == "table" and actorSocial.relationships or nil
    if not rels then return nil end
    local key = tostring(targetKey or "player:local")
    if type(rels[key]) == "table" then return rels[key] end
    local alt = string.gsub(key, "^player:", "")
    if type(rels[alt]) == "table" then return rels[alt] end
    return nil
end

local function matchesTargetKey(candidate, targetKey)
    local c = tostring(candidate or "")
    local t = tostring(targetKey or "")
    if c == "" or t == "" then return false end
    if c == t then return true end
    local cStrip = string.gsub(c, "^player:", "")
    local tStrip = string.gsub(t, "^player:", "")
    return cStrip == tStrip
end

return function(SocialApology)
    SocialApology._lookupRelationship = lookupRelationship
    SocialApology._matchesTargetKey = matchesTargetKey

    function SocialApology.IsUnforgivable(actorSocial, targetKey, actor)
        local social = actorSocial or (type(actor) == "table" and actor.social) or nil
        local rel = lookupRelationship(social, targetKey)
        local checkLists = {}
        if rel and type(rel.memories) == "table" then
            checkLists[#checkLists + 1] = rel.memories
        end
        if type(social) == "table" and type(social.memories) == "table" then
            checkLists[#checkLists + 1] = social.memories
        end
        for li = 1, #checkLists do
            local list = checkLists[li]
            for i = 1, #list do
                local m = list[i]
                if type(m) == "table" then
                    local mType = string.lower(tostring(m.type or ""))
                    if UNFORGIVABLE_MEMORIES[mType] then
                        if not m.aboutKey and not m.subjectKey
                            or matchesTargetKey(m.aboutKey or m.subjectKey, targetKey)
                        then
                            return true, mType
                        end
                    end
                end
            end
        end

        if type(social) == "table" and type(social.relationships) == "table" then
            for _, edge in pairs(social.relationships) do
                if type(edge) == "table" and type(edge.bond) == "table" then
                    local cls = string.lower(tostring(edge.bond.class or ""))
                    if cls == "family" or cls == "lover" or cls == "friend" then
                        local meta = type(edge.bond.meta) == "table" and edge.bond.meta or nil
                        local killer = (meta and (meta.killedBy or meta.killerKey))
                            or edge.killedBy or edge.killerKey
                        if killer and matchesTargetKey(killer, targetKey) then
                            return true, "killed_bonded_kin"
                        end
                    end
                end
            end
        end

        return false, nil
    end
    SocialApology.RegisterOffense("assault", {
        severity = "severe",
        label = "Apologize for hurting them",
        utterance = "I'm sorry I hit you earlier - that was out of line.",
        topic = "apology_assault",
        memories = { "assault", "friendly_fire", "player_hit_npc" },
        keywords = { "hit you", "shot you", "shooting you", "hurt you", "attacked you", "swung at you", "punched you" },
    })

    SocialApology.RegisterOffense("threat", {
        severity = "severe",
        label = "Apologize for threatening them",
        utterance = "I'm sorry for threatening you - I crossed the line.",
        topic = "apology_threat",
        memories = { "social_threat", "threat" },
        keywords = { "threatened you", "threatening you", "threat", "pointed my", "pulled a gun" },
    })

    SocialApology.RegisterOffense("betrayal", {
        severity = "severe",
        label = "Apologize for letting them down",
        utterance = "I'm sorry I let you down back there - I shouldn't have done that.",
        topic = "apology_betrayal",
        memories = { "abandoned_in_combat", "lie_caught", "betrayal" },
        keywords = { "abandoned", "left you", "lied", "betrayed", "ran off" },
    })

    SocialApology.RegisterOffense("vile_harassment", {
        severity = "severe",
        label = "Look, I crossed the line - I'm sorry.",
        utterance = "Look, what I said was sick and way out of line - I'm really sorry.",
        topic = "apology_vile_harassment",
        memories = { "social_vile_harassment", "vile_harassment", "social_hate_speech", "hate_speech" },
        keywords = {
            "crossed the line", "out of line", "sick", "disgusting", "horrible",
            "awful", "vile", "filth", "garbage", "apologize for saying",
            "shouldn't have said", "shouldnt have said", "way too far",
        },
    })

    SocialApology.RegisterOffense("profanity", {
        severity = "moderate",
        label = "Apologize for snapping at them",
        utterance = "Sorry about my mouth earlier - I shouldn't have snapped at you.",
        topic = "apology_profanity",
        memories = { "social_insult", "social_hostile_remark", "social_mock", "insult", "profanity" },
        keywords = { "my mouth", "snapped", "insulted", "cursing", "swearing", "what i said", "rude", "being a jerk", "yelling" },
    })

    SocialApology.RegisterOffense("time_waster", {
        severity = "moderate",
        label = "Apologize for wasting their time",
        utterance = "Sorry for wasting your time earlier.",
        topic = "apology_time_waster",
        memories = { "dt.player.time_waster", "rendezvous_wasted", "time_waster" },
        keywords = { "wasting your time", "wasted your time", "kept you waiting", "standing you up", "no show" },
    })

    SocialApology.RegisterOffense("ripoff", {
        severity = "moderate",
        label = "Apologize for the bad deal",
        utterance = "Sorry about shorting you on that deal earlier.",
        topic = "apology_ripoff",
        memories = { "ripoff", "fee_reneged" },
        keywords = { "ripping you off", "ripped you off", "shorted you", "bad deal", "cheated you", "fee" },
    })

    SocialApology.RegisterOffense("general", {
        severity = "mild",
        label = "Apologize",
        utterance = "Look, I'm sorry about earlier.",
        topic = "apology_general",
        memories = {},
        keywords = {},
    })
end
