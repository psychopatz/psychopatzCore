-- Shared O(1) bounded ring cache & FIFO ring list for PsychopatzCore.
-- Replaces O(N) table.remove(..., 1) shifts with head-pointer eviction.
-- Zero per-instance closures, zero persisted bytes, Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Collections = PsychopatzCore.Collections or {}

local RingCache = PsychopatzCore.Collections.RingCache or {}
PsychopatzCore.Collections.RingCache = RingCache
PsychopatzCore.RingCache = RingCache

RingCache.VERSION = 1

local MAP_M = {}
local MAP_MT = { __index = MAP_M }

function MAP_M:Get(key) return key ~= nil and self.map[key] or nil end
function MAP_M:Has(key) return key ~= nil and self.map[key] ~= nil end
function MAP_M:Count() return self.live end

function MAP_M:Put(key, value)
    if key == nil then return nil, nil end
    if self.map[key] ~= nil then
        self.map[key] = value
        return nil, nil
    end
    local cap = self.cap
    local evictK, evictV = nil, nil
    if self.count >= cap then
        local head = self.head
        local oldK = self.keys[head]
        if oldK ~= nil and self.slot[oldK] == head and self.map[oldK] ~= nil then
            evictK, evictV = oldK, self.map[oldK]
            self.map[oldK] = nil
            self.slot[oldK] = nil
            if self.live > 0 then self.live = self.live - 1 end
        end
        self.keys[head] = key
        self.slot[key] = head
        self.head = (head % cap) + 1
    else
        local slot = ((self.head + self.count - 1) % cap) + 1
        self.keys[slot] = key
        self.slot[key] = slot
        self.count = self.count + 1
    end
    self.map[key] = value
    self.live = self.live + 1
    return evictK, evictV
end

function MAP_M:Delete(key)
    if key == nil or self.map[key] == nil then return false end
    self.map[key] = nil
    local oldSlot = self.slot[key]
    if oldSlot ~= nil then
        if self.keys[oldSlot] == key then
            self.keys[oldSlot] = nil
        end
        self.slot[key] = nil
    end
    if self.live > 0 then self.live = self.live - 1 end
    return true
end

function MAP_M:Clear()
    for k in pairs(self.map) do self.map[k] = nil end
    for k in pairs(self.slot) do self.slot[k] = nil end
    for i = 1, self.cap do self.keys[i] = nil end
    self.head, self.count, self.live = 1, 0, 0
end

function RingCache.NewMap(maxSize)
    local cap = math.max(1, math.floor(tonumber(maxSize) or 64))
    return setmetatable({ cap = cap, head = 1, count = 0, live = 0, map = {}, keys = {}, slot = {} }, MAP_MT)
end

local LIST_M = {}
local LIST_MT = { __index = LIST_M }

function LIST_M:Push(value)
    local cap = self.cap
    local evicted = nil
    if self.count >= cap then
        evicted = self.data[self.head]
        self.data[self.head] = value
        self.head = (self.head % cap) + 1
    else
        local slot = ((self.head + self.count - 1) % cap) + 1
        self.data[slot] = value
        self.count = self.count + 1
    end
    return evicted
end

function LIST_M:Len() return self.count end

function LIST_M:At(idx)
    local n = tonumber(idx)
    if not n or n < 1 or n > self.count then return nil end
    return self.data[((self.head + n - 2) % self.cap) + 1]
end

function LIST_M:Last() return self.count > 0 and self:At(self.count) or nil end

function LIST_M:ToArray(out)
    local dest = type(out) == "table" and out or {}
    local c, cap, head = self.count, self.cap, self.head
    for i = 1, c do
        dest[i] = self.data[((head + i - 2) % cap) + 1]
    end
    for i = #dest, c + 1, -1 do dest[i] = nil end
    return dest
end

function LIST_M:Clear()
    for i = 1, self.cap do self.data[i] = nil end
    self.head, self.count = 1, 0
end

function RingCache.NewList(maxSize)
    local cap = math.max(1, math.floor(tonumber(maxSize) or 16))
    return setmetatable({ cap = cap, head = 1, count = 0, data = {} }, LIST_MT)
end

return RingCache
