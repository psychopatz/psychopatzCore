-- Opt-in bounded missed-utterance collector (RAM-only, 0 ModData save bytes).
-- Zero overhead when disabled (default: OFF).
-- Kahlua2-safe Lua 5.1; fixed ring buffer, no disk I/O, no OnTick polling.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Collector = PsychopatzCore.ConvoEngine.NLU.MissedUtteranceCollector or {}
PsychopatzCore.ConvoEngine.NLU.MissedUtteranceCollector = Collector

Collector.VERSION = 1
Collector.MAX_ENTRIES = 128
Collector.Enabled = Collector.Enabled == true
Collector._entries = Collector._entries or {}

function Collector.SetEnabled(flag)
    Collector.Enabled = (flag == true)
    return Collector.Enabled
end

function Collector.Reset()
    Collector._entries = {}
    return true
end

function Collector.Record(rawText, meta)
    if Collector.Enabled ~= true then return false end
    if type(rawText) ~= "string" or rawText == "" then return false end
    meta = type(meta) == "table" and meta or {}
    local norm = string.lower((rawText:gsub("^%s+", ""):gsub("%s+$", "")))
    if #norm > 120 then norm = string.sub(norm, 1, 120) end
    local list = Collector._entries
    list[#list + 1] = {
        text = norm,
        role = tostring(meta.role or "unknown"),
        channel = tostring(meta.channel or "face_to_face"),
        branch = tostring(meta.branch or "ASK_CLARIFICATION"),
    }
    while #list > Collector.MAX_ENTRIES do
        table.remove(list, 1)
    end
    return true
end

function Collector.GetEntries()
    local copy = {}
    for i = 1, #Collector._entries do
        copy[i] = Collector._entries[i]
    end
    return copy
end

return Collector
