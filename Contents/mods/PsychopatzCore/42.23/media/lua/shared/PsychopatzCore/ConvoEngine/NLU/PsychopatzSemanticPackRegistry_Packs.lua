-- Pack registration, unregistration, zero-copy Peek* queries, and diagnostics
-- for PsychopatzSemanticPackRegistry (Boy-Scout <= 350 LOC slice).
-- Kahlua2-safe Lua 5.1; PC_Util.sort with static comparators.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"

local PacksSlice = {}

function PacksSlice.attach(PackRegistry, bumpRevision)
    function PackRegistry.RegisterPack(spec)
        if type(spec) ~= "table" then return nil, "pack_spec_required" end
        local packID = spec.id
        if type(packID) ~= "string" or packID == "" then return nil, "pack_id_required" end
        if type(spec.ownerModID) ~= "string" or spec.ownerModID == "" then return nil, "pack_owner_required" end

        if PackRegistry.Packs[packID] then
            PackRegistry.UnregisterPack(packID)
        end

        local pack = {
            id = packID,
            ownerModID = spec.ownerModID,
            version = tonumber(spec.version) or 1,
            capabilitiesRequired = Util.clone(spec.capabilitiesRequired or {}),
            metadata = Util.clone(spec.metadata or {}),
            registeredConcepts = {},
            registeredSpeechActs = {},
            registeredPatterns = {},
            registeredActionProviders = {},
            registeredDialogueBlocks = {},
            onRegister = spec.onRegister,
            onUnregister = spec.onUnregister,
        }

        local Semantics = PsychopatzCore.ConvoEngine.NLU

        if type(spec.concepts) == "table" and Semantics and Semantics.Registry then
            for i = 1, #spec.concepts do
                local conceptDef = spec.concepts[i]
                if type(conceptDef) == "table" then
                    conceptDef.owner = packID
                    local registered = Semantics.Registry.RegisterConcept(conceptDef)
                    if registered and conceptDef.id then
                        pack.registeredConcepts[#pack.registeredConcepts + 1] = conceptDef.id
                    end
                end
            end
        end

        if type(spec.speechActs) == "table" and Semantics and Semantics.Registry then
            for i = 1, #spec.speechActs do
                local actEntry = spec.speechActs[i]
                if type(actEntry) == "table" then
                    local def = actEntry.definition or actEntry
                    local meta = actEntry.metadata or {}
                    meta.owner = packID
                    local registered = Semantics.Registry.RegisterSpeechAct(def, meta)
                    local actID = type(def) == "string" and def or (type(def) == "table" and def.id)
                    if registered and actID then
                        pack.registeredSpeechActs[#pack.registeredSpeechActs + 1] = actID
                    end
                end
            end
        end

        if type(spec.patterns) == "table" and Semantics and Semantics.Registry then
            for i = 1, #spec.patterns do
                local patternDef = spec.patterns[i]
                if type(patternDef) == "table" then
                    patternDef.owner = packID
                    if #pack.capabilitiesRequired > 0 and not patternDef.capabilitiesRequired then
                        patternDef.capabilitiesRequired = Util.clone(pack.capabilitiesRequired)
                    end
                    local registered = Semantics.Registry.RegisterPattern(patternDef)
                    if registered and patternDef.id then
                        pack.registeredPatterns[#pack.registeredPatterns + 1] = patternDef.id
                    end
                end
            end
        end

        if type(spec.actionProviders) == "table" then
            for i = 1, #spec.actionProviders do
                local provSpec = spec.actionProviders[i]
                if type(provSpec) == "table" then
                    local copy = Util.clone(provSpec)
                    copy.ownerModID = copy.ownerModID or spec.ownerModID
                    copy.packID = packID
                    copy.collect = provSpec.collect
                    local registered = PackRegistry.RegisterActionProvider(copy)
                    if registered then
                        pack.registeredActionProviders[#pack.registeredActionProviders + 1] = copy.id
                    end
                end
            end
        end

        if type(spec.contextResolvers) == "table" and Semantics and Semantics.Context then
            for i = 1, #spec.contextResolvers do
                local res = spec.contextResolvers[i]
                if type(res) == "table" and res.id and res.resolver then
                    Semantics.Context.RegisterResolver(res.id, res.resolver, res.priority)
                end
            end
        end

        if type(spec.flavors) == "table" and PsychopatzCore.SocialFlavor then
            for i = 1, #spec.flavors do
                local flav = spec.flavors[i]
                if type(flav) == "table" and flav.id and flav.definition then
                    PsychopatzCore.SocialFlavor.Register(flav.id, flav.definition)
                end
            end
        end

        if type(spec.dialogueBlocks) == "table" then
            for key, blockSpec in pairs(spec.dialogueBlocks) do
                if type(blockSpec) == "table" then
                    local copy = Util.clone(blockSpec)
                    copy.id = copy.id or tostring(key)
                    copy.ownerModID = copy.ownerModID or spec.ownerModID
                    copy.packID = packID
                    if #pack.capabilitiesRequired > 0 and not copy.capabilitiesRequired then
                        copy.capabilitiesRequired = Util.clone(pack.capabilitiesRequired)
                    end
                    local registered = PackRegistry.RegisterDialogueBlock(copy)
                    if registered then
                        pack.registeredDialogueBlocks[#pack.registeredDialogueBlocks + 1] = copy.id
                    end
                end
            end
        end

        if type(spec.onRegister) == "function" then
            PC_Util.safeBoundary("PackRegistry.onRegister:" .. packID, spec.onRegister, pack)
        end

        PackRegistry.Packs[packID] = pack
        bumpRevision()
        return Util.clone(pack)
    end

    function PackRegistry.UnregisterPack(packID)
        local pack = PackRegistry.Packs[packID]
        if not pack then return false, "pack_not_found" end

        local provs = pack.registeredActionProviders or {}
        for i = 1, #provs do PackRegistry.UnregisterActionProvider(provs[i]) end
        local blocks = pack.registeredDialogueBlocks or {}
        for i = 1, #blocks do PackRegistry.UnregisterDialogueBlock(blocks[i]) end

        local Semantics = PsychopatzCore.ConvoEngine.NLU
        if Semantics and Semantics.Registry then
            local reg = Semantics.Registry
            local concepts = pack.registeredConcepts or {}
            for i = 1, #concepts do
                if reg.UnregisterConcept then reg.UnregisterConcept(concepts[i]) end
            end
            local acts = pack.registeredSpeechActs or {}
            for i = 1, #acts do
                if reg.UnregisterSpeechAct then reg.UnregisterSpeechAct(acts[i]) end
            end
            local pats = pack.registeredPatterns or {}
            for i = 1, #pats do
                if reg.UnregisterPattern then reg.UnregisterPattern(pats[i]) end
            end
            if reg.UnregisterByOwner then reg.UnregisterByOwner(packID) end
        end

        if type(pack.onUnregister) == "function" then
            PC_Util.safeBoundary("PackRegistry.onUnregister:" .. tostring(packID), pack.onUnregister, pack)
        end

        PackRegistry.Packs[packID] = nil
        bumpRevision()
        return true
    end

    -- Zero-copy read-only pack lookup for hot internal paths.
    function PackRegistry.PeekPack(packID)
        return PackRegistry.Packs[packID]
    end

    function PackRegistry.GetPack(packID)
        local pack = PackRegistry.Packs[packID]
        return pack and Util.clone(pack) or nil
    end

    function PackRegistry.PeekPacks(outBuffer)
        local reused = type(outBuffer) == "table"
        local output = reused and outBuffer or {}
        local count = 0
        for _, pack in pairs(PackRegistry.Packs) do
            count = count + 1
            output[count] = pack
        end
        if reused then
            for i = #output, count + 1, -1 do output[i] = nil end
        end
        if count > 1 then PC_Util.sort(output, PC_Util.compareIdAsc) end
        return output
    end

    function PackRegistry.ListPacks()
        local output = {}
        for _, pack in pairs(PackRegistry.Packs) do
            output[#output + 1] = Util.clone(pack)
        end
        PC_Util.sort(output, PC_Util.compareIdAsc)
        return output
    end

    function PackRegistry.GetDiagnostics()
        local packList = PackRegistry.ListPacks()
        local providerList = PackRegistry.ListActionProviders()
        local blockList = PackRegistry.ListDialogueBlocks()
        return {
            revision = PackRegistry.GetRevision(),
            packCount = #packList,
            packs = packList,
            actionProviderCount = #providerList,
            actionProviders = providerList,
            dialogueBlockCount = #blockList,
            dialogueBlocks = blockList,
        }
    end
end

return PacksSlice
