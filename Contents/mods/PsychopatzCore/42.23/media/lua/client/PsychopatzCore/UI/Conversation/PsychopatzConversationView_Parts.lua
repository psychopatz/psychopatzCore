local View = PsychopatzConversationView
local Internal = View.Internal
local Layout = Internal.Layout

local function initialisePart(view, part)
    if not part then return nil end
    part:initialise()
    part:instantiate()
    view:addChild(part)
    return part
end

function Internal.buildParts(view)
    local spec = view.spec
    local isSquad = spec and spec.sceneMode == "squad"
        and type(spec.squadMembers) == "table"
        and #spec.squadMembers > 0
    local prefix = isSquad and "squad_" or ""
    local portrait = Layout.Resolve(prefix .. "portrait", view.width, view.height)
    local history = Layout.Resolve(prefix .. "history", view.width, view.height)
    local choices = Layout.Resolve(prefix .. "choices", view.width, view.height)
    -- Defensive guard: single-NPC portrait/history/choices must never inherit
    -- overlapping squad coordinates when transitioning from caravan squad view.
    if not isSquad and view.width > 0 then
        local function defaultBounds(key)
            local def = Layout.defaults and Layout.defaults[key]
            if not def then return nil end
            return {
                x = math.floor(def.x * view.width),
                y = math.floor(def.y * view.height),
                width = math.floor(def.w * view.width),
                height = math.floor(def.h * view.height),
            }
        end
        if (portrait.width / view.width) >= 0.60 then
            portrait = defaultBounds("portrait") or portrait
        end
        local overlapsPortraitLeft = (history.x < (portrait.x + portrait.width - 10))
            and (history.y > portrait.y + portrait.height * 0.6)
        if overlapsPortraitLeft then
            history = defaultBounds("history") or history
        end
    end

    if isSquad then
        if type(PsychopatzConversationSquadStage) ~= "table" then
            pcall(require, "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationSquadStage")
        end
        view.squadStage = initialisePart(view, PsychopatzConversationSquadStage:new(
            portrait.x, portrait.y, portrait.width, portrait.height,
            {
                owner = view,
                members = spec.squadMembers,
                activeActorID = spec.npcID,
                backgroundID = spec.backgroundID or "auto",
                title = { fallback = tostring(spec.sceneTitle or "ENCOUNTER") },
                factionKnown = spec.factionKnown,
                factionName = spec.factionName,
                factionPresentation = spec.factionPresentation,
                factionBanner = spec.factionBanner,
                factionColor = spec.factionColor,
                onSelectMember = spec.onSelectSquadMember,
                onTalkMember = spec.onTalkSquadMember,
                onViewCharacter = spec.onViewSquadCharacter,
                travelState = spec.travelState,
                departureStage = spec.departureStage,
                returningFromMember = spec.returningFromMember,
                savedSlotPostures = spec.savedSlotPostures,
            }
        ))
        if view.squadStage then view.squadStage.layoutKey = "squad_portrait" end
        view.portraitPart = view.squadStage
    else
        view.portraitPart = initialisePart(view, PsychopatzConversationPortrait:new(
            portrait.x, portrait.y, portrait.width, portrait.height,
            {
                owner = view,
                character = spec.character,
                portraitSpec = spec.portrait,
                backgroundID = spec.backgroundID,
                screenVariant = Internal.screenVariantFor(spec),
                factionKnown = spec.factionKnown,
                factionName = spec.factionName,
                factionPresentation = spec.factionPresentation,
                factionBanner = spec.factionBanner,
                factionColor = spec.factionColor,
                editLabel = {
                    key = "UI_PsychopatzConversation_Portrait",
                    fallback = "Portrait",
                },
            }
        ))
    end
    view.historyPart = initialisePart(view, PsychopatzConversationChat:new(
        history.x, history.y, history.width, history.height,
        {
            owner = view,
            editLabel = {
                key = "UI_PsychopatzConversation_History",
                fallback = "Conversation history",
            },
        }
    ))
    if isSquad and view.historyPart then
        view.historyPart.layoutKey = "squad_history"
        if view.squadStage then view.squadStage.historyPart = view.historyPart end
    end
    view.choicesPart = initialisePart(view, PsychopatzConversationChoices:new(
        choices.x, choices.y, choices.width, choices.height,
        {
            owner = view,
            editLabel = {
                key = "UI_PsychopatzConversation_Choices",
                fallback = "Choices",
            },
        }
    ))
    if isSquad and view.choicesPart then view.choicesPart.layoutKey = "squad_choices" end
    -- Conversation definitions may explicitly opt out of the visual choice
    -- surface via `choicePartVisible = false`. Both single-NPC and squad modes
    -- keep the organized 2-column CONVERSATION LOG + RESPONSE CHANNEL layout by default.
    if view.choicesPart and spec.choicePartVisible == false then
        view.choicesPart:setVisible(false)
    end

    view.extensionParts = {}
    local hasRelationshipPart = false
    for _, definition in ipairs(spec.extensionParts or {}) do
        local partID = definition and definition.partID
        if partID == "relationship" then hasRelationshipPart = true end
        local factory = definition and definition.factory
        if type(partID) == "string" and partID ~= ""
            and type(factory) == "function"
        then
            local layoutKey = isSquad and ("squad_" .. partID) or partID
            local bounds = Layout.Resolve(layoutKey, view.width, view.height)
            local part = factory(bounds, {
                owner = view,
                partID = partID,
                definition = definition,
                spec = spec,
            })
            if part then
                if isSquad then part.layoutKey = layoutKey end
                part:initialise()
                part:instantiate()
                part:setVisible(definition.visible ~= false)
                view:addChild(part)
                view.extensionParts[partID] = part
            end
        end
    end
    -- Mount Core's 2D Relationship Grid below the portrait in single-NPC mode
    -- whenever no adopter (like ProjectHoomans) provides its own richer graph.
    if (not isSquad) and (not hasRelationshipPart) then
        if type(PsychopatzConversationRelationshipPanel) ~= "table" then
            pcall(require, "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationRelationshipPanel")
        end
        if type(PsychopatzConversationRelationshipPanel) == "table" then
            local relBounds = Layout.Resolve("relationship", view.width, view.height)
            local relPart = initialisePart(view, PsychopatzConversationRelationshipPanel:new(
                relBounds.x, relBounds.y, relBounds.width, relBounds.height,
                {
                    owner = view,
                    relationship = spec.context and spec.context.relationship or nil,
                    editLabel = {
                        key = "UI_PsychopatzConversation_Panel_CurrentRelationEdit",
                        fallback = "Current relation",
                    },
                }
            ))
            if relPart then
                view.extensionParts["relationship"] = relPart
                view.relationshipPart = relPart
            end
        end
    end
end

return Internal
