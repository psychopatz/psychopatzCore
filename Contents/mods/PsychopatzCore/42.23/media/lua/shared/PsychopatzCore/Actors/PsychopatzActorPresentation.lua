local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local WeatherDressing = require "PsychopatzCore/Actors/PsychopatzWeatherDressing"

local Presentation = {}
Presentation.SCHEMA_VERSION = 1

local function isPlayerOwnedActor(actor, options)
    if type(options) == "table" and options.isPlayerOwned == true then
        return true
    end
    local exts = type(actor) == "table" and type(actor.extensions) == "table"
        and actor.extensions or nil
    local pncExt = exts and exts["ProjectHoomans.ActorExtension"] or nil
    if type(pncExt) == "table" and (
        pncExt.recruited == true
        or pncExt.ownerUsername ~= nil
        or pncExt.ownerCharacterUUID ~= nil
    ) then
        return true
    end
    return false
end

local function equipmentFor(actor)
    local output = {
        worn = {},
        wornVisuals = {},
        attached = {},
        primaryFullType = nil,
        secondaryFullType = nil,
    }
    local payload = actor and actor.personalInventory
    if type(payload) ~= "table" then return output end

    local ok, ActorInventory = pcall(
        require,
        "PsychopatzCore/Actors/PsychopatzActorInventory"
    )
    if not ok or not ActorInventory
        or type(ActorInventory.Decode) ~= "function"
    then
        return output
    end

    local ledger = ActorInventory.Decode(payload)
    if not ledger then return output end
    local equipment = type(ledger.equipment) == "table"
        and ledger.equipment or {}
    local okVS, VisualState = pcall(
        require,
        "PsychopatzCore/Inventory/PsychopatzItemVisualState"
    )
    local readVisual = okVS and type(VisualState) == "table"
        and type(VisualState.Read) == "function"
        and VisualState.Read or nil

    local worn = type(equipment.worn) == "table"
        and equipment.worn or {}
    for slot, itemID in pairs(worn) do
        local item = ledger:Get(itemID)
        if type(item) == "table"
            and type(item.fullType) == "string"
            and item.fullType ~= ""
        then
            local slotKey = tostring(slot)
            output.worn[slotKey] = item.fullType
            if readVisual then
                local state = (type(item.record) == "table" and item.record[5])
                    or item.itemState
                local visual = type(state) == "table"
                    and readVisual(state, item.fullType) or nil
                if type(visual) == "table" then
                    output.wornVisuals[slotKey] = visual
                end
            end
        end
    end
    local attached = type(equipment.attached) == "table"
        and equipment.attached or {}
    for slot, itemID in pairs(attached) do
        local item = ledger:Get(itemID)
        if type(item) == "table"
            and type(item.fullType) == "string"
            and item.fullType ~= ""
        then
            output.attached[tostring(slot)] = item.fullType
        end
    end
    local equipped = type(equipment.equipped) == "table"
        and equipment.equipped or {}
    if equipped.primary then
        local primary = ledger:Get(equipped.primary)
        if type(primary) == "table" and primary.fullType then
            output.primaryFullType = primary.fullType
        end
    end
    if equipped.secondary then
        local secondary = ledger:Get(equipped.secondary)
        if type(secondary) == "table" and secondary.fullType then
            output.secondaryFullType = secondary.fullType
        end
    end
    return output
end

function Presentation.BuildPortrait(actor, options)
    if type(actor) ~= "table" or type(actor.identity) ~= "table"
        or type(actor.appearance) ~= "table"
    then return nil, "actor_presentation_invalid" end
    options = type(options) == "table" and options or {}
    local survivor = actor.identity.survivor or {}
    local resolved = actor.appearance.resolved or {}
    local appearance = Util.clone(resolved)
    if type(appearance.outfit) == "string" and appearance.outfit ~= ""
        and appearance.outfitMode == nil
    then
        appearance.outfitMode = "item"
    end
    local equipment = equipmentFor(actor)
    if options.applyWeatherOverlay ~= false
        and options.exposure ~= "indoors"
        and not isPlayerOwnedActor(actor, options)
    then
        local band = options.weatherBand or WeatherDressing.GetBand()
        if band and band ~= WeatherDressing.BAND_NORMAL then
            local overlay = WeatherDressing.ResolveOverlay(actor, band, options)
            if overlay then
                equipment = WeatherDressing.ApplyOverlayToEquipment(equipment, overlay)
            end
        end
    end
    return {
        schemaVersion = Presentation.SCHEMA_VERSION,
        actorID = actor.actorId,
        identitySeed = actor.identity.identitySeed,
        revision = math.max(0, math.floor(tonumber(actor.revision) or 0)),
        displayName = actor.identity.displayName,
        gender = actor.identity.gender,
        voiceProfile = Util.clone(survivor.voiceProfile or {}),
        face = {
            gender = actor.identity.gender,
            skinTone = resolved.skinTone or survivor.skinTone,
            skinColor = resolved.skinColor or survivor.skinColor,
            skinTexture = resolved.skinTexture or survivor.skinTexture,
            hairModel = resolved.hairModel or survivor.hairModel,
            hairColor = resolved.hairColor or survivor.hairColor,
            beardModel = resolved.beardModel or survivor.beardModel,
            hairStubble = resolved.hairStubble ~= nil and resolved.hairStubble
                or survivor.hairStubble,
            beardStubble = resolved.beardStubble ~= nil and resolved.beardStubble
                or survivor.beardStubble,
            chestHair = resolved.chestHair ~= nil and resolved.chestHair
                or survivor.chestHair,
        },
        appearance = appearance,
        equipment = equipment,
        appearanceMode = actor.appearance.contract
            and actor.appearance.contract.mode or "UNKNOWN",
        policy = Util.clone(actor.appearance.policy or {}),
    }
end

function Presentation.ValidatePortrait(portrait)
    if type(portrait) ~= "table"
        or Util.integer(portrait.schemaVersion, 0)
            ~= Presentation.SCHEMA_VERSION
        or not Util.text(portrait.actorID, nil)
        or type(portrait.face) ~= "table"
        or type(portrait.policy) ~= "table"
    then return false, "portrait_invalid" end
    return Util.isSerializable(portrait), "portrait_not_serializable"
end

return Presentation
