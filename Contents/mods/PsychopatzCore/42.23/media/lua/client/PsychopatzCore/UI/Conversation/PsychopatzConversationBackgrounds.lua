PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Backgrounds = Conversation.Backgrounds or {}
Conversation.Backgrounds = Backgrounds
Backgrounds.registry = Backgrounds.registry or {}

function Backgrounds.Register(id, definition)
    if not id or type(definition) ~= "table" then return false end
    Backgrounds.registry[tostring(id)] = definition
    return definition
end

function Backgrounds.Get(id)
    return Backgrounds.registry[tostring(id or "twilight")]
        or Backgrounds.registry.twilight
end

function Backgrounds.IsTimeBand(id)
    local def = Backgrounds.registry[tostring(id or "")]
    return type(def) == "table" and def.isTimeBand == true
end

function Backgrounds.ForWorldHour(hour)
    local h = tonumber(hour)
    if h == nil then
        local envSvc = PsychopatzCore and PsychopatzCore.Environment or nil
        if not envSvc then
            local ok, loaded = pcall(require, "PsychopatzCore/World/PsychopatzEnvironment")
            if ok and type(loaded) == "table" then envSvc = loaded end
        end
        if envSvc and type(envSvc.Get) == "function" then
            local snap = envSvc.Get(false)
            if type(snap) == "table" and snap.timeBand then
                return snap.timeBand
            end
            if type(snap) == "table" then h = tonumber(snap.timeOfDay) end
        end
    end
    if h == nil and getGameTime then
        local ok, gt = pcall(getGameTime)
        if ok and gt and type(gt.getTimeOfDay) == "function" then
            local okT, tod = pcall(gt.getTimeOfDay, gt)
            if okT then h = tonumber(tod) end
        end
    end
    h = tonumber(h) or 19
    if h >= 5 and h < 7 then return "dawn" end
    if h >= 7 and h < 16 then return "sunrise" end
    if h >= 16 and h < 19 then return "sunset" end
    if h >= 19 and h < 21 then return "dusk" end
    return "twilight"
end

local root = "media/ui/Conversation/Backgrounds/"

Backgrounds.Register("dawn", {
    texture = root .. "dawn.png",
    tint = { r = 0.90, g = 0.96, b = 1.0 },
    isTimeBand = true,
})
Backgrounds.Register("sunrise", {
    texture = root .. "sunrise.png",
    tint = { r = 1.0, g = 0.92, b = 0.76 },
    isTimeBand = true,
})
Backgrounds.Register("sunset", {
    texture = root .. "sunset.png",
    tint = { r = 1.0, g = 0.72, b = 0.50 },
    isTimeBand = true,
})
Backgrounds.Register("dusk", {
    texture = root .. "dusk.png",
    tint = { r = 0.72, g = 0.82, b = 0.94 },
    isTimeBand = true,
})
Backgrounds.Register("twilight", {
    texture = root .. "twilight.png",
    tint = { r = 0.64, g = 0.76, b = 0.88 },
    isTimeBand = true,
})

return Backgrounds
