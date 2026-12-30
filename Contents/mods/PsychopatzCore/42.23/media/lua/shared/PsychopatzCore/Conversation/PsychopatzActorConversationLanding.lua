-- Provider-neutral actor conversation landing builder.
--
-- Core owns the landing mechanism: select the applicable semantic greeting,
-- collect capability-gated actions, and compose one stable set of native
-- conversation choices evaluated dynamically on every enterNode/refresh.
-- Adopters supply content and effects through callbacks in the build spec.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Landing = {}
PsychopatzCore.Conversation.ActorLanding = Landing

local Semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local Util = require "PsychopatzCore/Collections/PC_Util"
local SocialApology = require "PsychopatzCore/Actors/PsychopatzSocialApology"
local SocialConsequences = require "PsychopatzCore/Actors/PsychopatzSocialConsequences"
local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"

local function textForAction(action)
    if type(action) ~= "table" then return nil end
    if action.text ~= nil then return action.text end
    if action.textKey ~= nil then
        return {
            key = action.textKey,
            domain = action.textDomain,
            args = action.textArgs,
        }
    end
    return action.fallbackText or action.label or action.id
end

local function copyChoice(src)
    local out = {}
    for k, v in pairs(src) do
        out[k] = v
    end
    return out
end

local function greetingFor(spec, block, context)
    if type(spec.resolveGreeting) == "function" then
        local resolved = spec.resolveGreeting(block, context)
        if resolved ~= nil then return resolved end
    end

    if type(spec.npc) == "function" then
        return spec.npc(block, context)
    end
    if spec.npc ~= nil then return spec.npc end

    local node = block and block.nodes
        and block.nodes[block.entryNode or "opening"] or nil
    if type(node) == "table" then
        if node.npc ~= nil then return node.npc end
        if node.message ~= nil then return node.message end
        if node.textKey ~= nil then
            return {
                key = node.textKey,
                domain = node.textDomain,
                args = node.textArgs,
                text = node.fallback or node.text,
                fallback = node.fallback or node.text,
            }
        end
        if node.fallback ~= nil then return node.fallback end
        if node.text ~= nil then return node.text end
    end
    return spec.greetingFallback
end

