-- Server-authoritative per-player actor knowledge and identity exchange.
-- Shared by ProjectHoomans and DynamicTrading (DTAbstract & DTLive).
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
if not RuntimeRole.HasServerAuthority() then return end

local Exchange = require "PsychopatzCore/Actors/PsychopatzActorIdentityExchange"
local ActorNames = require "PsychopatzCore/Actors/PsychopatzActorNames"

PsychopatzCore.ActorKnowledgeServer = PsychopatzCore.ActorKnowledgeServer or {}
local Server = PsychopatzCore.ActorKnowledgeServer
local Internal = {}

Server.COMMAND_REQUEST = "ActorKnowledgeRequest"
Server.COMMAND_SNAPSHOT = "ActorKnowledgeSnapshot"
Server.COMMAND_IDENTITY_CLAIM = "ActorIdentityClaimRequest"
Server.COMMAND_IDENTITY_RESULT = "ActorIdentityClaimResult"
Server.COMMAND_DISCLOSE = "ActorKnowledgeDiscloseRequest"
Server.COMMAND_DISCLOSE_RESULT = "ActorKnowledgeDisclosureResult"
Server.COMMAND_REFERRAL = "ActorKnowledgeReferralRequest"
Server.COMMAND_SOCIAL_INQUIRY = "ActorSocialInquiryRequest"
Server.COMMAND_SOCIAL_INQUIRY_RESULT = "ActorSocialInquiryResult"
Server.AuthorityHooks = Server.AuthorityHooks or {}
Server.FallbackActors = Server.FallbackActors or {}

do local _m = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeServer_Store"; _m(Server, Internal) end

local commandModule = Internal.commandModule
local sendToPlayer = Internal.sendToPlayer
local playerKeyFor = Internal.playerKeyFor
local resolveActor = Internal.resolveActor
local survivorWorldRegistry = Internal.survivorWorldRegistry

local function projectForPlayer(actor, playerKey)
    local actorID = tostring(actor.actorId or actor.id or "")
    local state = type(actor.knowledge) == "table" and actor.knowledge or nil
    local playerRec = state and type(state.byPlayer) == "table"
        and state.byPlayer[playerKey] or nil
    local facts = playerRec and type(playerRec.facts) == "table"
        and playerRec.facts or {}
    local nameFact = facts["identity.name"]
    local nickFact = facts["identity.nickname"]
    local fullFact = facts["identity.full_name"]
    local factionFact = facts["faction.identity"]
    local roleFact = facts["role.identity"]
    local nameKnown = (nameFact ~= nil) or (nickFact ~= nil) or (fullFact ~= nil)
    local knownName = (fullFact and tostring(fullFact.value))
        or (nameFact and tostring(nameFact.value))
        or (nickFact and tostring(nickFact.value))
        or nil
    local knownNickname = nickFact and tostring(nickFact.value) or nil
    local knownSurname = nil
    if fullFact and type(fullFact.value) == "string" then
        local _, sur = ActorNames.Split(fullFact.value)
        knownSurname = sur
    end
    local factionVal = factionFact and factionFact.value or nil
    local factionName = type(factionVal) == "table" and factionVal.factionName
        or (type(factionVal) == "string" and factionVal or nil)
    local factionID = type(factionVal) == "table" and factionVal.factionID or nil
    local factionGlyph = type(factionVal) == "table" and factionVal.glyph or nil
    local factionSymbolID = type(factionVal) == "table" and factionVal.symbolID or nil
    local factionArchetypeID = type(factionVal) == "table" and factionVal.archetypeID or nil
    local factionBanner = nil
    local factionColor = nil
    if factionID and factionID ~= "" then
        local swReg = survivorWorldRegistry()
        local factionRec = swReg and type(swReg.GetFaction) == "function"
            and swReg:GetFaction(tostring(factionID)) or nil
        if type(factionRec) == "table" then
            if type(factionRec.banner) == "table" then factionBanner = factionRec.banner end
            if type(factionRec.color) == "table" then factionColor = factionRec.color end
        end
    end
    local factionPresentation = nil
    if factionName and factionName ~= "" and factionID and factionID ~= "" then
        local okP, presMod = pcall(require, "PsychopatzCore/Actors/PsychopatzActorFactionPresentation")
        if okP and type(presMod) == "table" and type(presMod.Build) == "function" then
            local okB, built = pcall(presMod.Build, {
                factionID = factionID,
                factionName = factionName,
                factionArchetypeID = factionArchetypeID,
                factionBanner = factionBanner,
                presentation = {
                    glyph = factionGlyph,
                    symbolID = factionSymbolID,
                },
            })
            if okB and type(built) == "table" then factionPresentation = built end
        end
    end
    local roleVal = roleFact and roleFact.value or nil
    local knownRoleID = type(roleVal) == "table" and roleVal.roleID
        or (type(roleVal) == "string" and roleVal or nil)
    local knownRoleLabel = type(roleVal) == "table" and roleVal.roleLabel
        or (knownRoleID and Exchange.FormatRoleLabel(knownRoleID) or nil)
    if knownRoleID ~= nil then
        knownRoleID = string.lower(tostring(knownRoleID))
        if knownRoleID == "" then knownRoleID = nil end
    end
    if knownRoleLabel ~= nil and tostring(knownRoleLabel) == "" then
        knownRoleLabel = nil
    end
    local roleKnown = knownRoleID ~= nil
    local personalityHints = nil
    local referredBy = nil
    local socialQuirk = nil
    for fid, rec in pairs(facts) do
        if type(fid) == "string" and type(rec) == "table" then
            if string.sub(fid, 1, 12) == "personality." and rec.value ~= nil then
                personalityHints = personalityHints or {}
                personalityHints[string.sub(fid, 13)] = {
                    value = rec.value,
                    status = rec.status or "suspected",
                }
            elseif fid == "social.quirk" and rec.value ~= nil then
                socialQuirk = tostring(rec.value)
            elseif not referredBy and string.sub(fid, 1, 18) == "social.vouched_by." and rec.value ~= nil then
                referredBy = tostring(rec.value)
            end
            if not referredBy and type(rec.evidence) == "table" then
                for ei = 1, #rec.evidence do
                    local ev = rec.evidence[ei]
                    if type(ev) == "table" and ev.sourceType == "referral" and ev.sourceEntityKey then
                        referredBy = tostring(ev.sourceEntityKey)
                        break
                    end
                end
            end
        end
    end
    return {
        actorID = actorID,
        provider = actor.provider or "Core",
        state = nameKnown and "known" or "unknown",
        nameKnown = nameKnown,
        knownName = knownName,
        nicknameKnown = knownNickname ~= nil,
        knownNickname = knownNickname,
        surnameKnown = knownSurname ~= nil,
        knownSurname = knownSurname,
        factionKnown = factionName ~= nil and factionName ~= "",
        factionID = factionID,
        factionName = factionName,
        factionBanner = factionBanner,
        factionColor = factionColor,
        factionPresentation = factionPresentation,
        roleKnown = roleKnown,
        knownRoleID = knownRoleID,
        knownRoleLabel = knownRoleLabel,
        personalityHints = personalityHints,
        socialQuirk = socialQuirk,
        referredBy = referredBy,
        revision = playerRec and tonumber(playerRec.revision) or 0,
    }
