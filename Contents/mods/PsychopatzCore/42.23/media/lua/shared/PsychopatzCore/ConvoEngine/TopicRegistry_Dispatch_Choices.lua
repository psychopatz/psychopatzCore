-- Choice building and diagnostics slice for TopicRegistry_Dispatch (E7A Boy-Scout <= 170 LOC).
-- Memoized optional requires (negative-caching false); Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local ChoicesSlice = {}

local function compareByOrderThenId(a, b)
    if (a.order or 50) ~= (b.order or 50) then return (a.order or 50) < (b.order or 50) end
    return tostring(a.id) < tostring(b.id)
end

function ChoicesSlice.attach(TopicRegistry, deps)
    local evaluateTopicAccess = deps.evaluateTopicAccess
    local getFoundation = deps.getFoundation
    local getRepeatHistory = deps.getRepeatHistory
    local repeatSubjectID = deps.repeatSubjectID

    local function compareByBandOrderThenId(a, b)
        local bands = TopicRegistry.BAND_ORDER or {}
        local ba = bands[a.band] or 25
        local bb = bands[b.band] or 25
        if ba ~= bb then return ba < bb end
        return compareByOrderThenId(a, b)
    end

    function TopicRegistry.BuildChoices(owner, ctx, options)
        owner = tostring(owner or "")
        options = type(options) == "table" and options or {}
        local map = TopicRegistry.ByOwner[owner]
        if type(map) ~= "table" then return {} end

        local out = {}
        for _, record in pairs(map) do
            local c = record.choice
            if type(c) == "table" then
                local allowed = evaluateTopicAccess(record, ctx, options)
                if allowed and type(c.when) == "function" then
                    local okW, passed = pcall(c.when, ctx, options)
                    allowed = (okW and passed == true)
                end
                if allowed and record.knowledgeFacet then
                    local fnd = getFoundation()
                    if fnd and type(fnd.IsFacetKnown) == "function"
                        and fnd.IsFacetKnown(ctx, record.knowledgeFacet)
                    then
                        allowed = false
                    end
                end
                if allowed and record.choiceRepeat then
                    local rh = getRepeatHistory()
                    if rh and type(rh.Check) == "function"
                        and not rh.Check(repeatSubjectID(record), record.choiceRepeat, ctx)
                    then
                        allowed = false
                    end
                end
                if allowed or options.includeBlocked == true then
                    local row = {
                        id = c.id, text = c.text, label = c.label or c.text, utterance = c.utterance,
                        order = c.order, next = c.next, suppressNextPrompt = c.suppressNextPrompt,
                        close = c.close, closeReason = c.closeReason, log = c.log, tooltip = c.tooltip,
                        enabled = c.enabled, variant = c.variant, semantic = c.semantic,
                        semanticRole = c.semanticRole, isFarewell = c.isFarewell, kind = c.kind,
                        storyID = record.storyID, topicID = record.id, owner = owner,
                        band = c.band or record.band, surface = c.surface or "root",
                        opensHub = c.opensHub or record.opensHub, parentHub = c.parentHub or record.parentHub,
                        repeatPolicy = record.choiceRepeat, knowledgeFacet = record.knowledgeFacet,
                        aliases = c.aliases or record.rawUtterances,
                    }
                    if type(c.action) == "function" then row.action = c.action end
                    if type(c.onHighlightChanged) == "function" then row.onHighlightChanged = c.onHighlightChanged end
                    if c.noDefaultResponse ~= true then
                        row.response = function(input)
                            local rawTxt = (type(input) == "string" and input ~= "")
                                and input or tostring(row.utterance or row.text or row.label or "")
                            local fakeIR = {
                                rawText = rawTxt,
                                intent = record.intent, speechAct = record.speechAct,
                                topic = record.topic, subject = record.subject,
                                factClass = record.factClass, provenance = { pattern = record.patternID },
                            }
                            local res = TopicRegistry.Dispatch(fakeIR, ctx, { owner = owner })
                            if type(res) == "table" then return res.text ~= nil and res or res.text end
                            return res
                        end
                    end
                    local includeRow = true
                    if type(c.resolve) == "function" then
                        local okR, dyn = pcall(c.resolve, ctx, options, record)
                        if not okR or dyn == false then includeRow = false
                        elseif type(dyn) == "table" then
                            for dk, dv in pairs(dyn) do row[dk] = dv end
                        end
                    end
                    if includeRow then out[#out + 1] = row end
                end
            end
        end

        PC_Util.sort(out, options.groupByBand == true and compareByBandOrderThenId or compareByOrderThenId)
        return out
    end

    function TopicRegistry.ExplainChoices(owner, ctx, options)
        owner = tostring(owner or "")
        options = type(options) == "table" and options or {}
        local map = TopicRegistry.ByOwner[owner]
        if type(map) ~= "table" then return {} end

        local report = {}
        for _, record in pairs(map) do
            local c = record.choice
            if type(c) == "table" then
                local allowed, reason = evaluateTopicAccess(record, ctx, options)
                if allowed and type(c.when) == "function" then
                    local okW, passed = pcall(c.when, ctx, options)
                    if not (okW and passed == true) then allowed, reason = false, "choice_when_blocked" end
                end
                if allowed and record.knowledgeFacet then
                    local fnd = getFoundation()
                    if fnd and type(fnd.IsFacetKnown) == "function" and fnd.IsFacetKnown(ctx, record.knowledgeFacet) then
                        allowed, reason = false, "facet_known:" .. tostring(record.knowledgeFacet)
                    end
                end
                if allowed and record.choiceRepeat then
                    local rh = getRepeatHistory()
                    if rh and type(rh.Check) == "function" then
                        local repOK, repReason = rh.Check(repeatSubjectID(record), record.choiceRepeat, ctx)
                        if not repOK then allowed, reason = false, "repeat_cooldown:" .. tostring(repReason or "blocked") end
                    end
                end
                if allowed and type(c.resolve) == "function" then
                    local okR, dyn = pcall(c.resolve, ctx, options, record)
                    if not okR or dyn == false then allowed, reason = false, "resolve_omitted" end
                end
                report[#report + 1] = {
                    id = c.id, topicID = record.id, band = c.band or record.band,
                    order = c.order or 50, visible = allowed == true,
                    reason = allowed and "visible" or tostring(reason or "blocked"),
                }
            end
        end
        PC_Util.sort(report, compareByOrderThenId)
        return report
    end
end

return ChoicesSlice
