-- Lightweight mod-activation guard for drop-in Dialogue/Compat/<mod>.lua packs.
-- Checked once at mod load: zero runtime cost, zero RAM/warnings for inactive mods.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Compat = PsychopatzCore.ConvoEngine.DialogueCompat or {}
PsychopatzCore.ConvoEngine.DialogueCompat = Compat

local cachedMods = nil
local testOverride = nil

local function buildActiveModSet()
    if testOverride ~= nil then return testOverride end
    if cachedMods ~= nil then return cachedMods end
    local set = {}
    local fn = rawget(_G, "getActivatedMods")
    if type(fn) == "function" then
        local ok, list = pcall(fn)
        if ok and list and type(list.size) == "function" and type(list.get) == "function" then
            local n = list:size()
            for i = 0, n - 1 do
                local id = tostring(list:get(i) or "")
                if id ~= "" then
                    set[string.lower(id)] = true
                    local stripped = string.match(id, "^\\(.+)$")
                    if stripped then set[string.lower(stripped)] = true end
                end
            end
        end
    end
    cachedMods = set
    return set
end

function Compat.IsModActive(modID)
    if type(modID) ~= "string" or modID == "" then return false end
    local set = buildActiveModSet()
    return set[string.lower(modID)] == true
end

function Compat.AnyModActive(ids)
    if type(ids) ~= "table" then return false end
    for i = 1, #ids do
        if Compat.IsModActive(ids[i]) then return true end
    end
    return false
end

function Compat.ResetCache()
    cachedMods = nil
end

function Compat.SetActiveModsForTest(list)
    if list == nil then
        testOverride = nil
        cachedMods = nil
        return
    end
    local set = {}
    for i = 1, #list do
        set[string.lower(tostring(list[i]))] = true
    end
    testOverride = set
end

return Compat
