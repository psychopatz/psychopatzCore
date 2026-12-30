-- Ambient line mirroring from world/squad surfaces into the unified host history.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Host = Conversation.Host
local safeCall = Host.Internal.safeCall
local MAX_MIRRORED_EVENTS = 32

local function hasListEntries(list)
    if type(list) ~= "table" then return false end
    if #list > 0 then return true end
    for k, v in pairs(list) do
        if k ~= nil and v ~= nil and v ~= false then
            return true
        end
    end
    return false
end

local function matchesActorEntry(list, key)
    if type(list) ~= "table" or key == "" then return false end
    if list[key] == true then return true end
    for i = 1, #list do
        local raw = list[i]
        local entry = type(raw) == "table"
            and tostring(raw.actorID or raw.id or raw.npcID or "")
            or tostring(raw or "")
        if entry ~= "" and entry == key then return true end
    end
    for k, v in pairs(list) do
        if type(k) == "string" and k == key and v ~= false and v ~= nil then
            return true
        end
    end
    return false
end

function Host:getAmbientMirrorPolicy()
    local spec = self.spec
    local explicit = type(spec) == "table" and spec.ambientMirrorPolicy or nil
    if explicit == "none" or explicit == "primary_only"
        or explicit == "squad" or explicit == "group"
    then
        return explicit
    end
    if type(spec) == "table" then
        if spec.sceneMode == "squad" or hasListEntries(spec.squadMembers) then
            return "squad"
        end
        if hasListEntries(spec.groupActorIDs) then
            return "group"
        end
    end
    return "none"
end

function Host:canMirrorAmbient(actorID)
    if self.closed == true or self.closing == true then
        return false, "host_closed"
    end
    local policy = self:getAmbientMirrorPolicy()
    if policy == "none" then
        return false, "ambient_mirror_disabled"
    end
    local key = tostring(actorID or "")
    if key == "" then
        return false, "missing_speaker_id"
    end
    local spec = self.spec
    local primaryID = tostring(
        (self.session and self.session.npcID)
        or (spec and (spec.npcID or spec.id))
        or ""
    )
    if primaryID ~= "" and key == primaryID then
        return true, policy
    end
    if policy == "primary_only" then
        return false, "ambient_speaker_not_primary"
    end
    if policy == "squad" then
        if spec and matchesActorEntry(spec.squadMembers, key) then
            return true, policy
        end
        return false, "ambient_speaker_not_in_squad"
    end
    if policy == "group" then
        if spec and matchesActorEntry(spec.groupActorIDs, key) then
            return true, policy
        end
        return false, "ambient_speaker_not_in_group"
    end
    return false, "ambient_mirror_disabled"
end

function Host:mirrorAmbientLine(actorID, speakerName, text, metadata)
    local allowed, denyReason = self:canMirrorAmbient(actorID)
    if not allowed then
        return false, denyReason
    end
    local clean = tostring(text or "")
    clean = string.gsub(string.gsub(clean, "^%s+", ""), "%s+$", "")
    if clean == "" then return false, "empty_text" end
    metadata = type(metadata) == "table" and metadata or {}

    local eventID = tostring(metadata.eventID or metadata.messageID or "")
    if eventID ~= "" then
        self._mirroredEventSet = self._mirroredEventSet or {}
        self._mirroredEventOrder = self._mirroredEventOrder or {}
        if self._mirroredEventSet[eventID] == true then
            return false, "duplicate_event"
        end
        self._mirroredEventSet[eventID] = true
        self._mirroredEventOrder[#self._mirroredEventOrder + 1] = eventID
        while #self._mirroredEventOrder > MAX_MIRRORED_EVENTS do
            local evicted = table.remove(self._mirroredEventOrder, 1)
            if evicted ~= nil then self._mirroredEventSet[evicted] = nil end
        end
    end

    local resolvedID = tostring(actorID or (self.spec and self.spec.npcID) or "unknown-speaker")
    local resolvedName = (type(speakerName) == "string" and speakerName ~= "") and speakerName or nil
    if not resolvedName then
        local ctx = self.spec and self.spec.context or nil
        if type(ctx) == "table" and type(ctx.resolveSpeakerName) == "function" then
            local okName, nm = safeCall("Conversation.Host.resolveSpeakerName", ctx.resolveSpeakerName, resolvedID)
            if okName and type(nm) == "string" and nm ~= "" then
                resolvedName = nm
            end
        end
    end
    if not resolvedName then
        resolvedName = self:resolveSpeakerLabel()
    end

    local presState = type(metadata.presentationState) == "table" and {} or nil
    if presState then
        for k, v in pairs(metadata.presentationState) do presState[k] = v end
    else
        presState = {}
    end
    presState.conversationUI = true
    presState.ambient = true
    if presState.skipInlineOverhead == nil then
        presState.skipInlineOverhead = metadata.skipInlineOverhead ~= false
    end

    local Message = Conversation.Message
    local message = nil
    if type(metadata.message) == "table" then
        message = {}
        for k, v in pairs(metadata.message) do message[k] = v end
        message.speaker = message.speaker or "npc"
        message.speakerID = resolvedID
        message.speakerName = resolvedName
        message.text = clean
        message.payload = message.payload or { text = clean, fallback = clean }
        message.ambient = true
        message.presentationState = presState
    elseif Message and type(Message.New) == "function" then
        message = Message.New({
            conversationID = self.session and self.session.conversationID or nil,
            saveUUID = self.session and self.session.saveUUID or "ephemeral",
            messageID = eventID ~= "" and eventID or nil,
            speaker = "npc",
            speakerID = resolvedID,
            speakerName = resolvedName,
            speakerKind = "npc",
            playerUUID = self.session and self.session.characterUUID or "unbound",
            npcUUID = resolvedID,
            namespace = self.session and self.session.namespace or (self.spec and self.spec.namespace) or "default",
            payload = { text = clean, fallback = clean },
            text = clean,
            source = metadata.source or "ambient_mirror",
            presentationState = presState,
        })
        message.ambient = true
    else
        message = {
            messageID = eventID ~= "" and eventID or nil,
            speaker = "npc",
            speakerID = resolvedID,
            speakerName = resolvedName,
            text = clean,
            payload = { text = clean, fallback = clean },
            ambient = true,
            presentationState = presState,
        }
    end

    local history = self.historyPart or (self.view and self.view.historyPart) or nil
    if not history or type(history.addMessage) ~= "function" then
        return false, "history_unavailable"
    end
    history:addMessage(message)

    local limit = tonumber(self.spec and self.spec.activeMessageLimit)
    if limit and limit >= 1 and type(history.messages) == "table" then
        limit = math.min(512, math.floor(limit))
        while #history.messages > limit do table.remove(history.messages, 1) end
    end

    local stage = self.squadStage or (self.view and self.view.squadStage) or nil
    if stage and type(stage.pulseSpeech) == "function" then
        safeCall("Conversation.Host.squadPulseSpeech", stage.pulseSpeech, stage, resolvedID, clean)
    end
    return true, message
end
