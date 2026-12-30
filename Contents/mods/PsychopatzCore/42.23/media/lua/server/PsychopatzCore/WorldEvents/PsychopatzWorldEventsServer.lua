-- Server/Authority World Events Runtime Bootstrap (PsychopatzCore).
-- Loads built-in self-registering event archetypes, activates reactive trigger
-- and transport hooks, and advances active event stages/expiries via EveryHours.
-- Zero OnTick polling; SP + MP authoritative. Kahlua2-safe Lua 5.1.

local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"
local Lifecycle = require "PsychopatzCore/WorldEvents/PsychopatzEventLifecycleEngine"
local TriggerIndex = require "PsychopatzCore/WorldEvents/PsychopatzEventTriggerIndex"
local Sync = require "PsychopatzCore/WorldEvents/PsychopatzWorldEventsSync"
local EngineSignals = require "PsychopatzCore/Events/PC_EngineSignals"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

PsychopatzCore = PsychopatzCore or {}
local Server = rawget(PsychopatzCore, "WorldEventsServer") or {}
PsychopatzCore.WorldEventsServer = Server

if Server._installed then
    return Server
end
Server._installed = true

Archetypes.EnsureBuiltins()
TriggerIndex.InstallHooks()
Sync.InstallTransportHandlers()

function Server.OnEveryHours()
    if RuntimeRole and type(RuntimeRole.AllowsServerCode) == "function"
        and not RuntimeRole.AllowsServerCode()
    then
        return 0
    end
    local nowHours = EngineSignals and type(EngineSignals.GetWorldAgeHours) == "function"
        and (tonumber(EngineSignals.GetWorldAgeHours()) or 0) or 0
    return Lifecycle.TickLifecycle(nowHours)
end

if Events and Events.EveryHours and type(Events.EveryHours.Add) == "function" then
    Events.EveryHours.Add(Server.OnEveryHours)
end

return Server
