-- Actors, Travel, Inventory, Currency, Radio, Traits & ZombieKillDetector capabilities
-- Self-registering capability slice loaded by PC_CapabilityCatalog.
return function(addDescriptor)
-- 12. Actors
addDescriptor({
    id = "core.actors",
    domain = "Actors",
    roles = { shared = true, client = true, server = true },
    depends = { "core.deterministic_content" },
    load = function()
        return require "PsychopatzCore/Actors/PsychopatzActors"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Actors")
    end,
})

-- 13. Provider-neutral travel
addDescriptor({
    id = "core.travel",
    domain = "Travel",
    roles = { shared = true, client = true, server = true },
    depends = { "core.actors" },
    load = function()
        return require "PsychopatzCore/Travel/PsychopatzTravel"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Travel")
    end,
})

-- 14. Inventory
addDescriptor({
    id = "core.inventory",
    domain = "Inventory",
    roles = { shared = true, client = true, server = true },
    load = function()
        require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
        return require "PsychopatzCore/Inventory/PsychopatzInventory"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Inventory")
    end,
})

-- 14. Currency
addDescriptor({
    id = "core.currency",
    domain = "Economy",
    roles = { shared = true, client = true, server = true },
    load = function()
        require "PsychopatzCore/Compatibility/PsychopatzMoneyWeight"
        require "PsychopatzCore/Compatibility/PsychopatzCurrencyCategory"
        require "PsychopatzCore/Economy/PsychopatzMoneyBundler"
        return require "PsychopatzCore/Economy/PsychopatzCurrency"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Currency")
    end,
})

-- 15. Currency Server
addDescriptor({
    id = "core.currency_server",
    domain = "Economy",
    roles = { server = true },
    depends = { "core.currency" },
    load = function()
        require "PsychopatzCore/Economy/PsychopatzMoneyBundlerServer"
        return require "PsychopatzCore/Economy/PsychopatzCurrencyServer"
    end,
})

-- 16. Radio Device State
addDescriptor({
    id = "core.radio_device_state",
    domain = "Radio",
    roles = { shared = true, client = true, server = true },
    load = function()
        return require "PsychopatzCore/Radio/PC_RadioDeviceState"
    end,
    facade = function()
        return rawget(PsychopatzCore, "RadioDeviceState")
    end,
})

-- 17. Radio Channels
addDescriptor({
    id = "core.radio_channels",
    domain = "Radio",
    roles = { shared = true, client = true, server = true },
    depends = { "core.translation" },
    load = function()
        if not rawget(PsychopatzCore, "RadioFrequencies") then
            require "PsychopatzCore/Radio/RadioFrequencies/PsychopatzRadioFrequencies"
        end
        return rawget(PsychopatzCore, "CustomRadio") or require "PsychopatzCore/Radio/CustomChannels/PsychopatzCustomRadio"
    end,
    facade = function()
        return rawget(PsychopatzCore, "CustomRadio")
    end,
})

-- 18. Radio OS
addDescriptor({
    id = "core.radio_os",
    domain = "Radio",
    roles = { client = true },
    depends = { "core.radio_device_state" },
    load = function()
        return require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS"
    end,
    facade = function()
        return PsychopatzCore.RadioOS
    end,
})

-- 19. Traits
addDescriptor({
    id = "core.traits",
    domain = "Traits",
    roles = { shared = true, client = true, server = true },
    load = function()
        require "PsychopatzCore/Traits/PsychopatzTraitRegistry"
        return require "PsychopatzCore/Traits/PsychopatzTraitRecovery"
    end,
    activate = function(context)
        local Recovery = require "PsychopatzCore/Traits/PsychopatzTraitRecovery"
        if type(Recovery) == "table" and Recovery.Install then
            Recovery.Install()
        end
    end,
    deactivate = function(context)
        local Recovery = require "PsychopatzCore/Traits/PsychopatzTraitRecovery"
        if type(Recovery) == "table" and Recovery.Uninstall then
            Recovery.Uninstall()
        end
    end,
    facade = function()
        return rawget(PsychopatzCore, "Traits")
    end,
})

-- 20. Zombie Kill Detector
addDescriptor({
    id = "core.zombie_kill_detector",
    domain = "ZombieKillDetector",
    roles = { shared = true, client = true, server = true },
    load = function()
        return require "PsychopatzCore/ZombieKillDetector/PsychopatzZombieKillDetector"
    end,
    facade = function()
        return rawget(PsychopatzCore, "ZombieKillDetector")
    end,
})

end
