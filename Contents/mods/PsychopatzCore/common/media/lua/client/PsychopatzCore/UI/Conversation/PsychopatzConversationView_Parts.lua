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

local function resolveSquadLayout(view)
    local vw = math.max(1, tonumber(view.width) or 1280)
    local vh = math.max(1, tonumber(view.height) or 720)
    return {
        portrait = {
            x = math.floor(vw * 0.06),
            y = math.floor(vh * 0.055),
            width = math.floor(vw * 0.88),
            height = math.floor(vh * 0.45),
        },
        history = {
            x = math.floor(vw * 0.06),
            y = math.floor(vh * 0.52),
            width = math.floor(vw * 0.43),
            height = math.floor(vh * 0.345),
        },
        choices = {
            x = math.floor(vw * 0.51),
            y = math.floor(vh * 0.52),
            width = math.floor(vw * 0.43),
            height = math.floor(vh * 0.345),
        },
        msgInput = {
            x = math.floor(vw * 0.24),
            y = math.floor(vh * 0.885),
            width = math.floor(vw * 0.52),
            height = math.floor(vh * 0.085),
        },
    }
end

function Internal.buildParts(view)
    local spec = view.spec
    local isSquad = spec and spec.sceneMode == "squad"
        and type(spec.squadMembers) == "table"
        and #spec.squadMembers > 0
    local squadLayout = isSquad and resolveSquadLayout(view) or nil
    local portrait = squadLayout and squadLayout.portrait or Layout.Resolve("portrait", view.width, view.height)
    local history = squadLayout and squadLayout.history or Layout.Resolve("history", view.width, view.height)
    local choices = squadLayout and squadLayout.choices or Layout.Resolve("choices", view.width, view.height)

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
            }
        ))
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
    -- Conversation definitions may opt out of the generic visual choice
    -- surface while retaining choicesPart as the session compatibility
    -- channel.  The choice renderer remains Core-owned; the definition owns
    -- the policy for choosing another presentation surface.
    if view.choicesPart and spec.choicePartVisible == false then
        view.choicesPart:setVisible(false)
    end

    view.extensionParts = {}
    for _, definition in ipairs(spec.extensionParts or {}) do
        local partID = definition and definition.partID
        local factory = definition and definition.factory
        if type(partID) == "string" and partID ~= ""
            and type(factory) == "function"
        then
            local bounds = (squadLayout and squadLayout[partID])
                or Layout.Resolve(partID, view.width, view.height)
            local part = factory(bounds, {
                owner = view,
                partID = partID,
                definition = definition,
                spec = spec,
            })
            if part then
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
