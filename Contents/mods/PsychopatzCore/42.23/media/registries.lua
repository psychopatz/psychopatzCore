-- Build 42 ItemBodyLocation registrations for PsychopatzCore facial overlays.
-- 100% pure Lua, zero vanilla overrides, safe when ItemBodyLocation is absent (headless tests).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ItemBodyLocation = rawget(PsychopatzCore, "ItemBodyLocation") or {}

if ItemBodyLocation and type(ItemBodyLocation.register) == "function" then
    PsychopatzCore.ItemBodyLocation.FaceUpper = ItemBodyLocation.register("PsychopatzCore:FaceUpper")
    PsychopatzCore.ItemBodyLocation.FaceBlink = ItemBodyLocation.register("PsychopatzCore:FaceBlink")
    PsychopatzCore.ItemBodyLocation.FaceMouth = ItemBodyLocation.register("PsychopatzCore:FaceMouth")
end
