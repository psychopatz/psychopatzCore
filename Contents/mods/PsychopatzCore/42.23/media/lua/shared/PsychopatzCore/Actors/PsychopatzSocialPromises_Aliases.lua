-- Cross-NPC Alias & Bluff Contradiction slice for PsychopatzSocialPromises (E7A <= 190 LOC).
-- Bounded to MAX_PLAYER_CLAIMS=8 per actor and MAX_ALIAS_CHECK_PEERS=4 direct peers.
-- Kahlua2-safe Lua 5.1; zero OnTick.

local Aliases = {}

function Aliases.attach(Promises, deps)
    local trim = deps.trim
    local normLower = deps.normLower
    local ensureExtensions = deps.ensureExtensions
    local normalizePlayerKey = deps.normalizePlayerKey
    local getSocialInquiry = deps.getSocialInquiry
    local getSocialConsequences = deps.getSocialConsequences
    local getPersonality = deps.getPersonality
    local pushPromisePADAndGist = deps.pushPromisePADAndGist

    function Promises.RecordPlayerClaim(actor, playerKey, claimedName, isBluff, nowHours)
        local exts = ensureExtensions(actor)
        if not exts then return false end
        local cleanName = trim(tostring(claimedName or ""))
        if cleanName == "" then return false end
        if #cleanName > 32 then cleanName = string.sub(cleanName, 1, 32) end

        local pKey = normalizePlayerKey(playerKey)
        exts.playerClaims = type(exts.playerClaims) == "table" and exts.playerClaims or {}
        local order = type(exts.playerClaimsOrder) == "table" and exts.playerClaimsOrder or {}
        exts.playerClaimsOrder = order

        if exts.playerClaims[pKey] == nil then
            while #order >= Promises.MAX_PLAYER_CLAIMS do
                local oldest = table.remove(order, 1)
                if oldest then exts.playerClaims[oldest] = nil end
            end
            order[#order + 1] = pKey
        end
        exts.playerClaims[pKey] = {
            name = cleanName, isBluff = isBluff == true, atHours = tonumber(nowHours) or 0,
        }
        return true
    end

    function Promises.GetPlayerClaim(actor, playerKey)
        if type(actor) ~= "table" then return nil end
        local exts = type(actor.social) == "table" and actor.social.extensions or nil
        local claims = type(exts) == "table" and exts.playerClaims or nil
        if type(claims) ~= "table" then return nil end
        local pKey = normalizePlayerKey(playerKey)
        return claims[pKey] or claims[string.gsub(pKey, "^player:", "")]
    end

    function Promises.CheckAliasContradiction(speakerActor, playerKey, newClaimedName, options, env)
        options = type(options) == "table" and options or {}
        local cleanNew = trim(tostring(newClaimedName or ""))
        if type(speakerActor) ~= "table" or cleanNew == "" then return nil end
        local newFirst = string.match(string.lower(cleanNew), "^(%S+)") or string.lower(cleanNew)

        local selfClaim = Promises.GetPlayerClaim(speakerActor, playerKey)
        if type(selfClaim) == "table" and selfClaim.name then
            local oldFirst = string.match(string.lower(selfClaim.name), "^(%S+)") or string.lower(selfClaim.name)
            if oldFirst ~= "" and oldFirst ~= newFirst then
                return {
                    contradicted = true, source = "self", peerName = nil,
                    previousName = selfClaim.name, newName = cleanNew,
                    line = "Hold on - earlier you told me your name was " .. selfClaim.name .. ". Which is it?",
                    choices = {
                        { id = "bluff.admit", label = "[Truth] Fair - I didn't know if I could trust you.", utterance = "Fair - I didn't know if I could trust you.", mode = "truth" },
                        { id = "bluff.double_down", label = "[Bluff] You must've misheard me.", utterance = "You must've misheard me.", mode = "bluff" },
                        { id = "bluff.intimidate", label = "[Intimidate] Doesn't matter what I told you.", utterance = "Doesn't matter what I told you.", mode = "intimidate" },
                    },
                }
            end
        end

        local Inquiry = getSocialInquiry()
        if not Inquiry or type(Inquiry.ResolvePeers) ~= "function" then return nil end
        local peerEnv = env
        if type(peerEnv) ~= "table" and type(options.roster) == "table" then
            peerEnv = { actorsByID = options.roster }
        end
        local peers = Inquiry.ResolvePeers(speakerActor, {
            roster = options.roster, maxPeers = Promises.MAX_ALIAS_CHECK_PEERS,
        }, peerEnv)

        for i = 1, math.min(#peers, Promises.MAX_ALIAS_CHECK_PEERS) do
            local p = peers[i]
            local peerClaim = type(p) == "table" and Promises.GetPlayerClaim(p.actor, playerKey) or nil
            if type(peerClaim) == "table" and peerClaim.name then
                local oldFirst = string.match(string.lower(peerClaim.name), "^(%S+)") or string.lower(peerClaim.name)
                if oldFirst ~= "" and oldFirst ~= newFirst then
                    return {
                        contradicted = true, source = "peer", peerActorID = p.actorID, peerName = p.name,
                        previousName = peerClaim.name, newName = cleanNew,
                        line = "Hold on - " .. tostring(p.name) .. " said your name was " .. peerClaim.name .. ". Which is it?",
                        choices = {
                            { id = "bluff.admit", label = "[Truth] Fair - I didn't know if I could trust you folks yet.", utterance = "Fair - I didn't know if I could trust you folks yet.", mode = "truth" },
                            { id = "bluff.double_down", label = "[Bluff] Must've misheard me over the noise.", utterance = "Must've misheard me over the noise.", mode = "bluff" },
                            { id = "bluff.intimidate", label = "[Intimidate] Doesn't matter what I told them.", utterance = "Doesn't matter what I told them.", mode = "intimidate" },
                        },
                    }
                end
            end
        end
        return nil
    end

    function Promises.ResolveContradiction(speakerActor, playerKey, mode, options, env)
        options = type(options) == "table" and options or {}
        local m = normLower(mode)
        local sc = getSocialConsequences()
        local persMod = getPersonality()
        local prof = persMod and persMod.Resolve(speakerActor) or nil
        local forg = (prof and prof.axes and tonumber(prof.axes.forgiveness)) or 50

        if m == "truth" then
            if options.realName then
                Promises.RecordPlayerClaim(speakerActor, playerKey, options.realName, false, options.nowHours)
            end
            local res = sc and sc.ApplyAndRipple(speakerActor, playerKey, "apology", options, env) or nil
            return {
                resolved = true, outcome = "forgiven",
                text = "Fair enough. Smart to stay careful out here - just shoot straight with me from now on.",
                consequence = res,
            }
        elseif m == "intimidate" then
            local res = sc and sc.ApplyAndRipple(speakerActor, playerKey, "threat", options, env) or nil
            return {
                resolved = true, outcome = "hostile",
                text = "Watch your mouth. Try pulling that stunt with my people again and we're done.",
                consequence = res,
            }
        else
            if forg >= 70 then
                return {
                    resolved = true, outcome = "bluff_passed",
                    text = "Alright, maybe they mixed it up. Doesn't matter - just keep things straight.",
                }
            end
            local res = sc and sc.ApplyAndRipple(speakerActor, playerKey, "lie_caught", options, env) or nil
            pushPromisePADAndGist(speakerActor, normalizePlayerKey(playerKey), "lie_caught", nil, options.nowHours)
            return {
                resolved = true, outcome = "bluff_caught",
                text = "Don't play me for a fool. Word travels fast around here when someone lies about their name.",
                consequence = res,
            }
        end
    end
end

return Aliases
