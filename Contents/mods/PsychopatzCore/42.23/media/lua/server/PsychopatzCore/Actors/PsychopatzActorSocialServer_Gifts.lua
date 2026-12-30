-- Server-side physical gift offer verification, pluggable gift handler dispatch, and fallback gift evaluation.
-- Loaded by PsychopatzActorSocialServer.lua; attaches gift registration & HandleGiftOffer to Server.

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
if not RuntimeRole.HasServerAuthority() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local SocialActRegistry = require "PsychopatzCore/ConvoEngine/Social/SocialActRegistry"
local SocialConsequences = require "PsychopatzCore/Actors/PsychopatzSocialConsequences"
local SocialApology = require "PsychopatzCore/Actors/PsychopatzSocialApology"
local GiftService = require "PsychopatzCore/Actors/PsychopatzActorGiftService"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ActorSocialServer = PsychopatzCore.ActorSocialServer or {}
local Server = PsychopatzCore.ActorSocialServer
local I = Server.Internal

local function compareGiftHandlers(a, b)
    local ha = Server.GiftHandlers[a]
    local hb = Server.GiftHandlers[b]
    local pa = ha and tonumber(ha.priority) or 50
    local pb = hb and tonumber(hb.priority) or 50
    if pa ~= pb then return pa > pb end
    return tostring(a) < tostring(b)
end

