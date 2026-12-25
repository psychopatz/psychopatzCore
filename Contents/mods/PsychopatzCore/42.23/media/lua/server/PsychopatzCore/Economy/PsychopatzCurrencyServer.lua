-- Server-authoritative physical currency mutation API (add, remove, bundle, transfer).
if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

require "PsychopatzCore/00_PsychopatzCore_Init"
require "PsychopatzCore/Economy/PsychopatzCurrency"
local ContainerSync = require "PsychopatzCore/Inventory/PsychopatzContainerSync"

PsychopatzCore = PsychopatzCore or {}
local Core = PsychopatzCore
local Currency = Core.Currency
local Audit = Core.CurrencyDiagnostics
if not Currency then return nil end

Currency.Internal = Currency.Internal or {}
local I = Currency.Internal
I.ContainerSync = ContainerSync
I.Audit = Audit

do local _m = require "PsychopatzCore/Economy/PsychopatzCurrencyServer_NativeOps"; _m.attach(Currency, I) end

function Currency.AddUnits(container, units)
    units = math.max(0, math.floor(tonumber(units) or 0))
    if units < 1 then return true, "nothing_to_add", {} end
    local _, bundles, loose = Currency.CanonicalSpecs(units)
    local added, ok, reason = {}, true, nil
    if bundles > 0 then
        local entries
        entries, reason = I.addNativeItems(container, Currency.BUNDLE_TYPE, bundles)
        if entries then
            for index = 1, #entries do added[#added + 1] = entries[index] end
        else
            ok = false
        end
    end
    if ok and loose > 0 then
        local entries
        entries, reason = I.addNativeItems(container, Currency.MONEY_TYPE, loose)
        if entries then
            for index = 1, #entries do added[#added + 1] = entries[index] end
        else
            ok = false
        end
    end
    if not ok then
        local removed = I.removeAddedEntries(added)
        return false, removed and (reason or "physical_add_failed") or "rollback_failed", {}
    end
    return true, "added", added
end