end

Internal.projectForPlayer = projectForPlayer

do local _m = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeServer_Claim"; _m(Server, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeServer_Disclose"; _m(Server, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeServer_Sync"; _m(Server, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeServer_Inquiry"; _m(Server, Internal) end

function Server.RegisterAuthorityHook(providerID, hooks)
    providerID = tostring(providerID or "")
    if providerID == "" or type(hooks) ~= "table" then return false end
    Server.AuthorityHooks[providerID] = hooks
    return true
end

function Server.HandleKnowledgeRequest(player, args)
    args = type(args) == "table" and args or {}
    local playerKey = playerKeyFor(player)
    local actorID = tostring(args.actorID or "")
    if actorID ~= "" then
        local actor = resolveActor(actorID)
        if not actor then return false, "actor_not_found" end
        local snapshot = projectForPlayer(actor, playerKey)
        sendToPlayer(player, Server.COMMAND_SNAPSHOT, {
            actorID = actorID,
            knowledge = snapshot,
        })
        return true, snapshot
    end
    return false, "actor_required"
end

local function onClientCommand(module, command, player, args)
    if module ~= commandModule() then return end
    if command == Server.COMMAND_REQUEST then
        Server.HandleKnowledgeRequest(player, args)
    elseif command == Server.COMMAND_IDENTITY_CLAIM then
        Server.HandleIdentityClaim(player, args)
    elseif command == Server.COMMAND_DISCLOSE then
        Server.HandleDiscloseTopic(player, args)
    elseif command == Server.COMMAND_REFERRAL then
        Server.HandleReferral(player, args)
    elseif command == Server.COMMAND_SOCIAL_INQUIRY then
        Server.HandleSocialInquiry(player, args)
    end
end

if Events and Events.OnClientCommand and Events.OnClientCommand.Add
    and not Server._clientCommandHook
then
    Server._clientCommandHook = true
    Events.OnClientCommand.Add(onClientCommand)
end

return Server