function Server.RegisterGiftHandler(id, spec)
    id = tostring(id or "")
    if id == "" or type(spec) ~= "table" or type(spec.execute) ~= "function" then
        return false, "invalid_gift_handler"
    end
    local existed = Server.GiftHandlers[id] ~= nil
    Server.GiftHandlers[id] = {
        id = id,
        priority = tonumber(spec.priority) or 50,
        matches = type(spec.matches) == "function" and spec.matches or nil,
        execute = spec.execute,
    }
    if not existed then
        Server.GiftHandlerOrder[#Server.GiftHandlerOrder + 1] = id
    end
    PC_Util.sort(Server.GiftHandlerOrder, compareGiftHandlers)
    return true, id
end

function Server.UnregisterGiftHandler(id)
    id = tostring(id or "")
    if id == "" or not Server.GiftHandlers[id] then return false end
    Server.GiftHandlers[id] = nil
    for i = #Server.GiftHandlerOrder, 1, -1 do
        if Server.GiftHandlerOrder[i] == id then
            table.remove(Server.GiftHandlerOrder, i)
        end
    end
    return true
end

local function findPhysicalItem(player, itemID, fullType)
    if not player or type(player.getInventory) ~= "function" then return nil, nil end
    local okInv, rootInv = pcall(player.getInventory, player)
    if not okInv or not rootInv then return nil, nil end
    local queue = { { c = rootInv, d = 0 } }
    local visited = {}
    local head = 1
    local fallbackItem, fallbackContainer = nil, nil
    while head <= #queue do
        local node = queue[head]
        head = head + 1
        local c = node.c
        if c and not visited[c] then
            visited[c] = true
            local okL, list = pcall(c.getItems, c)
            local size = (okL and list and type(list.size) == "function") and tonumber(list:size()) or 0
            for i = 0, size - 1 do
                local it = list:get(i)
                if it then
                    local okSub, subInv = pcall(it.getInventory, it)
                    if okSub and subInv and node.d < 4 then
                        queue[#queue + 1] = { c = subInv, d = node.d + 1 }
                    end
                    local id = type(it.getID) == "function" and it:getID() or nil
                    local ft = type(it.getFullType) == "function" and tostring(it:getFullType() or "") or ""
                    if itemID ~= nil and id ~= nil and tostring(id) == tostring(itemID) then
                        return it, c
                    end
                    if not fallbackItem and fullType ~= "" and ft == fullType then
                        fallbackItem = it
                        fallbackContainer = c
                    end
                end
            end
        end
    end
    return fallbackItem, fallbackContainer
end

local function isSpoiledOrJunkItem(item)
    if not item then return false end
    local function chk(m)
        if type(item[m]) ~= "function" then return nil end
        local ok, v = pcall(item[m], item)
        return ok and v or nil
    end
    if chk("isRotten") == true then return true end
    if chk("isTaintedWater") == true or chk("isTainted") == true then return true end
    if (tonumber(chk("getPoisonPower")) or 0) > 0 or chk("isPoison") == true then return true end
    local cond = tonumber(chk("getCondition"))
    local cmax = tonumber(chk("getConditionMax"))
    if chk("isBroken") == true or (cond ~= nil and cmax ~= nil and cmax > 0 and cond <= 0) then
        return true
    end
    return false
end

local function removePhysicalItem(container, item)
    if not container or not item then return false end
    if type(container.Remove) == "function" then
        pcall(container.Remove, container, item)
    elseif type(container.DoRemoveItem) == "function" then
        pcall(container.DoRemoveItem, container, item)
    end
    if type(sendRemoveItemFromContainer) == "function" then
        pcall(sendRemoveItemFromContainer, container, item)
    end
    return true
end

function Server.HandleGiftOffer(player, args)
    args = type(args) == "table" and args or {}
    local actorID = tostring(args.actorID or "")
    local itemType = tostring(args.itemType or "")
    local itemID = args.itemID
    if actorID == "" or (itemType == "" and itemID == nil) then
        return false, "invalid_gift_offer"
    end
    local act = SocialActRegistry.Get("GIFT")
    local channel = Channel.Resolve({
        mode = args.medium or args.mode or "in_person",
        signalQuality = args.signalQuality,
    })
    if not Channel.HasCapability(channel, "physicalGift") then
        local blockedText = I.selectReactionText(act, channel, { approval = 0, hostilityCount = 0 }, args, args.requestID)
        I.sendResult(player, Server.COMMAND_GIFT_RESULT, {
            requestID = args.requestID,
            actorID = actorID,
            sourceActorID = args.sourceActorID,
            itemType = itemType,
            itemID = itemID,
            accepted = false,
            reconciled = false,
            reason = "physical_gift_unavailable",
            responseText = blockedText,
        })
        return false, "physical_gift_unavailable"
    end

    local nowHours = I.worldAgeHours()
    local targetKey, fallbackKeys = I.playerKeyFor(player)
    local actorTbl = I.resolveActorTable(actorID)
    local socialTbl = I.resolveSocialTable(actorID)

    local isUnforgivable = SocialApology.IsUnforgivable(socialTbl, targetKey, actorTbl)
    if isUnforgivable then
        local rejectText = I.selectReactionText(act, channel, { approval = -50, hostilityCount = 3 }, args, args.requestID, nil, {
            topic = "gift_unforgivable",
            fedUp = true,
        })
        I.sendResult(player, Server.COMMAND_GIFT_RESULT, {
            requestID = args.requestID,
            actorID = actorID,
            sourceActorID = args.sourceActorID,
            itemType = itemType,
            itemID = itemID,
            accepted = false,
            reconciled = false,
            reason = "unforgivable_kin_harm",
            responseText = rejectText,
        })
        return false, "unforgivable_kin_harm"
    end

    local handlerCtx = {
        channel = channel,
        targetKey = targetKey,
        fallbackKeys = fallbackKeys,
        worldAgeHours = nowHours,
        actor = actorTbl,
        social = socialTbl,
        isPeaceOffering = args.isPeaceOffering == true,
        apologyTopic = args.apologyTopic,
        itemID = itemID,
        itemType = itemType,
    }
    for i = 1, #Server.GiftHandlerOrder do
        local hid = Server.GiftHandlerOrder[i]
        local h = Server.GiftHandlers[hid]
        if h and (not h.matches or h.matches(actorID, player, args, handlerCtx) == true) then
            local okExec, hOk, hRes = pcall(h.execute, actorID, player, args, handlerCtx)
            if okExec and type(hRes) == "table" then
                local payload = {
                    requestID = args.requestID,
                    actorID = actorID,
                    sourceActorID = args.sourceActorID,
                    actID = "GIFT",
                    itemType = hRes.itemType or itemType,
                    itemID = hRes.itemID ~= nil and hRes.itemID or itemID,
                    disposition = hRes.disposition or "neutral",
                    accepted = hOk == true and hRes.accepted ~= false,
                    status = hRes.status or (hOk and "applied" or "rejected"),
                    reason = hRes.reason,
                    approval = hRes.approval,
                    respect = hRes.respect,
                    familiarity = hRes.familiarity,
                    state = hRes.state,
                    hostilityCount = hRes.hostilityCount,
                    fedUp = hRes.fedUp == true,
                    annoyed = hRes.annoyed == true,
                    reconciled = hRes.reconciled == true,
                    feeling = hRes.feeling,
                    feelingFamily = hRes.feelingFamily,
                    feelingIntensity = hRes.feelingIntensity,
                    secondaryFeeling = hRes.secondaryFeeling,
                    responseText = hRes.responseText,
                }
                if hRes.emitted ~= true and payload.accepted then
                    SocialActRegistry.EmitApplied({
                        requestID = args.requestID,
                        actorID = actorID,
                        sourceActorID = args.sourceActorID,
                        player = player,
                        targetKey = targetKey,
                        actID = "GIFT",
                        itemType = payload.itemType,
                        itemID = payload.itemID,
                        disposition = payload.disposition,
                        channel = channel,
                        approval = payload.approval,
                        respect = payload.respect,
                        familiarity = payload.familiarity,
                        state = payload.state,
                        hostilityCount = payload.hostilityCount,
                        fedUp = payload.fedUp,
                        reconciled = payload.reconciled,
                        isPeaceOffering = args.isPeaceOffering == true,
                    })
                end
                I.sendResult(player, Server.COMMAND_GIFT_RESULT, payload)
                return payload.accepted, payload
            elseif okExec and hOk == false then
                I.sendResult(player, Server.COMMAND_GIFT_RESULT, {
                    requestID = args.requestID,
                    actorID = actorID,
                    sourceActorID = args.sourceActorID,
                    itemType = itemType,
                    itemID = itemID,
                    accepted = false,
                    reconciled = false,
                    reason = tostring(hRes or "gift_rejected"),
                })
                return false, tostring(hRes or "gift_rejected")
            end
        end
    end

    local matchedItem, matchedContainer = findPhysicalItem(player, itemID, itemType)
    if matchedItem and itemType == "" and type(matchedItem.getFullType) == "function" then
        itemType = tostring(matchedItem:getFullType() or "")
    end

    local relBefore = (type(socialTbl) == "table" and type(socialTbl.relationships) == "table")
        and socialTbl.relationships[targetKey] or nil
    local approvalBefore = relBefore and (tonumber(relBefore.approval) or 0) or 0
    local cutoffThreshold = tonumber(SocialConsequences.CUTOFF) or -20
    local wasCutOff = (approvalBefore <= cutoffThreshold) or (args.fedUp == true)

    local isBackfire = isSpoiledOrJunkItem(matchedItem)
    local eval
    local dialogueTopic = nil
    if isBackfire then
        eval = {
            disposition = "backfire",
            approvalDelta = -8,
            respectDelta = -6,
            familiarityDelta = 0,
            moraleDelta = -3,
        }
        dialogueTopic = "gift_spoiled_backfire"
    else
        eval = GiftService.EvaluateDisposition(itemType, args.actorProfile)
        if args.isPeaceOffering == true and (eval.approvalDelta or 0) > 0 then
            eval.approvalDelta = math.floor(eval.approvalDelta * 1.25 + 0.5)
        end
        if matchedItem and matchedContainer then
            removePhysicalItem(matchedContainer, matchedItem)
        end
    end

    local ok, status, res = I.resolveAndMutate(actorID, targetKey, {
        eventID = args.requestID,
        worldAgeHours = nowHours,
        memoryType = isBackfire and "social_gift_backfire" or "social_gift",
        approvalDelta = eval.approvalDelta,
        respectDelta = eval.respectDelta,
        familiarityDelta = eval.familiarityDelta,
        moraleDelta = eval.moraleDelta,
        resetsHostility = (not isBackfire) and (eval.approvalDelta or 0) > 0,
        cooldownHours = isBackfire and 0 or act.cooldownHours,
        saturationMax = act.saturationMax,
    })
    if not ok then return false, status end

    local reconciled = (not isBackfire) and wasCutOff and (tonumber(res.approval) or 0) > cutoffThreshold
    if reconciled then
        res.hostilityCount = 0
        local postSocial = I.resolveSocialTable(actorID)
        local postRel = postSocial and postSocial.relationships and postSocial.relationships[targetKey] or nil
        if type(postRel) == "table" then postRel.hostilityCount = 0 end
    end
    local isFedUp = (not reconciled) and ((tonumber(res.approval) or 0) <= cutoffThreshold or (isBackfire and wasCutOff))

    Feeling.RecordStimulus(actorTbl, targetKey, {
        actID = "GIFT",
        worldAgeHours = nowHours,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        state = res.state,
        hostilityCount = res.hostilityCount,
        fedUp = isFedUp,
    })
    local resolvedFeeling = Feeling.Resolve(actorTbl, {
        actorID = actorID,
        targetKey = targetKey,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        relationshipState = res.state,
        hostilityCount = res.hostilityCount,
        fedUp = isFedUp,
        worldAgeHours = nowHours,
    }, { worldAgeHours = nowHours })

    local replyText = I.selectReactionText(act, channel, res, args, tostring(args.requestID or itemType), resolvedFeeling, {
        topic = dialogueTopic,
        fedUp = isFedUp,
    })
    local event = {
        requestID = args.requestID,
        actorID = actorID,
        sourceActorID = args.sourceActorID,
        player = player,
        targetKey = targetKey,
        actID = "GIFT",
        itemType = itemType,
        itemID = itemID,
        disposition = eval.disposition,
        channel = channel,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        state = res.state,
        hostilityCount = res.hostilityCount,
        appliedDelta = res.appliedDelta,
        fedUp = isFedUp,
        reconciled = reconciled,
        isPeaceOffering = args.isPeaceOffering == true,
        feeling = resolvedFeeling and resolvedFeeling.feeling or "calm",
        feelingFamily = resolvedFeeling and resolvedFeeling.feelingFamily or "baseline",
        feelingIntensity = resolvedFeeling and resolvedFeeling.feelingIntensity or "mild",
        secondaryFeeling = resolvedFeeling and resolvedFeeling.secondaryFeeling or nil,
    }
    SocialActRegistry.EmitApplied(event)

    local snap = I.buildSnapshotFor(actorID, targetKey, fallbackKeys)
    I.sendResult(player, Server.COMMAND_GIFT_RESULT, {
        requestID = args.requestID,
        actorID = actorID,
        sourceActorID = args.sourceActorID,
        actID = "GIFT",
        itemType = itemType,
        itemID = itemID,
        disposition = eval.disposition,
        accepted = not isBackfire,
        status = isBackfire and "backfire" or status,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        state = res.state,
        bond = snap and snap.bond or nil,
        topAnchorType = snap and snap.topAnchorType or nil,
        topAnchorTarget = snap and snap.topAnchorTarget or nil,
        memories = snap and snap.memories or nil,
        socialCircle = snap and snap.socialCircle or nil,
        revision = snap and snap.revision or res.revision,
        hostilityCount = res.hostilityCount,
        fedUp = isFedUp,
        reconciled = reconciled,
        feeling = event.feeling,
        feelingFamily = event.feelingFamily,
        feelingIntensity = event.feelingIntensity,
        secondaryFeeling = event.secondaryFeeling,
        responseText = replyText,
    })
    return not isBackfire, event
end

return Server
