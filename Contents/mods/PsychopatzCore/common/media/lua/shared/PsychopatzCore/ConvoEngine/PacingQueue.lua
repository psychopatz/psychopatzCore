-- ConvoEngine: hand-written
-- Re-entrancy-safe paced turn queue owned by PsychopatzCore.
-- Shared across ProjectHoomans, DynamicTrading, and any ConvoEngine adopter.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local PacingQueue = PsychopatzCore.ConvoEngine.PacingQueue or {}
PsychopatzCore.ConvoEngine.PacingQueue = PacingQueue

PacingQueue.VERSION = 1
PacingQueue.MAX_QUEUE = 64

function PacingQueue.New(opts)
    opts = type(opts) == "table" and opts or {}
    local maxQ = math.max(8, tonumber(opts.maxQueue) or PacingQueue.MAX_QUEUE)
    local isAvailable = type(opts.isActorAvailable) == "function" and opts.isActorAvailable or nil
    local self = {
        items = {},
        seq = 0,
        maxQueue = maxQ,
        isActorAvailable = isAvailable,
    }
    local Methods = {}

    function Methods:Schedule(spec)
        if type(spec) ~= "table" then return nil, false, "invalid_spec" end
        self.seq = self.seq + 1
        local now = tonumber(spec.now) or 0
        local dueAt = tonumber(spec.dueAt) or (now + (tonumber(spec.delayMs) or 650))
        local expiresAt = tonumber(spec.expiresAt) or (dueAt + (tonumber(spec.ttlMs) or 12000))
        local id = tostring(spec.threadID or spec.sceneID or ("paced:" .. tostring(self.seq)))
        while #self.items >= self.maxQueue do
            table.remove(self.items, 1)
        end
        self.items[#self.items + 1] = {
            id = id,
            tag = tostring(spec.tag or "paced"),
            lane = spec.lane == "scene" and "scene" or "beat",
            dueAt = dueAt,
            expiresAt = expiresAt,
            speaker = spec.speaker,
            addressee = spec.addressee,
            deliver = type(spec.deliver) == "function" and spec.deliver or nil,
            payload = spec.payload,
        }
        return id, true, nil
    end

    function Methods:CountByTag(tag)
        tag = tostring(tag or "")
        local n = 0
        for i = 1, #self.items do
            if tag == "" or self.items[i].tag == tag then n = n + 1 end
        end
        return n
    end

    function Methods:CancelByTag(tag, threadID)
        tag = tostring(tag or "")
        local tid = threadID and tostring(threadID) or nil
        local rem, removed = {}, 0
        for i = 1, #self.items do
            local e = self.items[i]
            local matchTag = (tag == "" or e.tag == tag)
            local matchTid = (tid == nil or e.id == tid)
            if matchTag and matchTid then
                removed = removed + 1
            else
                rem[#rem + 1] = e
            end
        end
        self.items = rem
        return removed
    end

    function Methods:CancelActor(actorID)
        local target = tostring(actorID or "")
        if target == "" then return 0 end
        local rem, removed = {}, 0
        for i = 1, #self.items do
            local e = self.items[i]
            local spID = type(e.speaker) == "table" and tostring(e.speaker.id or "") or tostring(e.speaker or "")
            if spID == target then
                removed = removed + 1
            else
                rem[#rem + 1] = e
            end
        end
        self.items = rem
        return removed
    end

    -- Re-entrancy-safe pump: snapshots queue before invoking deliver callbacks so
    -- follow-up turns scheduled inside deliver() are preserved (never wiped).
    function Methods:Pump(now, tag)
        now = tonumber(now) or 0
        tag = tostring(tag or "")
        if #self.items == 0 then return 0 end
        local snapshot = self.items
        self.items = {}
        local rem, fired = {}, 0
        for i = 1, #snapshot do
            local e = snapshot[i]
            if tag ~= "" and e.tag ~= tag then
                rem[#rem + 1] = e
            elseif now < e.dueAt then
                rem[#rem + 1] = e
            elseif now < (e.expiresAt or math.huge) then
                local spOk, resolvedSp = true, e.speaker
                if self.isActorAvailable and e.speaker ~= nil then
                    spOk, resolvedSp = self.isActorAvailable(e.speaker)
                end
                if spOk and type(e.deliver) == "function" then
                    if e.deliver(e, resolvedSp, now) ~= false then
                        fired = fired + 1
                    end
                end
            end
        end
        for j = 1, #self.items do
            rem[#rem + 1] = self.items[j]
        end
        self.items = rem
        return fired
    end

    function Methods:Reset()
        self.items = {}
    end

    return setmetatable(self, { __index = Methods })
end

PacingQueue.Default = PacingQueue.Default or PacingQueue.New()

return PacingQueue
