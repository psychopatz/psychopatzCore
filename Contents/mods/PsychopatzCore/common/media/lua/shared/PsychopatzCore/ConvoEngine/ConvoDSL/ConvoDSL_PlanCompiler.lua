-- ConvoEngine: hand-written
-- Compiles .convo `block` and `exchange` declarations natively into ConvoEngine
-- CONVO_PLANS, CONVO_RESPONSE_TEMPLATES, and CONVO_REPLY_INDEX with zero JSON
-- blobs and zero legacy Dialogue/*.lua tables.
-- Kahlua2 / Lua 5.1 safe (never calls global `next`).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Compiler = PsychopatzCore.ConvoEngine.ConvoDSLPlanCompiler or {}
PsychopatzCore.ConvoEngine.ConvoDSLPlanCompiler = Compiler

local function trim(s)
    return string.match(tostring(s or ""), "^%s*(.-)%s*$") or ""
end

local function hasAnyKey(t)
    if type(t) ~= "table" then return false end
    for _ in pairs(t) do return true end
    return false
end

local function splitPipe(str)
    if type(str) ~= "string" or str == "" then return nil end
    local out = {}
    for part in string.gmatch(str, "[^|]+") do
        local p = trim(part)
        if p ~= "" then out[#out + 1] = p end
    end
    return #out > 0 and out or nil
end

local function parseScalar(val)
    val = trim(val)
    if val == "true" then return true end
    if val == "false" then return false end
    local n = tonumber(val)
    if n ~= nil and tostring(n) == val then return n end
    if string.find(val, "^[%-]?%d+%.%d+$") or string.find(val, "^[%-]?%d+$") then
        return tonumber(val)
    end
    return val
end

-- Parses a single atomic condition like:
--   relationship.speakerToAddressee.state=Acquaintance
--   relationship.speakerToAddressee.approval>=1
--   world.time.hour>=21|world.time.hour<5
--   npcState.activeBehavior in hostile|combat|dead
local function parseAtomicCond(expr)
    expr = trim(expr)
    if expr == "" then return nil end
    if string.find(expr, "||", 1, true) then
        local anyList = {}
        local pos = 1
        while true do
            local sep = string.find(expr, "||", pos, true)
            local part = sep and string.sub(expr, pos, sep - 1) or string.sub(expr, pos)
            local sub = parseAtomicCond(part)
            if sub then anyList[#anyList + 1] = sub end
            if not sep then break end
            pos = sep + 2
        end
        return { any = anyList }
    end
    local pathIn, valsIn = string.match(expr, "^([%w_%.]+)%s+in%s+(.+)$")
    if pathIn and valsIn then
        return { path = pathIn, op = "in", values = splitPipe(valsIn) or {} }
    end
    local pathNotIn, valsNotIn = string.match(expr, "^([%w_%.]+)%s+not_in%s+(.+)$")
    if pathNotIn and valsNotIn then
        return { path = pathNotIn, op = "not_in", values = splitPipe(valsNotIn) or {} }
    end
    local p, opSym, v = string.match(expr, "^([%w_%.]+)%s*([>=<!]+)%s*(.+)$")
    if p and opSym and v then
        local opMap = {
            ["="] = "eq", ["=="] = "eq", ["!="] = "neq",
            [">="] = "gte", ["<="] = "lte", [">"] = "gt", ["<"] = "lt",
        }
        return { path = p, op = opMap[opSym] or "eq", value = parseScalar(v) }
    end
    return nil
end

-- Parses a comma-separated condition list:
--   relationship.speakerToAddressee.state=Acquaintance, world.time.hour>=5, world.time.hour<6.5
function Compiler.ParseWhenExpr(raw)
    raw = trim(raw)
    if string.sub(raw, 1, 1) == "[" and string.sub(raw, -1) == "]" then
        raw = trim(string.sub(raw, 2, -2))
    end
    if raw == "" then return nil end
    local parts = {}
    for item in string.gmatch(raw, "[^,]+") do
        local cond = parseAtomicCond(item)
        if cond then parts[#parts + 1] = cond end
    end
    if #parts == 0 then return nil end
    if #parts == 1 and parts[1].any == nil then return parts[1] end
    return { all = parts }
end

local function buildSayBlock(sayList, textRole)
    if type(sayList) ~= "table" or #sayList == 0 then return nil end
    local variants = {}
    local shorthand = true
    for i = 1, #sayList do
        local s = sayList[i]
        local vid = tostring(s.variantID or "neutral")
        if (vid ~= "default" and vid ~= "neutral") or #sayList > 1 then
            shorthand = false
        end
        local v = {
            id = vid,
            fallback = tostring(s.text or ""),
            textRole = textRole or "spoken_action",
        }
        if s.key and s.key ~= "" then v.templateID = s.key end
        if s.count and tonumber(s.count) then v.variantCount = tonumber(s.count) end
        if s.when then v.when = s.when end
        if s.textKey then v.metadata = { textKey = s.textKey } end
        variants[#variants + 1] = v
    end
    return {
        keyOrder = { "1" },
        mode = shorthand and "single" or "keyed",
        textRole = textRole or "spoken_action",
        realizations = {
            ["1"] = {
                key = "1",
                shorthand = shorthand,
                variants = variants,
            },
        },
    }
end

local function compilePlanRecord(decl, ownerDefault)
    local id = tostring(decl.id or "")
    local attrs = decl.attrs or {}
    local owner = tostring(attrs.owner or ownerDefault or "ProjectHoomans")
    local meta = {}
    if attrs.block_id then meta.runtimeBlockID = attrs.block_id end
    if attrs.category then meta.category = attrs.category end
    if attrs.audience then meta.audience = attrs.audience end
    if attrs.audiences then meta.audiences = splitPipe(attrs.audiences) end
    if attrs.priority then meta.priority = tonumber(attrs.priority) end
    if attrs.weight then meta.weight = tonumber(attrs.weight) end
    if attrs.portrait then meta.portraitAnimation = attrs.portrait end
    if attrs.act then meta.responseAct = attrs.act end
    if attrs.target then meta.textTarget = attrs.target end
    if attrs.domain then meta.textDomain = attrs.domain end
    if attrs.text_key then meta.textKey = attrs.text_key end

    local plan = {
        id = id,
        kind = "dialogue",
        owner = owner,
        domain = attrs.domain_id or "dialogue",
        domainPath = attrs.domain_id or "dialogue",
        namespace = attrs.ns or string.match(id, "^(.+)%.[^%.]+$") or id,
        payload = {
            metadata = meta,
        },
        slots = {},
    }

    if decl.whenExpr then
        local parsedWhen = Compiler.ParseWhenExpr(decl.whenExpr)
        if parsedWhen then
            plan.when = parsedWhen.all and parsedWhen or { all = { parsedWhen } }
        end
    end

    if type(decl.textRows) == "table" and #decl.textRows > 0 then
        meta.textRows = {}
        for i = 1, #decl.textRows do
            meta.textRows[i] = { key = decl.textRows[i].key, fallback = decl.textRows[i].text }
        end
    end

    if type(decl.slots) == "table" and #decl.slots > 0 then
        local slotsMap = {}
        for i = 1, #decl.slots do
            local sl = decl.slots[i]
            local sa = sl.attrs or {}
            local slotDef = {
                type = sa.type or "fact",
                required = sa.required == "true",
                multiple = sa.multiple == "true",
                public = sa.public ~= "false",
                limit = sa.limit and tonumber(sa.limit) or nil,
                suggest = sa.suggest,
            }
            if sa.suggest then
                slotDef.source = {
                    kind = "provider",
                    provider = sa.suggest,
                    limit = slotDef.limit or 4,
                    required = slotDef.required,
                }
            end
            slotsMap[sl.name] = slotDef
        end
        plan.slots = slotsMap
        plan.exchangeFamily = plan.exchangeFamily or { familyID = id }
        plan.exchangeFamily.slots = slotsMap
    end

    if decl.invokeAttrs and hasAnyKey(decl.invokeAttrs) then
        local inv = {}
        local ia = decl.invokeAttrs
        if ia.intent then inv.intent = ia.intent end
        if ia.act or ia.speechAct then inv.speechAct = ia.act or ia.speechAct end
        if ia.action then inv.action = ia.action end
        if ia.subject then inv.subject = ia.subject end
        if ia.topic then inv.topic = ia.topic end
        if ia.pattern or ia.patternID then inv.patternID = ia.pattern or ia.patternID end
        plan.payload.invoke = inv
        plan.exchangeFamily = plan.exchangeFamily or { familyID = id }
        plan.exchangeFamily.invoke = inv
    end

    if decl.executeAttrs and hasAnyKey(decl.executeAttrs) then
        local ea = decl.executeAttrs
        local withMap = {}
        for k, v in pairs(ea) do
            if string.sub(k, 1, 5) == "with_" then
                withMap[string.sub(k, 6)] = v
            end
        end
        local exec = {
            mode = ea.mode or "request_response",
            use = ea.use,
            with = hasAnyKey(withMap) and withMap or nil,
        }
        plan.exchangeFamily = plan.exchangeFamily or { familyID = id }
        plan.exchangeFamily.execute = exec
        plan.payload.execute = exec
    end

    if decl.actionAttrs and hasAnyKey(decl.actionAttrs) then
        local aa = decl.actionAttrs
        local argsMap = {
            npcID = { type = "entity.actor", required = true },
        }
        for _, sl in ipairs(decl.slots or {}) do
            local sa = sl.attrs or {}
            local argName = (sl.name == "camp_site") and "target" or sl.name
            argsMap[argName] = {
                type = sa.type or "fact",
                required = sa.required == "true",
            }
        end
        local resMap = nil
        if type(decl.bindings) == "table" and #decl.bindings > 0 then
            resMap = {}
            for i = 1, #decl.bindings do
                local b = decl.bindings[i]
                local ba = b.attrs or {}
                resMap[b.name] = {
                    from = ba.from,
                    resolver = ba.resolver,
                    type = ba.type,
                }
            end
        end
        plan.payload.action = {
            id = aa.id,
            version = tonumber(aa.version) or 1,
            capability = aa.capability,
            handler = aa.handler,
            executionMode = aa.mode or "request_response",
            authority = {
                scope = aa.authority_scope or "companion_command",
                serverAuthoritative = aa.server_authoritative ~= "false",
            },
            arguments = argsMap,
            resultMapping = resMap,
            outcomes = splitPipe(aa.outcomes),
        }
    end

    if type(decl.bindings) == "table" and #decl.bindings > 0 then
        plan.exchangeFamily = plan.exchangeFamily or { familyID = id }
        plan.exchangeFamily.bindings = {}
        for i = 1, #decl.bindings do
            local b = decl.bindings[i]
            local ba = b.attrs or {}
            plan.exchangeFamily.bindings[b.name] = {
                from = ba.from,
                resolver = ba.resolver,
                type = ba.type,
            }
        end
    end

    if type(decl.recommends) == "table" and #decl.recommends > 0 then
        plan.exchangeFamily = plan.exchangeFamily or { familyID = id }
        plan.exchangeFamily.after = { recommend = decl.recommends }
        plan.payload.after = plan.exchangeFamily.after
    end

    if type(decl.policies) == "table" and #decl.policies > 0 then
        local pols = {}
        for i = 1, #decl.policies do
            local p = decl.policies[i]
            local pa = p.attrs or {}
            pols[i] = {
                id = p.id,
                outcome = pa.outcome or "actionable",
                admission = pa.admission or "dispatch",
                reason = pa.reason,
                replyOutcome = pa.reply,
                when = p.whenExpr and Compiler.ParseWhenExpr(p.whenExpr) or nil,
            }
        end
        plan.payload.statePolicy = pols
        plan.exchangeFamily = plan.exchangeFamily or { familyID = id }
        plan.exchangeFamily.statePolicy = pols
    end

    if type(decl.turns) == "table" and #decl.turns > 0 then
        plan.payload.response = { act = attrs.act or meta.responseAct, turns = {} }
        for tIdx = 1, #decl.turns do
            local t = decl.turns[tIdx]
            local tMeta = {}
            if t.attrs and t.attrs.key then tMeta.textKey = t.attrs.key end
            if t.attrs and t.attrs.portrait then tMeta.portraitAnimation = t.attrs.portrait end
            local offers = {}
            for oIdx = 1, #(t.offers or {}) do
                local o = t.offers[oIdx]
                local oa = o.attrs or {}
                local oMeta = {}
                if oa.choice_key then oMeta.choiceKey = oa.choice_key end
                if oa.response_key then oMeta.responseKey = oa.response_key end
                if oa.next then oMeta.next = oa.next end
                if oa.close == "true" then oMeta.close = true end
                if o.reply and o.reply ~= "" then oMeta.responseTextFallback = o.reply end
                if type(o.effects) == "table" and #o.effects > 0 then
                    oMeta.effects = o.effects
                end
                local frame = {
                    intent = oa.intent or "QUESTION",
                    speechAct = oa.act or oa.intent or "QUESTION",
                }
                if oa.subject then frame.subject = oa.subject end
                if oa.topic then frame.topic = oa.topic end
                if oa.action then frame.action = oa.action end
                local parsedWhen = o.whenExpr and Compiler.ParseWhenExpr(o.whenExpr) or nil
                offers[oIdx] = {
                    id = o.id,
                    consumers = splitPipe(oa.consumers) or { "participant" },
                    frame = frame,
                    labelFallback = o.label or o.say or "",
                    utteranceFallback = o.say or o.label or "",
                    metadata = oMeta,
                    when = parsedWhen and (parsedWhen.all and parsedWhen or { all = { parsedWhen } }) or nil,
                }
            end
            if type(t.variants) == "table" and #t.variants > 0 then
                plan.payload.response.variants = t.variants
            end
            plan.payload.response.turns[tIdx] = {
                id = t.id,
                fallback = t.text,
                variants = t.variants,
                metadata = tMeta,
                offers = offers,
            }
        end
    end

    if type(decl.says) == "table" and #decl.says > 0 then
        local sayBlock = buildSayBlock(decl.says, "spoken_action")
        if decl.kind == "exchange" or decl.affordance or hasAnyKey(decl.replies) or not meta.runtimeBlockID then
            plan.exchangeFamily = plan.exchangeFamily or { familyID = id }
            plan.exchangeFamily.familyID = plan.exchangeFamily.familyID or id
            plan.exchangeFamily.initiatingSay = sayBlock
        end
        plan.payload.say = sayBlock
        local firstSay = decl.says[1]
        if firstSay and not plan.responsePlan then
            plan.responsePlan = {
                kind = "dialogue_act_plan",
                responsePlanID = id,
                schemaVersion = 1,
                dialogueAct = attrs.act or meta.responseAct,
                turns = {
                    {
                        id = "say_1",
                        continuation = "end",
                        offers = {},
                        segments = {
                            {
                                kind = "translation",
                                templateID = firstSay.key or ("convo." .. id .. ".say.1." .. tostring(firstSay.variantID or "neutral")),
                                fallback = firstSay.text,
                                args = {},
                            },
                        },
                    },
                },
            }
        end
    end

    if decl.affordance then
        local af = decl.affordance
        local afa = af.attrs or {}
        plan.exchangeFamily = plan.exchangeFamily or { familyID = id }
        local aff = {
            labelFallback = af.label,
            labelKey = afa.key,
            consumers = splitPipe(afa.consumers) or { "participant" },
            groups = splitPipe(afa.groups) or {},
            textRole = "button_label",
        }
        if afa.action or afa.subject or afa.topic then
            aff.metadata = {}
            if afa.action then aff.metadata.action = afa.action end
            if afa.subject then aff.metadata.subject = afa.subject end
            if afa.topic then aff.metadata.topic = afa.topic end
        end
        plan.exchangeFamily.affordance = aff
    end

    if hasAnyKey(decl.replies) then
        plan.exchangeFamily = plan.exchangeFamily or { familyID = id }
        plan.exchangeFamily.replies = {}
        for outcome, rInfo in pairs(decl.replies) do
            local rList = rInfo.variants or rInfo
            local repEntry = {
                act = "REPLY",
                outcome = outcome,
                textRole = "response",
                say = buildSayBlock(rList, "response"),
            }
            if rInfo.whenExpr then
                repEntry.when = Compiler.ParseWhenExpr(rInfo.whenExpr)
            end
            plan.exchangeFamily.replies[outcome] = repEntry
        end
    end

    return plan
end

local function installPlanIntoRegistry(reg, value)
    if type(reg) ~= "table" or type(value) ~= "table" or not value.id then return end
    reg.CONVO_PLANS = reg.CONVO_PLANS or {}
    reg.CONVO_RESPONSE_TEMPLATES = reg.CONVO_RESPONSE_TEMPLATES or {}
    reg.CONVO_REPLY_INDEX = reg.CONVO_REPLY_INDEX or {}
    reg.CONVO_PLANS[tostring(value.id)] = value
    local payload = value.payload
    local metadata = type(payload) == "table" and payload.metadata or nil
    local templateID = type(metadata) == "table" and metadata.responseTemplateID or nil
    if type(templateID) == "string" and templateID ~= "" then
        reg.CONVO_RESPONSE_TEMPLATES[templateID] = true
    end
    if type(value.exchangeFamily) == "table" or (type(payload) == "table" and payload.say ~= nil) then
        reg.CONVO_RESPONSE_TEMPLATES[tostring(value.id)] = true
    end
    local replies = type(value.exchangeFamily) == "table" and value.exchangeFamily.replies or nil
    if type(replies) == "table" then
        for outcomeName, _ in pairs(replies) do
            local outcomeTemplateID = tostring(value.id) .. "." .. tostring(outcomeName)
            reg.CONVO_RESPONSE_TEMPLATES[outcomeTemplateID] = true
            reg.CONVO_REPLY_INDEX[outcomeTemplateID] = {
                plan = value,
                outcome = tostring(outcomeName),
            }
        end
    end
end

Compiler.Plans = Compiler.Plans or {}
Compiler.PlanOrder = Compiler.PlanOrder or {}

function Compiler.Reset()
    Compiler.Plans = {}
    Compiler.PlanOrder = {}
end

function Compiler.SyncRegistry(reg, ownerFilter)
    if type(reg) ~= "table" then return 0 end
    local n = 0
    for i = 1, #Compiler.PlanOrder do
        local id = Compiler.PlanOrder[i]
        local plan = Compiler.Plans[id]
        if type(plan) == "table" and (not ownerFilter or plan.owner == ownerFilter) then
            installPlanIntoRegistry(reg, plan)
            n = n + 1
        end
    end
    return n
end

function Compiler.Apply(scripts)
    if type(scripts) ~= "table" then return 0 end
    local coreReg = (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.FoundationRegistry) or nil
    if not coreReg then
        local okReq, loaded = pcall(require, "PsychopatzCore/ConvoEngine/FoundationRegistry")
        if okReq and type(loaded) == "table" then
            coreReg = loaded
        end
    end
    local pnc = rawget(_G, "PNC")
    local hoomReg = (type(pnc) == "table" and type(pnc.ConvoEngine) == "table" and pnc.ConvoEngine.Registry) or nil
    local count = 0
    for sIdx = 1, #scripts do
        local script = scripts[sIdx]
        local defaultOwner = script.namespace == "core" and "PsychopatzCore" or "ProjectHoomans"
        for i = 1, #(script.plans or {}) do
            local plan = compilePlanRecord(script.plans[i], defaultOwner)
            local pid = tostring(plan.id or "")
            if pid ~= "" then
                if Compiler.Plans[pid] == nil then
                    Compiler.PlanOrder[#Compiler.PlanOrder + 1] = pid
                end
                Compiler.Plans[pid] = plan
            end
            if coreReg and (plan.owner == "PsychopatzCore" or script.namespace == "core") then
                installPlanIntoRegistry(coreReg, plan)
            end
            if hoomReg then
                installPlanIntoRegistry(hoomReg, plan)
            end
            count = count + 1
        end
    end
    return count
end

return Compiler