function Currency.RemoveUnits(inventory, units, options)
    options = type(options) == "table" and options or {}
    units = math.max(0, math.floor(tonumber(units) or 0))
    if units < 1 then return false, "quantity_invalid" end
    local auditID = options.auditID
    I.auditRecord(auditID, "remove.request", { units = units, fullType = options.fullType })
    local snapshot = Currency.Snapshot(inventory, {
        recursive = options.recursive ~= false, includeItems = true, maxDepth = options.maxDepth,
    })
    I.auditSnapshot(auditID, "remove.before", snapshot)
    if snapshot.units < units then return false, "insufficient_currency" end

    local undo, remaining, reason = {}, units, nil
    local exactType = options.fullType
    if exactType == Currency.MONEY_TYPE or exactType == Currency.BUNDLE_TYPE then
        local unitValue = Currency.UnitValue(exactType)
        if units % unitValue ~= 0 then return false, "quantity_invalid" end
        local exactOK, exactRemaining
        exactOK, reason, exactRemaining = I.consumeEntries(
            snapshot, exactType, math.floor(units / unitValue), undo)
        if not exactOK or exactRemaining > 0 then
            return I.removalFailure(undo, reason or "insufficient_currency", I.undoAll(undo))
        end
        I.auditRecord(auditID, "remove.complete", { units = units })
        return true, "removed", { undo = undo, restore = I.makeRestore(undo), units = units }
    end

    local looseTake = math.min(remaining, snapshot.loose)
    if looseTake > 0 then
        local looseOK, looseRemaining
        looseOK, reason, looseRemaining = I.consumeEntries(snapshot, Currency.MONEY_TYPE, looseTake, undo)
        if not looseOK or looseRemaining > 0 then
            return I.removalFailure(undo, reason or "insufficient_currency", I.undoAll(undo))
        end
        remaining = remaining - looseTake
    end

    local wholeBundles = math.floor(remaining / Currency.BUNDLE_VALUE)
    if wholeBundles > 0 then
        local bundleOK, bundleRemaining
        bundleOK, reason, bundleRemaining = I.consumeEntries(snapshot, Currency.BUNDLE_TYPE, wholeBundles, undo)
        if not bundleOK or bundleRemaining > 0 then
            return I.removalFailure(undo, reason or "insufficient_currency", I.undoAll(undo))
        end
        remaining = remaining - wholeBundles * Currency.BUNDLE_VALUE
    end

    if remaining > 0 then
        local remainderSnapshot = Currency.Snapshot(inventory, {
            recursive = options.recursive ~= false, includeItems = true, maxDepth = options.maxDepth,
        })
        local bundleEntries = I.entriesOf(remainderSnapshot, Currency.BUNDLE_TYPE)
        local entry = bundleEntries[#bundleEntries]
        if not entry then
            return I.removalFailure(undo, "insufficient_currency", I.undoAll(undo))
        end
        local restore, removeReason = I.removeQuantity(entry, 1)
        if not restore then
            return I.removalFailure(undo, removeReason, I.undoAll(undo))
        end
        undo[#undo + 1] = restore
        local change, addReason = I.addNativeItems(
            entry.container, Currency.MONEY_TYPE, Currency.BUNDLE_VALUE - remaining)
        if not change then
            return I.removalFailure(undo, addReason, I.undoAll(undo))
        end
        for index = 1, #change do
            local changeEntry = change[index]
            undo[#undo + 1] = function() return I.removeNativeItem(changeEntry.item) end
        end
    end
    I.auditRecord(auditID, "remove.complete", { units = units })
    return true, "removed", { undo = undo, restore = I.makeRestore(undo), units = units }
end

function Currency.AddType(container, fullType, quantity, auditID)
    if not Currency.IsType(fullType) then return false, "type_invalid" end
    I.auditRecord(auditID, "add.request", { fullType = fullType, quantity = quantity })
    local entries, reason = I.addNativeItems(container, fullType, math.floor(tonumber(quantity) or 0))
    if not entries then
        I.auditRecord(auditID, "add.failed", { reason = reason })
        return false, reason
    end
    local addedQuantity, firstType, firstCount = 0, nil, nil
    for index = 1, #entries do
        local item = entries[index].item
        addedQuantity = addedQuantity + Currency.ItemQuantity(item)
        if not firstType then
            firstType = I.call(item, "getFullType", nil)
            firstCount = I.call(item, "getCount", nil)
        end
    end
    I.auditRecord(auditID, "add.complete", {
        fullType = fullType, quantity = quantity, entries = #entries,
        addedQuantity = addedQuantity, firstType = firstType, firstCount = firstCount,
    })
    return true, "added", entries
end

local function conversionMatches(before, after, operation, quantity, sameContainer)
    local value = quantity * Currency.BUNDLE_VALUE
    if not sameContainer then
        if after.units ~= before.units - value then return false end
        if operation == "bundle" then
            return after.loose == before.loose - value and after.bundles == before.bundles
        end
        return after.loose == before.loose and after.bundles == before.bundles - quantity
    end
    if after.units ~= before.units then return false end
    if operation == "bundle" then
        return after.loose == before.loose - value and after.bundles == before.bundles + quantity
    end
    return after.loose == before.loose + value and after.bundles == before.bundles - quantity
end

local function rollbackConversion(entries, details)
    local removed = I.removeAddedEntries(entries)
    local restored = true
    if details and details.rollbackComplete ~= true then
        restored = I.restoreDetails(details)
    end
    return removed and restored
end

local function verifyReplacement(target, before, fullType, quantity)
    local after = Currency.Snapshot(target, { recursive = true, includeItems = true })
    local value = Currency.ValueFor(fullType, quantity)
    if after.units - before.units ~= value then return false, after end
    if fullType == Currency.MONEY_TYPE then
        return after.loose - before.loose == quantity and after.bundles == before.bundles, after
    end
    if fullType == Currency.BUNDLE_TYPE then
        return after.loose == before.loose and after.bundles - before.bundles == quantity, after
    end
    return false, after
end

local function convertCurrency(inventory, destination, mode, bundleCount)
    local isBundle = mode == "bundle"
    local addType = isBundle and Currency.BUNDLE_TYPE or Currency.MONEY_TYPE
    local addQty = isBundle and bundleCount or (bundleCount * Currency.BUNDLE_VALUE)
    local removeType = isBundle and Currency.MONEY_TYPE or Currency.BUNDLE_TYPE
    local auditID = Audit and Audit.Begin and Audit.Begin(mode) or nil
    local snapshot = Currency.Snapshot(inventory, { recursive = true, includeItems = true })
    I.auditSnapshot(auditID, mode .. ".before", snapshot)

    local target = destination or inventory
    local targetBefore = target == inventory and snapshot
        or Currency.Snapshot(target, { recursive = true, includeItems = true })
    local added, addReason, entries = Currency.AddType(target, addType, addQty, auditID)
    if not added then
        I.auditRecord(auditID, mode .. ".failed", { reason = addReason })
        return false, addReason or "physical_add_failed"
    end
    if not verifyReplacement(target, targetBefore, addType, addQty) then
        local safe = rollbackConversion(entries, nil)
        I.auditRecord(auditID, mode .. ".add_verify_failed", { safe = safe })
        return false, safe and "physical_add_unverified" or "rollback_failed"
    end
    local removed, reason, details = Currency.RemoveUnits(
        inventory, bundleCount * Currency.BUNDLE_VALUE, { fullType = removeType, auditID = auditID })
    if not removed then
        local safe = rollbackConversion(entries, details)
        I.auditRecord(auditID, mode .. ".rollback", { reason = reason, safe = safe })
        return false, safe and reason or "rollback_failed"
    end
    local after = Currency.Snapshot(inventory, { recursive = true, includeItems = true })
    I.auditSnapshot(auditID, mode .. ".after", after)
    if not conversionMatches(snapshot, after, mode, bundleCount, target == inventory) then
        local safe = rollbackConversion(entries, details)
        I.auditRecord(auditID, mode .. ".verify_failed", { safe = safe })
        return false, safe and "verification_failed" or "rollback_failed"
    end
    I.auditRecord(auditID, mode .. ".complete", { bundles = bundleCount })
    return true, isBundle and "bundled" or "unbundled", {
        bundles = bundleCount, loose = bundleCount * Currency.BUNDLE_VALUE, added = entries,
    }
end

function Currency.BundleLoose(inventory, destination)
    local snapshot = Currency.Snapshot(inventory, { recursive = true, includeItems = true })
    local bundleCount = math.floor(snapshot.loose / Currency.BUNDLE_VALUE)
    if bundleCount < 1 then return false, "insufficient_loose_currency" end
    return convertCurrency(inventory, destination, "bundle", bundleCount)
end

function Currency.Unbundle(inventory, destination)
    local snapshot = Currency.Snapshot(inventory, { recursive = true, includeItems = true })
    if snapshot.bundles < 1 then return false, "no_bundles" end
    return convertCurrency(inventory, destination, "unbundle", snapshot.bundles)
end

function Currency.TransferUnits(sourceInventory, destinationContainer, units, options)
    local removed, reason, details = Currency.RemoveUnits(sourceInventory, units, options)
    if not removed then return false, reason end
    local added, addReason, addedItems = Currency.AddUnits(destinationContainer, units)
    if not added then
        local restored = I.restoreDetails(details)
        return false, restored and (addReason or "physical_add_failed") or "rollback_failed"
    end
    return true, "transferred", { units = units, added = addedItems }
end

return Currency