local function appendStaticChoices(output, spec, context, landingID, channel)
    local authored = spec.choices
    if type(authored) == "function" then
        authored = authored(context, channel)
    end
    if type(authored) ~= "table" then return end

    for index = 1, #authored do
        local raw = authored[index]
        if type(raw) == "table" and Channel.MatchesWhen(raw.when, channel, context) then
            local choice = copyChoice(raw)
            if choice.next == nil and choice.close ~= true then
                choice.next = landingID
            end
            if choice.order == nil then choice.order = 100 + index end
            choice._landingIndex = #output + 1
            output[#output + 1] = choice
        end
    end
end

local function appendActionChoices(output, actions, spec, context, landingID, channel)
    for index = 1, #actions do
        local action = actions[index]
        if Channel.MatchesWhen(action.when, channel, context) then
            local choice
            if type(spec.actionChoice) == "function" then
                choice = spec.actionChoice(action, context)
            else
                choice = {
                    id = action.id,
                    text = textForAction(action),
                }
            end

            if type(choice) == "table" and Channel.MatchesWhen(choice.when, channel, context) then
                if choice.id == nil then choice.id = action.id end
                if choice.text == nil and choice.textKey == nil then
                    choice.text = textForAction(action)
                end
                if choice.next == nil and choice.close ~= true then
                    choice.next = landingID
                end
                if choice.order == nil then
                    choice.order = tonumber(action.order) or 50 + index
                end
                choice.sourceActionID = action.id
                choice.sourceAction = action
                choice._landingIndex = #output + 1
                output[#output + 1] = choice
            end
        end
    end
end

local function choiceOrder(left, right)
    local leftOrder = tonumber(left.order) or 100
    local rightOrder = tonumber(right.order) or 100
    if leftOrder ~= rightOrder then return leftOrder < rightOrder end
    if tostring(left.id) ~= tostring(right.id) then
        return tostring(left.id) < tostring(right.id)
    end
    return (left._landingIndex or 0) < (right._landingIndex or 0)
end

local function evaluateChoices(spec, actions, context, landingID, channel)
    local choices = {}
    appendActionChoices(choices, actions, spec, context, landingID, channel)
    appendStaticChoices(choices, spec, context, landingID, channel)
    Util.sort(choices, choiceOrder)
    for index = 1, #choices do
        choices[index]._landingIndex = nil
    end
    return choices
end

function Landing.Build(spec)
    spec = type(spec) == "table" and spec or {}
    local context = type(spec.context) == "table" and spec.context or {}
    local channel = Channel.Resolve(spec)
    Channel.ToDSLContext(channel, context)
    local landingID = tostring(spec.landingID or "landing")
    local category = tostring(spec.greetingCategory or "greeting")

    local block, blockReason = nil, nil
    if spec.useSemanticGreetingBlock ~= false then
        block, blockReason = Semantics.SelectDialogueBlock(
            category,
            context,
            spec.seed or context.actorID or context.npcID or landingID
        )
    end
    local actions = Semantics.CollectActions(context, {
        strictCapabilities = spec.strictCapabilities ~= false,
    })

    if type(spec.actionFilter) == "function" then
        local filtered = {}
        for index = 1, #actions do
            if spec.actionFilter(actions[index], context) == true then
                filtered[#filtered + 1] = actions[index]
            end
        end
        actions = filtered
    end

    local function dynamicChoices(liveContext, session)
        local evalCtx = type(liveContext) == "table" and liveContext or context
        local liveChannel = (session and session.host and session.host.channel)
            or (type(evalCtx.channel) == "table" and evalCtx.channel)
            or channel
        return evaluateChoices(spec, actions, evalCtx, landingID, liveChannel)
    end

    return {
        start = landingID,
        channel = channel,
        nodes = {
            [landingID] = {
                npc = greetingFor(spec, block, context),
                choices = dynamicChoices,
            },
        },
        actions = actions,
        greetingBlock = block,
        greetingReason = blockReason,
    }
end

-- Dynamic grievance-grounded [Apologize] landing choice.
-- Visible ONLY when an active, non-unforgivable grievance exists.
function Landing.BuildApologyChoice(spec)
    spec = type(spec) == "table" and spec or {}
    local grievance = SocialApology.ResolveTopGrievance(spec.actorSocial, spec.targetKey, spec.actor)
    if not grievance or grievance.hasGrievance ~= true or grievance.unforgivable == true then
        return nil
    end
    local actorID = tostring(spec.actorID or "")
    local landingID = tostring(spec.landingID or "landing")
    return {
        id = spec.id or "core_apologize",
        text = spec.text or grievance.label or "Apologize",
        order = tonumber(spec.order) or 25,
        next = landingID,
        apologyTopic = grievance.offenseID,
        topGrievance = grievance,
        onSelect = function(ctx, session)
            if type(spec.onSelect) == "function" then
                return spec.onSelect(grievance, ctx, session)
            end
            local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
            if socialClient and type(socialClient.SubmitSocialAct) == "function" and actorID ~= "" then
                return socialClient.SubmitSocialAct(actorID, "APOLOGIZE", {
                    sourceActorID = spec.sourceActorID,
                    mode = spec.mode or spec.medium or "in_person",
                    medium = spec.medium or spec.mode or "in_person",
                    signalQuality = spec.signalQuality,
                    actorRole = spec.actorRole,
                    apologyTopic = grievance.offenseID,
                    rawText = grievance.utterance,
                    fedUp = spec.fedUp == true,
                })
            end
            return false
        end,
    }
end

-- Capability-gated face-to-face [Offer a gift] / [Offer a peace offering] choice.
function Landing.BuildGiftChoice(spec)
    spec = type(spec) == "table" and spec or {}
    local approval = tonumber(spec.approval) or 0
    local fedUp = spec.fedUp == true
    local standing = SocialConsequences.ResolveStandingTier(approval, fedUp)
    local isPeace = spec.isPeaceOffering == true
        or fedUp
        or standing == "irritated"
        or standing == "cutoff"
        or standing == "enemy"
    return {
        id = spec.id or (isPeace and "core_peace_offering" or "core_offer_gift"),
        text = spec.text or (isPeace and "Offer a peace offering" or "Offer a gift"),
        order = tonumber(spec.order) or (isPeace and 20 or 65),
        next = tostring(spec.giftNodeID or "gift_offer"),
        when = { capability = "physicalGift" },
        isPeaceOffering = isPeace,
    }
end

-- Reusable face-to-face in-conversation gift_offer submenu node listing top 8-10
-- eligible bag items from ItemMatcher.ListEligible with exact itemID.
function Landing.BuildGiftOfferNode(spec)
    spec = type(spec) == "table" and spec or {}
    local landingID = tostring(spec.landingID or "landing")
    local maxItems = math.max(1, math.min(10, tonumber(spec.maxItems) or 9))

    return {
        npc = spec.prompt or function(ctx)
            local isPeace = (type(ctx) == "table" and (ctx.fedUp == true or ctx.isPeaceOffering == true))
                or spec.isPeaceOffering == true
            if isPeace then
                return "Alright - show me what you're offering."
            end
            return "What have you got?"
        end,
        choices = function(liveCtx, session)
            local evalCtx = type(liveCtx) == "table" and liveCtx or {}
            local liveChannel = (session and session.host and session.host.channel)
                or evalCtx.channel or spec.channel
            if liveChannel and not Channel.HasCapability(liveChannel, "physicalGift") then
                return {
                    { id = "gift_back_radio", text = "Never mind.", next = landingID, order = 999 },
                }
            end
            local player = evalCtx.player or spec.player
                or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0) or nil)
            local items = player and ItemMatcher.ListEligible(player, {
                limit = maxItems,
                filter = spec.itemFilter,
                bypassCache = true,
            }) or {}

            local actorID = tostring(evalCtx.actorID or spec.actorID or "")
            local isPeace = evalCtx.fedUp == true or evalCtx.isPeaceOffering == true or spec.isPeaceOffering == true
            local choices = {}

            for i = 1, #items do
                local g = items[i]
                local qtyTag = (g.quantity and g.quantity > 1) and (" (x" .. tostring(g.quantity) .. ")") or ""
                local warnTag = (g.isRotten or g.isTainted or g.isPoison or g.isBroken) and " [Poor]" or ""
                choices[#choices + 1] = {
                    id = "gift_item_" .. tostring(g.itemID or i),
                    text = tostring(g.displayName) .. qtyTag .. warnTag,
                    order = 10 + i,
                    next = landingID,
                    itemID = g.itemID,
                    fullType = g.fullType,
                    onSelect = function(ctx, sess)
                        if type(spec.onGiftSelect) == "function" then
                            return spec.onGiftSelect(g, ctx, sess)
                        end
                        local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
                        if socialClient and type(socialClient.SubmitGiftOffer) == "function" and actorID ~= "" then
                            return socialClient.SubmitGiftOffer(actorID, g.fullType, {
                                itemID = g.itemID,
                                sourceActorID = spec.sourceActorID,
                                mode = "in_person",
                                medium = "in_person",
                                isPeaceOffering = isPeace,
                                actorRole = evalCtx.actorRole or spec.actorRole,
                                fedUp = evalCtx.fedUp == true or spec.fedUp == true,
                            })
                        end
                        return false
                    end,
                }
            end

            if #choices == 0 then
                choices[#choices + 1] = {
                    id = "gift_empty",
                    text = "(You have nothing suitable to offer)",
                    disabled = true,
                    order = 10,
                    next = landingID,
                }
            end

            if type(spec.onOpenGiftBag) == "function" then
                choices[#choices + 1] = {
                    id = "gift_open_bag",
                    text = tostring(spec.openGiftBagLabel or "Open gift bag..."),
                    order = 900,
                    next = landingID,
                    onSelect = spec.onOpenGiftBag,
                }
            end

            choices[#choices + 1] = {
                id = "gift_cancel",
                text = "Never mind.",
                order = 999,
                next = landingID,
            }
            return choices
        end,
    }
end

return Landing
