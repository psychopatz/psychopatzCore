-- Built-in Capability Catalog for PsychopatzCore.
-- Self-registering capability descriptor & pack catalog backed by PC_Registry.
-- Downstream mods and expansions can register new lazy capabilities via
-- Catalog.DefineDescriptor(desc) or PsychopatzCore.Kernel.RegisterCapability(desc).

local Contract = require "PsychopatzCore/Kernel/PC_CapabilityContract"
local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"

local Catalog = {
    descriptors = {},
    packs = {},
}
Catalog.NormalizeCapabilities = Channel.NormalizeCapabilities
Catalog.ResolveForContext = Channel.ResolveForContext
Catalog.HasCapabilityInSet = Channel.HasCapabilityInSet

Catalog.DescriptorRegistry = PC_Registry.GetOrCreate("PsychopatzCore.Capabilities", {
    onDuplicate = "replace",
    orderBy = "id_asc",
    validate = function(desc)
        return Contract.ValidateDescriptor(desc)
    end,
    indexes = {
        domain = "domain",
    },
})

Catalog.PackRegistry = PC_Registry.GetOrCreate("PsychopatzCore.CapabilityPacks", {
    onDuplicate = "replace",
    orderBy = "id_asc",
    validate = function(pack)
        return Contract.ValidatePack(pack)
    end,
})

local function addDescriptor(desc)
    local ok, err = Contract.ValidateDescriptor(desc)
    if not ok then
        error("Invalid descriptor '" .. tostring(desc and desc.id) .. "': " .. tostring(err))
    end
    Catalog.descriptors[desc.id] = desc
    Catalog.DescriptorRegistry:Register(desc.id, desc, { owner = desc.owner or "PsychopatzCore" })
    return true
end

local function addPack(pack)
    local ok, err = Contract.ValidatePack(pack)
    if not ok then
        error("Invalid pack '" .. tostring(pack and pack.id) .. "': " .. tostring(err))
    end
    Catalog.packs[pack.id] = pack
    Catalog.PackRegistry:Register(pack.id, pack, { owner = pack.owner or "PsychopatzCore" })
    return true
end

Catalog.DefineDescriptor = addDescriptor
Catalog.DefinePack = addPack

local registerCoreRuntime = require "PsychopatzCore/Kernel/Catalog/PC_Cap_CoreRuntime"
local registerSocialAndActors = require "PsychopatzCore/Kernel/Catalog/PC_Cap_SocialAndActors"
local registerWorldAndTools = require "PsychopatzCore/Kernel/Catalog/PC_Cap_WorldAndTools"
registerCoreRuntime(addDescriptor)
registerSocialAndActors(addDescriptor)
registerWorldAndTools(addDescriptor)

-- Convenience Adopter Packs
addPack({
    id = "pack.trading_common",
    capabilities = {
        "core.runtime",
        "core.inventory",
        "core.currency",
        "core.actors",
        "core.travel",
        "core.conversation",
        "core.debug",
    },
})

addPack({
    id = "pack.trading_abstract",
    capabilities = {
        "core.runtime",
        "core.inventory",
        "core.currency",
        "core.actors",
        "core.travel",
        "core.conversation",
        "core.debug",
        "core.radio_device_state",
        "core.radio_os",
    },
})

addPack({
    id = "pack.trading_hoomans",
    capabilities = {
        "core.runtime",
        "core.inventory",
        "core.currency",
        "core.actors",
        "core.travel",
        "core.conversation",
        "core.debug",
        "core.radio_device_state",
        "core.radio_os",
        "core.debug_hub",
        "core.teleport",
    },
})

return Catalog
