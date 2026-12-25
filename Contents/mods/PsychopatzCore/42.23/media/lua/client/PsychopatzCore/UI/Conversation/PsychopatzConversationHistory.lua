local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local function _sortAsc(a, b) return a < b end
require "PsychopatzCore/UI/Conversation/PsychopatzConversationText"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationSettings"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Conversation = PsychopatzCore.Conversation
local Text = Conversation.Text
local Settings = Conversation.Settings
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
local WorldAnchor = require "PsychopatzCore/Storage/PsychopatzWorldAnchor"

local History = Conversation.History or {}
Conversation.History = History

History.STORE_ID = "core.conversation_history_client"
History.VERSION = 4
History.MAX_THREADS = 64
History.memoryRoot = History.memoryRoot or { v = History.VERSION, d = -1, threads = {} }
History._loadedWorld = nil

local function currentDay()
    local gameTime = getGameTime and getGameTime() or nil
    local hours = gameTime and gameTime.getWorldAgeHours
        and tonumber(gameTime:getWorldAgeHours()) or 0
    return math.floor(hours / 24)
end

local SKIP_UNCHANGED_OPTS = { skipIfUnchanged = true }

local function resetClientHistoryCache()
    History._loadedWorld = nil
    History.memoryRoot = { v = History.VERSION, d = -1, threads = {} }
end

local function ensureRegistered()
    if not StoreManager.getStore(History.STORE_ID) then
        StoreManager.registerStore({
            storeId = History.STORE_ID,
            namespace = "core",
            scope = "world",
            baseName = "conversation_history_client",
            clientLocal = true,
            priority = 90,
            schemaVersion = History.VERSION,
            onEncode = function(w)
                local sec = w:beginSection(1, 0)
                sec:writeI32(tonumber(History.memoryRoot.d) or -1)
                sec:writeValue(History.memoryRoot.threads or {})
            end,
            onDecode = function(r)
                return {
                    v = History.VERSION,
                    d = r:readI32(),
                    threads = r:readValue() or {},
                }
            end,
        })
    end
    StoreManager.registerUnmountCallback(History.STORE_ID, resetClientHistoryCache)
end

local function persistIfMounted()
    if not Backend.isAvailable() then return end
    ensureRegistered()
    local uuid = StoreManager.ensureWorldMounted()
    if not uuid then return end
    StoreManager.commitShard(History.STORE_ID, nil, nil, nil, SKIP_UNCHANGED_OPTS)
end

local function root()
    local uuid = Backend.isAvailable() and StoreManager.ensureWorldMounted() or nil
    if uuid and History._loadedWorld ~= uuid then
        ensureRegistered()
        local loaded = StoreManager.loadShard(History.STORE_ID)
        if type(loaded) == "table" then
            History.memoryRoot = loaded
        else
            History.memoryRoot = { v = History.VERSION, d = -1, threads = {} }
        end
        History._loadedWorld = uuid
    end
    local value = History.memoryRoot
    if tonumber(value.v) ~= History.VERSION then
        value.v = History.VERSION
        value.threads = {}
    end
    value.threads = type(value.threads) == "table" and value.threads or {}
    local day = currentDay()
    if tonumber(value.d) ~= day then
        value.d = day
        value.threads = {}
    end
    return value
end

local function threadID(namespace, npcID, characterUUID)
    return tostring(characterUUID or "unbound") .. ":"
        .. tostring(namespace or "default") .. ":"
        .. tostring(npcID or "unknown")
end

local function trimThreads(threads)
    local keys = {}
    for k, _ in pairs(threads) do keys[#keys + 1] = k end
    if #keys <= History.MAX_THREADS then return end
    PC_Util.sort(keys, _sortAsc)
    for i = 1, #keys - History.MAX_THREADS do
        threads[keys[i]] = nil
    end
end

local function recordsFor(namespace, npcID, characterUUID, create)
    local data = root()
    local key = threadID(namespace, npcID, characterUUID)
    if create and data.threads[key] == nil then
        data.threads[key] = {}
        trimThreads(data.threads)
    end
    return data, key, data.threads[key] or {}
end

local function copyPrimitiveArgs(values)
    local output, copied = {}, 0
    for key, value in pairs(type(values) == "table" and values or {}) do
        if copied >= 8 then break end
        if type(key) == "number" or type(key) == "string" then
            if type(value) == "string" or type(value) == "number" or type(value) == "boolean" then
                output[key] = value
            else
                output[key] = tostring(value or "")
            end
            copied = copied + 1
        end
    end
    return output
end

function History.GetDay() return currentDay() end

function History.Get(namespace, npcID, characterUUID)
    local _, _, records = recordsFor(namespace, npcID, characterUUID, false)
    local output = {}
    for index = 1, #records do
        local record = records[index]
        output[index] = {
            speaker = record.s == 1 and "player" or "npc",
            payload = Text.FromRecord(record),
            timestamp = record.t,
            messageID = record.m,
            conversationID = record.c,
            sequence = record.q,
            speakerID = record.i,
            speakerName = record.n,
            speakerKind = record.u,
            playerUUID = record.p,
            npcUUID = record.o,
            namespace = record.v,
            gameDay = record.g,
            worldAgeHours = record.w,
        }
    end
    return output
end

function History.Append(namespace, npcID, speaker, value, characterUUID, message)
    local data, key, records = recordsFor(namespace, npcID, characterUUID, true)
    data.threads[key] = records
    local textRecord = Text.ToRecord(value)
    local record = {
        s = speaker == "player" and 1 or 0,
        k = textRecord.k,
        d = textRecord.d,
        a = copyPrimitiveArgs(textRecord.a),
        x = textRecord.x,
        f = textRecord.f,
        t = getGameTime and getGameTime():getWorldAgeHours() or 0,
    }
    if type(message) == "table" then
        record.m, record.c, record.q = message.messageID, message.conversationID, message.sequence
        record.i, record.n, record.u = message.speakerID, message.speakerName, message.speakerKind
        record.p, record.o, record.v = message.playerUUID, message.npcUUID, message.namespace
        record.g, record.w = message.gameDay, message.worldAgeHours
    end
    records[#records + 1] = record
    local limit = math.max(32, tonumber(Settings.Get("historySafetyLimit", 512)) or 512)
    while #records > limit do table.remove(records, 1) end
    persistIfMounted()
    return records[#records]
end

function History.Clear(namespace, npcID, characterUUID)
    local data = History.memoryRoot
    if type(data) ~= "table" or type(data.threads) ~= "table" then return true end
    local currentKey = threadID(namespace, npcID, characterUUID)
    if data.threads[currentKey] ~= nil then
        data.threads[currentKey] = nil
        persistIfMounted()
    end
    return true
end

function History.ClearAll()
    local data = root()
    data.threads = {}
    persistIfMounted()
end

function History.DebugSetDay(day)
    local data = root()
    data.d = tonumber(day) or data.d
end

return History
