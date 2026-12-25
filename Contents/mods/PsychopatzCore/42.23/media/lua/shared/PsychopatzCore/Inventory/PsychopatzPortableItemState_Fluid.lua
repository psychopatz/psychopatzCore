-- Fluid catalog, capture, apply, and copy helpers for PsychopatzPortableItemState.
local Role = {}

function Role.attach(Portable)
    local I = Portable.Internal
    local PC_Util = I.PC_Util
    local Util = I.Util
    local Defaults = I.Defaults
    local EPSILON = I.EPSILON
    local MAX_FLUIDS = I.MAX_FLUIDS
    local fluidCatalog = nil
    local activePrimaryFluidType = nil

    local function fluidName(fluid)
        local name = Util.call(fluid, "getFluidTypeString") or Util.call(fluid, "getFluidType")
        if name == nil then return nil end
        name = tostring(name)
        return name ~= "" and name or nil
    end

    local function allFluids()
        local fluidClass = rawget(_G, "Fluid")
        if fluidCatalog then return fluidCatalog end
        if not fluidClass or type(fluidClass.getAllFluids) ~= "function" then return {} end
        local ok, values = pcall(fluidClass.getAllFluids)
        if not ok then return {} end
        values = Util.javaList(values)
        if #values > 0 then fluidCatalog = values end
        return values
    end

    local function compareFluids(left, right)
        local primaryType = activePrimaryFluidType
        if left.type == primaryType then return right.type ~= primaryType end
        if right.type == primaryType then return false end
        return tostring(left.type) < tostring(right.type)
    end

    local function sortFluids(entries, primaryType)
        activePrimaryFluidType = primaryType
        PC_Util.sort(entries, compareFluids)
        activePrimaryFluidType = nil
    end

    function I.copyFluidEntries(entries, typeLimit)
        local output = {}
        if type(entries) ~= "table" then return output end
        for i = 1, math.min(#(entries or {}), MAX_FLUIDS) do
            local entry = entries[i]
            local fluidType = type(entry) == "table" and I.boundedString(entry.type, typeLimit) or nil
            local amount = type(entry) == "table" and I.finiteNumber(entry.amount) or nil
            if fluidType and amount and amount >= 0 then
                output[#output + 1] = { type = fluidType, amount = amount }
            end
        end
        return output
    end

    local function resolveFluid(name)
        local fluidClass = rawget(_G, "Fluid")
        local fluidTypeClass = rawget(_G, "FluidType")
        local normalized = tostring(name or "")
        if normalized == "" then return nil end
        if fluidClass and type(fluidClass.Get) == "function" then
            local ok, fluid = pcall(fluidClass.Get, normalized)
            if ok and fluid then return fluid end
        end
        if fluidTypeClass and type(fluidTypeClass.FromNameLower) == "function" then
            local ok, fluid = pcall(fluidTypeClass.FromNameLower, string.lower(normalized))
            if ok and fluid and fluidClass and type(fluidClass.Get) == "function" then
                ok, fluid = pcall(fluidClass.Get, fluid)
                if ok and fluid then return fluid end
            end
        end
        return nil
    end

    local function clearContainer(container)
        local _, ok = Util.call(container, "Empty", false)
        if ok then return true end
        local amount = I.finiteNumber(Util.call(container, "getAmount")) or 0
        if amount <= EPSILON then return true end
        _, ok = Util.call(container, "removeFluid", amount)
        return ok
    end

    local function restoreFlag(container, methodName, value)
        if value == nil then return true end
        local _, ok = Util.call(container, methodName, value == true)
        return ok
    end

    function Portable.CaptureFluid(item)
        local container = Util.call(item, "getFluidContainer")
        if not container then return nil end

        local state = {
            fluidAmount = I.finiteNumber(I.methodValue(container, "getAmount", 0)) or 0,
            fluidCapacity = I.finiteNumber(I.methodValue(container, "getCapacity")),
            fluidInputLocked = I.methodValue(container, "isInputLocked") == true,
            fluidCanPlayerEmpty = I.methodValue(container, "canPlayerEmpty"),
            fluidRainCatcher = I.finiteNumber(I.methodValue(container, "getRainCatcher")),
            fluids = {},
        }
        local primaryType = fluidName(I.methodValue(container, "getPrimaryFluid"))
        state.fluidPrimaryType = primaryType

        local entries
        local fluids = allFluids()
        for i = 1, #fluids do
            local fluid = fluids[i]
            local name = fluidName(fluid)
            local amount = I.finiteNumber(Util.call(container, "getSpecificFluidAmount", fluid))
            if name and amount and amount > EPSILON then
                entries = entries or {}
                if #entries < MAX_FLUIDS then
                    entries[#entries + 1] = { type = name, amount = amount }
                end
            end
        end
        entries = entries or {}
        sortFluids(entries, primaryType)

        if #entries == 0 and primaryType and state.fluidAmount > EPSILON then
            entries[1] = { type = primaryType, amount = state.fluidAmount }
        end
        state.fluids = entries
        return state
    end

    function Portable.RefreshFluidCatalog()
        fluidCatalog = nil
        return allFluids()
    end

    function Portable.ApplyFluid(item, state)
        local container = Util.call(item, "getFluidContainer")
        if not container then return false, "fluid_container_unavailable" end

        local fullType = Util.call(item, "getFullType") or item and (item.fullType or item.type)
        local nativeDefault = Portable.CaptureFluid(item)
        local _, resolved = Defaults.Resolve(fullType)
        local effectiveState
        if resolved then
            effectiveState = Defaults.Apply(fullType, state)
        elseif nativeDefault then
            effectiveState = Defaults.Apply(fullType, state, { defaults = nativeDefault })
        else
            effectiveState = type(state) == "table" and state or {}
        end
        local entries = I.copyFluidEntries(effectiveState.fluids)
        local expectedAmount = I.finiteNumber(effectiveState.fluidAmount) or 0
        local capacity = I.finiteNumber(effectiveState.fluidCapacity)
        local inputLocked = effectiveState.fluidInputLocked
        local canPlayerEmpty = effectiveState.fluidCanPlayerEmpty

        if #entries == 0 and effectiveState
            and (effectiveState.fluidPrimaryType or effectiveState.fluidType)
            and expectedAmount > EPSILON
        then
            entries[1] = {
                type = tostring(effectiveState.fluidPrimaryType or effectiveState.fluidType),
                amount = expectedAmount,
            }
        end
        local _, ok
        if capacity and capacity > 0 then
            _, ok = Util.call(container, "setCapacity", capacity)
            if not ok then return false, "fluid_capacity_restore_failed" end
        end

        local oldInputLocked = I.methodValue(container, "isInputLocked")
        local oldCanPlayerEmpty = I.methodValue(container, "canPlayerEmpty")
        local function fail(reason)
            restoreFlag(container, "setCanPlayerEmpty", I.chooseValue(canPlayerEmpty, oldCanPlayerEmpty))
            restoreFlag(container, "setInputLocked", I.chooseValue(inputLocked, oldInputLocked))
            return false, reason
        end
        _, ok = Util.call(container, "setInputLocked", false)
        if not ok and oldInputLocked ~= nil then return fail("fluid_unlock_failed") end
        _, ok = Util.call(container, "setCanPlayerEmpty", true)
        if not ok and oldCanPlayerEmpty ~= nil then return fail("fluid_open_failed") end
        if not clearContainer(container) then return fail("fluid_clear_failed") end

        local resolvedFluids = {}
        for i = 1, #entries do
            local entry = entries[i]
            local fluid = resolveFluid(entry.type)
            if not fluid then return fail("fluid_type_unavailable") end
            resolvedFluids[i] = fluid
            _, ok = Util.call(container, "addFluid", fluid, entry.amount)
            if not ok then return fail("fluid_add_failed") end
        end

        if expectedAmount > EPSILON then
            _, ok = Util.call(container, "adjustAmount", expectedAmount)
            if not ok then return fail("fluid_amount_restore_failed") end
        end
        local actualAmount = I.finiteNumber(Util.call(container, "getAmount")) or 0
        if math.abs(actualAmount - expectedAmount) > 0.0001 then
            return fail("fluid_amount_mismatch")
        end
        for i = 1, #entries do
            local componentAmount = I.finiteNumber(Util.call(container, "getSpecificFluidAmount", resolvedFluids[i]))
            if componentAmount and math.abs(componentAmount - entries[i].amount) > 0.0001 then
                return fail("fluid_component_mismatch")
            end
        end

        if effectiveState and effectiveState.fluidRainCatcher ~= nil then
            _, ok = Util.call(container, "setRainCatcher", I.finiteNumber(effectiveState.fluidRainCatcher) or 0)
            if not ok then return false, "fluid_rain_catcher_restore_failed" end
        end
        if not restoreFlag(container, "setCanPlayerEmpty", I.chooseValue(canPlayerEmpty, oldCanPlayerEmpty)) then
            return false, "fluid_open_state_restore_failed"
        end
        if not restoreFlag(container, "setInputLocked", I.chooseValue(inputLocked, oldInputLocked)) then
            return false, "fluid_lock_state_restore_failed"
        end
        return true
    end

    function Portable.CopyFluidState(state)
        if type(state) ~= "table" then return nil end
        local output = {}
        local primaryType = state.fluidPrimaryType or state.fluidType
        local entries = I.copyFluidEntries(state.fluids)
        local fields = {
            "fluidAmount", "fluidCapacity", "fluidInputLocked", "fluidCanPlayerEmpty", "fluidRainCatcher",
        }
        for i = 1, #fields do
            local key = fields[i]
            if state[key] ~= nil then output[key] = state[key] end
        end
        if primaryType then output.fluidPrimaryType = tostring(primaryType) end
        if #entries > 0 then output.fluids = entries end
        return output
    end
end

return Role
