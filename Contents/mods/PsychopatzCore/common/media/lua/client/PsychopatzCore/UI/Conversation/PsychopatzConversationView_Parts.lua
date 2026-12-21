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
    -- Defensive guard: single-NPC portrait must never inherit panoramic squad width.
    if not isSquad and view.width > 0 and (portrait.width / view.width) >= 0.60 then
        local def = Layout.defaults and Layout.defaults.portrait
            or { x = 0.08, y = 0.12, w = 0.24, h = 0.37 }
        portrait = {
            x = math.floor(def.x * view.width),
            y = math.floor(def.y * view.height),
            width = math.floor(def.w * view.width),
            height = math.floor(def.h * view.height),
        }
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
                onSelectMember = spec.onSelectSquadMember,
                onTalkMember = spec.onTalkSquadMember,
                onViewCharacter = spec.onViewSquadCharacter,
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
    -- Conversation definitions may opt out of the generic visual choice
    -- surface while retaining choicesPart as the session compatibility
    -- channel.  Squad scenes omit RESPONSE CHANNEL by default so TYPE TO TALK
    -- acts identically to Project Hoomans' headless "/" input.
    local hideChoices = (spec.choicePartVisible == false)
        or (isSquad and spec.choicePartVisible ~= true)
    if view.choicesPart and hideChoices then
        view.choicesPart:setVisible(false)
    end

    view.extensionParts = {}
    for _, definition in ipairs(spec.extensionParts or {}) do
        local partID = definition and definition.partID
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
end

return Internal
