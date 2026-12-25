-- Envelope shaping, pending queue, and publish helpers for PsychopatzVoiceGateway.
local Role = {}

function Role.attach(Gateway)
    local I = Gateway.Internal
    local S = I.state

    function I.copyScalarMap(value, limit)
        local output = {}
        if type(value) ~= "table" then return output end
        local count = 0
        for key, item in pairs(value) do
            if count >= (limit or 16) then break end
            if type(key) == "string" and (
                type(item) == "string" or type(item) == "number" or type(item) == "boolean"
            ) then
                output[key] = item
                count = count + 1
            end
        end
        return output
    end

    local function copySource(value)
        local output = {}
        if type(value) ~= "table" then return output end
        local allowed = {
            kind = true, channel = true, requestID = true, request_id = true,
            sessionID = true, session_id = true, source = true, modID = true, mod_id = true,
        }
        for key, item in pairs(value) do
            if allowed[key] and (
                type(item) == "string" or type(item) == "number" or type(item) == "boolean"
            ) then output[key] = item end
        end
        return output
    end

    local function copySpeech(value)
        if type(value) ~= "table" then return nil end
        local output = {}
        local fields = {
            mode = true, speech_mode = true, priority = true,
            allow_overlap = true, allowOverlap = true,
            can_interrupt = true, canInterrupt = true,
            cancel_group = true, cancelGroup = true,
            expires_after_ms = true, expiresAfterMs = true,
            effect_profile = true, effectProfile = true,
            audio_effect_profile = true, audioEffectProfile = true,
            environment = true, audio_environment = true, audioEnvironment = true,
            intensity = true, effect_intensity = true, effectIntensity = true,
        }
        for key, item in pairs(value) do
            if fields[key] and (
                type(item) == "string" or type(item) == "number" or type(item) == "boolean"
            ) then output[key] = item end
        end
        return output
    end

    local function messageSpeech(message, enriched)
        local state = type(message.presentationState) == "table" and message.presentationState or {}
        return copySpeech(enriched and (enriched.speech or enriched.speech_policy)
            or state.speech or state.speechPolicy)
    end

    local function voiceBinding(message, enriched)
        local state = type(message.presentationState) == "table" and message.presentationState or {}
        return (enriched and (enriched.voice_binding or enriched.voiceBinding))
            or message.voiceBinding or state.voice_binding or state.voiceBinding
    end

    local function isUnboundSpeakerID(value)
        local normalized = string.lower(I.text(value, 256))
        return normalized == "" or normalized == "unknown-speaker"
            or normalized == "unbound" or normalized == "unbound-player"
    end

    function I.buildEnvelope(sourceID, message, enriched)
        local rawText = tostring(message.text or "")
        local resolved = I.text(rawText, Gateway.MAX_TEXT)
        if resolved == "" then return nil end
        local payload = type(message.payload) == "table" and message.payload or {}
        local state = type(message.presentationState) == "table" and message.presentationState or {}
        local speakerKind = string.lower(tostring(message.speakerKind or message.speaker or "npc"))
        local speakerID = message.speakerID
        if isUnboundSpeakerID(speakerID) then
            speakerID = speakerKind == "player" and message.playerUUID or message.npcUUID
        end
        local envelope = {
            schema_version = Gateway.VERSION,
            event_type = Gateway.ENQUEUE_EVENT,
            utterance_id = tostring(enriched and enriched.utterance_id or message.messageID),
            message_id = tostring(message.messageID or ""),
            source_mod = tostring(sourceID),
            save_uuid = tostring(message.saveUUID or ""),
            conversation_id = tostring(message.conversationID or ""),
            sequence = tonumber(message.sequence) or 0,
            game_day = tonumber(message.gameDay) or 0,
            world_age_hours = tonumber(message.worldAgeHours) or 0,
            speaker_id = tostring(speakerID or ""),
            speaker_name = I.text(message.speakerName, 256),
            speaker_kind = speakerKind,
            player_uuid = tostring(message.playerUUID or ""),
            npc_uuid = tostring(message.npcUUID or message.speakerID or ""),
            namespace = tostring(message.namespace or ""),
            text = resolved,
            text_truncated = #rawText > Gateway.MAX_TEXT,
            text_key = I.text(payload.key, 256),
            text_domain = I.text(payload.domain, 256),
            text_args = I.copyScalarMap(payload.args, 16),
            source = copySource(message.source),
            presentation = {
                conversation_ui = state.conversationUI ~= false,
                nameplate = state.nameplate == true,
                tts = state.tts ~= false,
            },
            created_real_time_ms = I.nowMs(),
        }
        local binding = voiceBinding(message, enriched)
        if type(binding) == "table" then
            local bindingKind = string.lower(tostring(binding.speaker_kind or binding.speakerKind or speakerKind))
            local bindingID = binding.speaker_id or binding.speakerID
                or binding.player_uuid or binding.playerUUID
                or binding.npc_uuid or binding.npcUUID or envelope.speaker_id
            if isUnboundSpeakerID(envelope.speaker_id) and bindingID then
                envelope.speaker_id = tostring(bindingID)
            end
            envelope.voice_binding = {
                speaker_id = tostring(bindingID or ""),
                speaker_kind = bindingKind,
                slot = I.text(binding.slot, 128),
                pitch = tonumber(binding.pitch) or 0,
            }
            if bindingKind == "player" then
                envelope.voice_binding.player_uuid = tostring(
                    binding.player_uuid or binding.playerUUID or bindingID or "")
            else
                envelope.voice_binding.npc_uuid = tostring(
                    binding.npc_uuid or binding.npcUUID or bindingID or envelope.npc_uuid)
            end
        end
        local speech = messageSpeech(message, enriched)
        if speech then envelope.speech = speech end
        if enriched and type(enriched.audience) == "table" then
            envelope.audience = I.copyScalarMap(enriched.audience, 16)
        end
        return envelope
    end

    local function queuePending(envelope, source)
        local ttl = tonumber(source.pendingTTL or source.pending_ttl_ms) or Gateway.PENDING_TTL_MS
        ttl = math.max(1000, math.min(ttl, 60000))
        if #S.pending >= Gateway.MAX_PENDING then table.remove(S.pending, 1) end
        S.pending[#S.pending + 1] = { envelope = envelope, expiresAt = I.nowMs() + ttl }
        return true
    end

    function I.publishEnvelope(envelope, source)
        if not I.ensureChannel(false) then
            if source.bufferUntilReady == true or source.buffer_until_ready == true then
                return queuePending(envelope, source), "queued"
            end
            return false, "bridge_unavailable"
        end
        local ok, reason = I.bridge().PublishPacket(Gateway.NAMESPACE, Gateway.CHANNEL, envelope)
        if ok then return true, "published" end
        S.channelReady = false
        if source.bufferUntilReady == true or source.buffer_until_ready == true then
            return queuePending(envelope, source), reason or "queued"
        end
        return false, reason or "publish_failed"
    end

    function I.flushPending()
        if #S.pending == 0 or not I.ensureChannel(false) then return end
        local currentTime, retained, index = I.nowMs(), {}, 1
        while index <= #S.pending do
            local item = S.pending[index]
            if item.expiresAt > currentTime then
                local ok = I.bridge().PublishPacket(Gateway.NAMESPACE, Gateway.CHANNEL, item.envelope)
                if not ok then
                    S.channelReady = false
                    retained[#retained + 1] = item
                    index = index + 1
                    break
                end
            end
            index = index + 1
        end
        while index <= #S.pending do
            retained[#retained + 1] = S.pending[index]
            index = index + 1
        end
        S.pending = retained
    end

    function I.sourceAccepts(source, message)
        if type(source.filter) ~= "function" then
            return message.speakerKind == "npc" and I.text(message.text) ~= ""
        end
        local ok, accepted = pcall(source.filter, message)
        return ok and accepted == true
    end

    function I.enrich(source, message)
        if type(source.enrich) ~= "function" then return {} end
        local ok, value = pcall(source.enrich, message)
        return ok and type(value) == "table" and value or {}
    end
end

return Role
