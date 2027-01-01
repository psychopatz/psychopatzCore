-- Positions PsychopatzCore facial overlay BodyLocations inside the Human group:
--   * FaceUpper (brows/eyes/cheeks) at index 0 (right above base skin)
--   * FaceBlink (closed/squeezed eyelids) at index 1 (above FaceUpper so brows remain visible)
--   * FaceMouth (resting/speaking/reflex mouths) right after MAKE_UP_LIPS (above lipstick, below masks)
-- Pure Lua Build 42; safe no-op in headless test environments.

local function registerFacialBodyLocations()
    if not BodyLocations or type(BodyLocations.getGroup) ~= "function" then
        return false
    end
    local group = BodyLocations.getGroup("Human")
    if not group then return false end

    local locs = PsychopatzCore and PsychopatzCore.ItemBodyLocation or nil
    local upper = locs and locs.FaceUpper or nil
    local blink = locs and locs.FaceBlink or nil
    local mouth = locs and locs.FaceMouth or nil

    if upper and type(group.getOrCreateLocation) == "function" then
        group:getOrCreateLocation(upper)
        if type(group.moveLocationToIndex) == "function" then
            group:moveLocationToIndex(upper, 0)
        end
    end
    if blink and type(group.getOrCreateLocation) == "function" then
        group:getOrCreateLocation(blink)
        if type(group.moveLocationToIndex) == "function" then
            group:moveLocationToIndex(blink, 1)
        end
    end
    if mouth and type(group.getOrCreateLocation) == "function" then
        group:getOrCreateLocation(mouth)
        if type(group.moveLocationToIndex) == "function" then
            local targetIdx = 2
            if ItemBodyLocation and ItemBodyLocation.MAKE_UP_LIPS
                and type(group.indexOf) == "function"
            then
                local lipsIdx = tonumber(group:indexOf(ItemBodyLocation.MAKE_UP_LIPS))
                if lipsIdx and lipsIdx >= 0 then
                    targetIdx = lipsIdx + 1
                end
            end
            group:moveLocationToIndex(mouth, targetIdx)
        end
    end
    return true
end

registerFacialBodyLocations()

return {
    Register = registerFacialBodyLocations,
}
