-- Registers PsychopatzCore baseline faction name pools (settler, looter, refugee).
-- Adopters (DynamicTrading, ProjectHoomans, expansions) register additional
-- or override pools into PsychopatzCore.FactionNames directly.

local DEFINITIONS = {
    require "PsychopatzCore/Actors/Definitions/Factions/Settler",
    require "PsychopatzCore/Actors/Definitions/Factions/Looter",
    require "PsychopatzCore/Actors/Definitions/Factions/Refugee",
}

local Register = {}

function Register.Apply(target)
    target = target or require "PsychopatzCore/Actors/PsychopatzFactionNames"
    if type(target) ~= "table" or type(target.RegisterPool) ~= "function" then
        return 0
    end
    local count = 0
    for index = 1, #DEFINITIONS do
        local pool = DEFINITIONS[index]
        if type(pool) == "table" and pool.id then
            if target.RegisterPool(pool.id, pool) then
                count = count + 1
            end
        end
    end
    return count
end

Register.Definitions = DEFINITIONS

return Register
