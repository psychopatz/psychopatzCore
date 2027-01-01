local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.core_performance_facial", function()
    local function makeFakeHumanVisual(opts)
        opts = opts or {}
        local visuals = {}
        local headBlood = tonumber(opts.headBlood) or 0
        local headDirt = tonumber(opts.headDirt) or 0
        local hv = {
            _visuals = visuals,
            isZombie = function() return opts.isZombie == true end,
            isSkeleton = function() return opts.isSkeleton == true end,
            getSkinTexture = function() return opts.skinTexture or "MaleBody01" end,
            getSkinTextureIndex = function() return tonumber(opts.toneIndex) or 0 end,
            getBlood = function(_, part) return part == "Head" and headBlood or 0 end,
            getDirt = function(_, part) return part == "Head" and headDirt or 0 end,
            getBodyVisuals = function()
                return {
                    size = function() return #visuals end,
                    get = function(_, idx) return visuals[idx + 1] end,
                }
            end,
            addBodyVisualFromItemType = function(_, itemType)
                local iv = {
                    _itemType = itemType,
                    _baseTexture = -1,
                    _textureChoice = -1,
                    _blood = {},
                    _dirt = {},
                    getItemType = function(self) return self._itemType end,
                    getBaseTexture = function(self) return self._baseTexture end,
                    setBaseTexture = function(self, v) self._baseTexture = v end,
                    getTextureChoice = function(self) return self._textureChoice end,
                    setTextureChoice = function(self, v) self._textureChoice = v end,
                    setBlood = function(self, p, v) self._blood[p] = v end,
                    setDirt = function(self, p, v) self._dirt[p] = v end,
                }
                visuals[#visuals + 1] = iv
                return iv
            end,
            removeBodyVisualFromItemType = function(_, itemType)
                for i = #visuals, 1, -1 do
                    if visuals[i]._itemType == itemType then
                        return table.remove(visuals, i)
                    end
                end
                return nil
            end,
        }
        return hv
    end

    local function makeFakeWorldBody(opts)
        opts = opts or {}
        local hv = makeFakeHumanVisual(opts)
        local dead = opts.dead == true
        local asleep = opts.asleep == true
        local wornList = opts.worn or {}
        local textureUpdates = 0
        local modelResets = 0
        local playedSounds = {}
        local nextHandle = 400
        local emitter = {
            setParameterValueByName = function() end,
        }
        local body = {
            _hv = hv,
            _setDead = function(v) dead = v == true end,
            _setAsleep = function(v) asleep = v == true end,
            _textureUpdates = function() return textureUpdates end,
            _modelResets = function() return modelResets end,
            _playedSounds = playedSounds,
            isFemale = function() return opts.isFemale == true end,
            isDead = function() return dead end,
            isAsleep = function() return asleep end,
            hasActiveModel = function() return opts.activeModel ~= false end,
            getHumanVisual = function() return hv end,
            getX = function() return tonumber(opts.x) or 0 end,
            getY = function() return tonumber(opts.y) or 0 end,
            getModData = function() return { PNC_UUID = opts.uuid or "npc-face-1" } end,
            getEmitter = function() return emitter end,
            playSoundLocal = function(_, alias)
                nextHandle = nextHandle + 1
                playedSounds[#playedSounds + 1] = alias
                return nextHandle
            end,
            getWornItems = function()
                return {
                    size = function() return #wornList end,
                    get = function(_, idx)
                        local entry = wornList[idx + 1]
                        return {
                            getLocation = function() return entry.location or "" end,
                            getItem = function()
                                return {
                                    getFullType = function() return entry.fullType or "" end,
                                    getItemType = function() return entry.fullType or "" end,
                                    getBodyLocation = function() return entry.location or "" end,
                                }
                            end,
                        }
                    end,
                }
            end,
            postUpdateModelTextures = function() textureUpdates = textureUpdates + 1 end,
            resetModelNextFrame = function() modelResets = modelResets + 1 end,
        }
        return body
    end

    T.test("catalog_covers_all_12_canonical_feelings_and_byte_safe_indices", function()
        T.addPackagePaths()
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local Catalog = require("PsychopatzCore/Performance/PsychopatzFacialCatalog")

        T.equal(#Feeling.CANONICAL, 12, "12 canonical feelings exist")
        for i = 1, #Feeling.CANONICAL do
            local fid = Feeling.CANONICAL[i]
            local spec = Catalog.FEELINGS[fid]
            T.truthy(spec ~= nil, "facial catalog defines feeling " .. fid)
            local uIdx = Catalog.GetTextureIndex("upper", spec.upper, 4)
            local mIdx = Catalog.GetTextureIndex("mouth", spec.restingMouth, 4)
            local hIdx = Catalog.GetTextureIndex("mouth", spec.speakHalf, 4)
            local wIdx = Catalog.GetTextureIndex("mouth", spec.speakWide, 4)
            T.truthy(uIdx ~= nil and uIdx <= 126, "upper texture index byte-safe for " .. fid)
            T.truthy(mIdx ~= nil and mIdx <= 126, "resting mouth index byte-safe for " .. fid)
            T.truthy(hIdx ~= nil and hIdx <= 126, "speakHalf index byte-safe for " .. fid)
            T.truthy(wIdx ~= nil and wIdx <= 126, "speakWide index byte-safe for " .. fid)
        end

        T.equal(Catalog.GetTextureIndex("upper", "calm", 0), 0, "calm tone 0 -> 0")
        T.equal(Catalog.GetTextureIndex("upper", "calm", 4), 4, "calm tone 4 -> 4")
        T.equal(Catalog.GetTextureIndex("blink", "squeeze", 2), 7, "squeeze tone 2 -> 7")
        T.equal(Catalog.GetItemType(false, "mouth"), "Base.PC_M_FaceMouth", "male mouth item")
        T.equal(Catalog.GetItemType(true, "upper"), "Base.PC_F_FaceUpper", "female upper item")
    end)

    T.test("emotive_cadence_stage_silence_and_reflex_micro_sequences", function()
        T.addPackagePaths()
        local Cadence = require("PsychopatzCore/Performance/PsychopatzFacialCadence")
        local Packs = require("PsychopatzCore/Performance/PsychopatzFacialPacks")

        local happySched = Cadence.BuildSpeechSchedule("*grins warmly* Hey, we made it!", {
            feeling = "happy",
            intensity = "moderate",
            wordsPerSec = 15,
        })
        T.equal(happySched.restingMouth, "smile", "happy rests on smile")
        T.truthy(happySched.tokens[1].stage == true, "stage direction token detected")
        local mStage, _, _, isStage = Cadence.SampleSpeech(happySched, 10)
        T.equal(mStage, "smile", "stage direction holds resting smile without flapping")
        T.truthy(isStage == true, "stage flag reported")

        local angrySched = Cadence.BuildSpeechSchedule("Get back now!", {
            feeling = "angry",
            intensity = "strong",
            wordsPerSec = 15,
        })
        local sawShout = false
        for i = 1, #angrySched.tokens do
            for b = 1, #angrySched.tokens[i].beats do
                if angrySched.tokens[i].beats[b].mouth == "shout" then sawShout = true end
            end
        end
        T.truthy(sawShout, "strong angry speech uses shout mouth shape")

        -- Multi-beat sneeze reflex: inhale (afraid/gasp) -> achoo (disgust/squeeze/sneeze) -> recover
        local sneeze = Packs.GetReflex("sneeze")
        T.truthy(sneeze ~= nil, "sneeze reflex registered")
        local u1, b1, m1, d1 = Cadence.SampleReflex(sneeze, 50)
        T.equal(u1, "afraid", "sneeze beat 1 upper")
        T.equal(b1, nil, "sneeze beat 1 open eyes")
        T.equal(m1, "gasp", "sneeze beat 1 inhale gasp")
        T.equal(d1, false, "sneeze beat 1 active")

        local u2, b2, m2, d2 = Cadence.SampleReflex(sneeze, 400)
        T.equal(u2, "disgust", "sneeze beat 2 upper")
        T.equal(b2, "squeeze", "sneeze beat 2 tight squeeze eyes")
        T.equal(m2, "sneeze", "sneeze beat 2 sneeze mouth")
        T.equal(d2, false, "sneeze beat 2 active")

        local _, _, _, dEnd = Cadence.SampleReflex(sneeze, 2000)
        T.equal(dEnd, true, "sneeze finishes cleanly")
    end)

    T.test("packs_registry_occlusion_makeup_and_custom_pack_override", function()
        T.addPackagePaths()
        local Packs = require("PsychopatzCore/Performance/PsychopatzFacialPacks")

        local gasMaskBody = makeFakeWorldBody({
            worn = { { location = "MaskFull", fullType = "Base.Hat_GasMask" } },
        })
        local occMask = Packs.InspectOcclusion(gasMaskBody)
        T.equal(occMask.mouthOccluded, true, "gas mask occludes mouth")
        T.equal(occMask.eyesOccluded, false, "gas mask keeps eyes visible")

        local resMask = Packs.ResolveOverlays({
            isFemale = false, toneIndex = 1, upper = "angry", blink = "blink", mouth = "shout", occlusion = occMask,
        })
        T.truthy(resMask.upper ~= nil, "upper still resolves with gas mask")
        T.truthy(resMask.mouth == nil, "mouth skipped when occluded by gas mask")

        local lipsBody = makeFakeWorldBody({
            worn = { { location = "MakeUp_Lips", fullType = "Base.MakeUp_LipsRed" } },
        })
        local occLips = Packs.InspectOcclusion(lipsBody)
        T.equal(occLips.hasLipMakeup, true, "MAKE_UP_LIPS detected")
        local resLips = Packs.ResolveOverlays({
            isFemale = true, toneIndex = 0, upper = "happy", blink = nil, mouth = "smile", occlusion = occLips,
        })
        T.equal(resLips.mouth.preferWornSlot, true, "lipstick marks mouth for MAKE_UP_LIPS+1 slot")

        -- Self-registering custom pack override
        Packs.RegisterPack("test.custom_face_pack", {
            priority = 95,
            canHandle = function(ctx) return ctx.toneIndex == 3 end,
            resolve = function()
                return { upper = { itemType = "Custom.Upper", textureIndex = 0 } }
            end,
        }, { owner = "test_mod" })
        local customRes, packId = Packs.ResolveOverlays({ isFemale = false, toneIndex = 3, upper = "calm" })
        T.equal(packId, "test.custom_face_pack", "custom pack wins by priority")
        T.equal(customRes.upper.itemType, "Custom.Upper", "custom pack item returned")
        Packs.PackRegistry:Unregister("test.custom_face_pack")
    end)

    T.test("world_body_fast_path_blits_blood_lod_cap_death_cleanup_and_voice_hook", function()
        T.addPackagePaths()
        local prevBlood = _G.BloodBodyPartType
        local prevGetPlayer = _G.getPlayer
        local prevGetSpecificPlayer = _G.getSpecificPlayer
        _G.BloodBodyPartType = { Head = "Head" }

        local playerStub = { getX = function() return 0 end, getY = function() return 0 end }
        _G.getPlayer = function() return playerStub end
        _G.getSpecificPlayer = function() return playerStub end

        local Facial = require("PsychopatzCore/Performance/PsychopatzPerformanceFacial")
        local FacialSettings = require("PsychopatzCore/UI/PsychopatzFacialSettings")
        local Playback = require("PsychopatzCore/Voice/PsychopatzVoicePlayback")
        local RuntimeReset = require("PsychopatzCore/ConvoEngine/ConvoRuntimeReset")
        Facial.Reset()
        Playback.Reset()
        Facial.EnsureHooks()
        FacialSettings.Set("enabled", true, false)
        FacialSettings.Set("portraitFaces", true, false)
        FacialSettings.Set("worldNpcFaces", true, false)
        FacialSettings.Set("playerFace", true, false)

        -- Register managed-body ownership guard (mimicking ProjectHoomans PNC.Core.IsManagedNPCBody)
        Facial.RegisterManagedBodyGuard("test_mod_npcs", function(body)
            return type(body) == "table" and body._isManagedModNPC == true
        end)

        -- 0. Strict self-contained isolation: unmanaged third-party/vanilla NPCs are rejected!
        local thirdPartyNpc = makeFakeWorldBody({ x = 1, y = 1, toneIndex = 0 })
        local okUnm, reasonUnm = Facial.IsEligibleWorldBody(thirdPartyNpc)
        T.equal(okUnm, false, "unmanaged/third-party NPC rejected by ownership guard")
        T.equal(reasonUnm, "unmanaged_body", "rejection reason is unmanaged_body")
        T.equal(Facial.StartBodySpeech(thirdPartyNpc, "Bandit line!", { now = 1000 }), false, "StartBodySpeech blocks unmanaged NPC")
        T.equal(Facial.TriggerBodyReflex(thirdPartyNpc, "sneeze", { now = 1000 }), false, "TriggerBodyReflex blocks unmanaged NPC")
        T.equal(#thirdPartyNpc._hv._visuals, 0, "unmanaged NPC never receives PC_Face bodyVisuals")

        -- 1. Speaking managed world NPC uses postUpdateModelTextures (0 resetModelNextFrame), copies head blood/dirt
        local npc1 = makeFakeWorldBody({ x = 2, y = 1, toneIndex = 2, headBlood = 0.65, headDirt = 0.3 })
        local npc2 = makeFakeWorldBody({ x = 3, y = 0, toneIndex = 0 })
        local npc3 = makeFakeWorldBody({ x = 4, y = 0, toneIndex = 1 })
        local farNpc = makeFakeWorldBody({ x = 25, y = 0, toneIndex = 0 })
        npc1._isManagedModNPC = true
        npc2._isManagedModNPC = true
        npc3._isManagedModNPC = true
        farNpc._isManagedModNPC = true

        Facial.StartBodySpeech(npc1, "Stay back!", { feeling = "angry", intensity = "strong", now = 1000 })
        Facial.StartBodySpeech(npc2, "Over here!", { feeling = "happy", now = 1000 })
        Facial.StartBodySpeech(npc3, "Watch out!", { feeling = "afraid", now = 1000 })
        Facial.StartBodySpeech(farNpc, "Too far away!", { feeling = "calm", now = 1000 })

        -- Tick enforces MAX_WORLD_FACE_UPDATES_PER_FRAME = 2 and distance LOD (> 10 tiles skipped)
        local blits = Facial.Tick(1050)
        T.equal(blits, 2, "world tick caps at 2 GPU blits per frame")
        T.equal(farNpc._textureUpdates(), 0, "NPC beyond 10 tiles skipped by distance LOD")
        T.equal(npc1._modelResets(), 0, "never calls expensive resetModelNextFrame when postUpdateModelTextures exists")

        -- Next frame picks up deferred 3rd speaker
        Facial.Tick(1120)
        T.truthy(npc1._textureUpdates() >= 1, "npc1 updated via postUpdateModelTextures")
        T.truthy(npc2._textureUpdates() >= 1, "npc2 updated via postUpdateModelTextures")
        T.truthy(npc3._textureUpdates() >= 1, "deferred npc3 updated on next frame")

        -- Verify Head blood/dirt copied onto bodyVisual overlay
        local foundBlood = false
        for i = 1, #npc1._hv._visuals do
            if npc1._hv._visuals[i]._blood.Head == 0.65 and npc1._hv._visuals[i]._dirt.Head == 0.3 then
                foundBlood = true
            end
        end
        T.truthy(foundBlood, "Head blood and dirt mirrored onto facial bodyVisual")

        -- 2. VoicePlayback automatically fires sneeze reflex on live managed body
        local sneezeNpc = makeFakeWorldBody({ x = 1, y = 1, uuid = "npc-sneeze" })
        sneezeNpc._isManagedModNPC = true
        Playback.PlayLocal(sneezeNpc, "respiratory.sneeze_heavy", { actorID = "npc-sneeze", now = 2000 })
        local mAfter = Facial.GetMetrics()
        T.truthy(mAfter.reflexesTriggered >= 1, "VoicePlayback respiratory.sneeze_heavy auto-triggered facial reflex")

        -- 3. Death strips all PC_Face* bodyVisuals cleanly
        npc1._setDead(true)
        Facial.SetBodyFeeling(npc1, "sad")
        Facial.Tick(2200)
        T.equal(#npc1._hv._visuals, 0, "dead NPC stripped of all PC_Face bodyVisuals")

        -- 4. Toggling dedicated FacialSettings OFF immediately strips overlays via ReconcileSettings
        T.truthy(#npc2._hv._visuals > 0, "npc2 currently has facial overlays before disable")
        FacialSettings.Set("worldNpcFaces", false, false)
        T.equal(#npc2._hv._visuals, 0, "disabling worldNpcFaces immediately strips overlays from active mod NPCs")
        local okDis, reasonDis = Facial.IsEligibleWorldBody(npc2)
        T.equal(okDis, false, "disabled worldNpcFaces blocks managed NPCs")
        T.equal(reasonDis, "world_npc_disabled", "reason reports world_npc_disabled")

        -- 5. Local Player setting works independently and strips cleanly when disabled
        local localPlayerBody = makeFakeWorldBody({ x = 0, y = 0, toneIndex = 0 })
        _G.getPlayer = function() return localPlayerBody end
        _G.getSpecificPlayer = function() return localPlayerBody end
        local okP1, reasonP1 = Facial.IsEligibleWorldBody(localPlayerBody)
        T.equal(okP1, true, "local player eligible when playerFace=true")
        T.equal(reasonP1, "local_player", "reason reports local_player")
        T.equal(Facial.StartBodySpeech(localPlayerBody, "Hello there!", { feeling = "happy", now = 2500 }), true, "local player speech starts")
        Facial.Tick(2600)
        T.truthy(#localPlayerBody._hv._visuals > 0, "local player received facial overlays")
        FacialSettings.Set("playerFace", false, false)
        T.equal(#localPlayerBody._hv._visuals, 0, "disabling playerFace immediately strips overlays from local player")

        -- Restore defaults & verify ConvoRuntimeReset
        FacialSettings.Set("worldNpcFaces", true, false)
        FacialSettings.Set("playerFace", true, false)
        FacialSettings.Set("enabled", true, false)
        Facial.UnregisterManagedBodyGuard("test_mod_npcs")
        RuntimeReset.Run()
        T.equal(Facial.GetMetrics().activeBodies, 0, "active body registry cleared on reset")

        _G.BloodBodyPartType = prevBlood
        _G.getPlayer = prevGetPlayer
        _G.getSpecificPlayer = prevGetSpecificPlayer
    end)

    T.test("mood_sync_preserves_exact_12_feelings_to_portrait_panel", function()
        T.addPackagePaths()
        local Pipeline = require("PsychopatzCore/Performance/PsychopatzPerformancePipeline")
        require("PsychopatzCore/Performance/PsychopatzPerformancePipeline_MoodSync")

        local captured = {}
        local fakePortrait = {
            setRestingMood = function(_, family, feeling, intensity)
                captured.family = family
                captured.feeling = feeling
                captured.intensity = intensity
            end,
        }
        local res = Pipeline.SyncRestingMood({ portraitPart = { portrait = fakePortrait } }, nil, {
            feeling = "suspicious",
            feelingIntensity = "strong",
        })
        T.equal(res.synced, true, "MoodSync synced portrait")
        T.equal(captured.family, "aversive", "family mapped to aversive")
        T.equal(captured.feeling, "suspicious", "exact 1-of-12 feeling preserved through MoodSync")
        T.equal(captured.intensity, "strong", "intensity preserved through MoodSync")
    end)

    T.test("portrait_panel_facial_controller_steps_feeling_speech_reflex_and_manual", function()
        T.addPackagePaths()
        local prevPanel = _G.PsychopatzPortraitPanel
        local panelProto = {}
        panelProto.__index = panelProto
        _G.PsychopatzPortraitPanel = panelProto
        package.loaded["PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Facial"] = nil
        require("PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Facial")

        local hv = makeFakeHumanVisual({ toneIndex = 1 })
        local descStub = {
            isFemale = function() return true end,
            getHumanVisual = function() return hv end,
        }
        local rebinds = 0
        local panel = setmetatable({
            targetMode = "descriptor",
            modelView = {
                setSurvivorDesc = function() rebinds = rebinds + 1 end,
            },
        }, panelProto)

        T.equal(panel:bindFacialTarget(nil, { isFemale = true }, descStub), true, "bound facial target")
        panel:setFacialFeeling("flirty", "moderate")
        T.equal(panel:stepFacial(1000), true, "first step applies resting flirty expression")
        local dbg1 = panel:getFacialDebugState()
        T.equal(dbg1.upper, "flirty", "portrait upper set to flirty")
        T.equal(dbg1.mouth, "smirk", "portrait mouth set to smirk")

        -- Identical tick does not re-apply unnecessarily
        T.equal(panel:stepFacial(1060), false, "unchanged facial signature skips redundant update")

        -- Trigger sneeze reflex and verify squeeze + sneeze peak
        T.equal(panel:triggerFacialReflex("sneeze", { now = 2000 }), true, "portrait reflex triggered")
        T.equal(panel:stepFacial(2400), true, "sneeze peak updates portrait overlays")
        local dbgSneeze = panel:getFacialDebugState()
        T.equal(dbgSneeze.upper, "disgust", "sneeze peak upper is disgust")
        T.equal(dbgSneeze.blink, "squeeze", "sneeze peak uses squeeze eyes")
        T.equal(dbgSneeze.mouth, "sneeze", "sneeze peak uses sneeze mouth")

        -- Emotive speech steps cleanly after reflex finishes
        panel:stepFacial(3500)
        panel:startFacialSpeech("*smiles* Hey there!", { feeling = "happy", now = 4000, wordsPerSec = 15 })
        panel:stepFacial(4010)
        T.equal(panel:getFacialDebugState().mouth, "smile", "stage direction stays on resting smile")

        panel:disposeFacial()
        _G.PsychopatzPortraitPanel = prevPanel
    end)

    T.test("facial_settings_defaults_native_modoptions_and_portrait_disable_strip", function()
        T.addPackagePaths()
        local prevPZAPI = _G.PZAPI
        local createdOptions = {}
        local fakeOptions = {
            _opts = {},
            addSeparator = function() end,
            addTitle = function() end,
            getOption = function(self, id) return self._opts[id] end,
            addTickBox = function(self, id, label, defaultVal)
                local val = defaultVal == true
                local opt = {
                    id = id,
                    label = label,
                    getValue = function() return val end,
                    setValue = function(_, v) val = v == true end,
                }
                self._opts[id] = opt
                return opt
            end,
        }
        _G.PZAPI = {
            ModOptions = {
                getOptions = function(_, id) return createdOptions[id] end,
                create = function(_, id)
                    createdOptions[id] = fakeOptions
                    return fakeOptions
                end,
            },
        }

        local FacialSettings = require("PsychopatzCore/UI/PsychopatzFacialSettings")
        fakeOptions._psychopatzFacialRegistered = nil
        T.equal(FacialSettings.RegisterNativeModOptions(), true, "registers Animated Faces under PsychopatzCore ModOptions")
        T.truthy(fakeOptions:getOption("PC_FacialEnabled") ~= nil, "master option registered")
        T.truthy(fakeOptions:getOption("PC_FacialPortraits") ~= nil, "portrait option registered")
        T.truthy(fakeOptions:getOption("PC_FacialWorldNPCs") ~= nil, "world NPC option registered")
        T.truthy(fakeOptions:getOption("PC_FacialPlayer") ~= nil, "player option registered")

        -- All enabled by default
        T.equal(FacialSettings.IsEnabled(), true, "master enabled by default")
        T.equal(FacialSettings.IsPortraitFacesEnabled(), true, "portraits enabled by default")
        T.equal(FacialSettings.IsWorldNPCFacesEnabled(), true, "mod NPCs enabled by default")
        T.equal(FacialSettings.IsPlayerFaceEnabled(), true, "local player enabled by default")

        -- Toggling Master OFF via ModOptions apply cascades to all 3 channels
        fakeOptions:getOption("PC_FacialEnabled"):setValue(false)
        fakeOptions:apply()
        T.equal(FacialSettings.IsEnabled(), false, "master toggled off via native ModOptions apply")
        T.equal(FacialSettings.IsPortraitFacesEnabled(), false, "master off disables portraits")
        T.equal(FacialSettings.IsWorldNPCFacesEnabled(), false, "master off disables world NPCs")
        T.equal(FacialSettings.IsPlayerFaceEnabled(), false, "master off disables player")

        -- Restore defaults cleanly
        fakeOptions:getOption("PC_FacialEnabled"):setValue(true)
        fakeOptions:apply()
        T.equal(FacialSettings.IsEnabled(), true, "master restored on")
        _G.PZAPI = prevPZAPI
    end)

    T.test("viseme_lip_sync_stage_reflexes_activities_player_observer_occlusion_cache_and_audit", function()
        T.addPackagePaths()
        local Catalog = require("PsychopatzCore/Performance/PsychopatzFacialCatalog")
        local Cadence = require("PsychopatzCore/Performance/PsychopatzFacialCadence")
        local Facial = require("PsychopatzCore/Performance/PsychopatzPerformanceFacial")
        local FacialSettings = require("PsychopatzCore/UI/PsychopatzFacialSettings")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local Audit = require("PsychopatzCore/ConvoEngine/DialogueQualityAudit")

        -- 1. All 25 mouth variants (x5 tones = 125 <= 127 signed-byte safe)
        T.equal(#Catalog.MOUTH_VARIANTS, 25, "25 mouth variants including visemes and chew")
        for _, v in ipairs({ "vis_o", "vis_e", "vis_fv", "vis_m", "chew" }) do
            local idx = Catalog.GetTextureIndex("mouth", v, 4)
            T.truthy(idx ~= nil and idx <= 124, "byte-safe mouth index for " .. v)
        end

        -- 2. 7-viseme grapheme mapping + *stage direction* automatic reflex cues
        local sched = Cadence.BuildSpeechSchedule("*coughs softly* Oh! We have five boxes of food, Mom!", {
            feeling = "calm",
            intensity = "moderate",
            wordsPerSec = 12,
        })
        T.equal(sched.tokens[1].reflex, "cough", "*coughs softly* resolves cough reflex on first stage token")
        local seen = {}
        for i = 3, #sched.tokens do
            local beats = sched.tokens[i].beats or {}
            for b = 1, #beats do
                seen[beats[b].mouth] = true
            end
        end
        T.truthy(seen.vis_o, "Oh/food/boxes emit vis_o")
        T.truthy(seen.vis_e, "We/five emit vis_e")
        T.truthy(seen.vis_fv, "have/five/of/food emit vis_fv")
        T.truthy(seen.vis_m, "Mom/boxes emit vis_m")

        -- 3. Looping consumable activities + RegisterSceneActivity + SyncBodySceneActivity + occlusion cache
        Facial.Reset()
        FacialSettings.Set("enabled", true, false)
        FacialSettings.Set("worldNpcFaces", true, false)
        FacialSettings.Set("playerFace", true, false)
        Facial.RegisterManagedBodyGuard("test_phase4", function(body)
            return type(body) == "table" and body._isManagedPhase4 == true
        end)
        Facial.RegisterSceneActivity("survival.eat.inventory", "eat")
        Facial.RegisterSceneActivity("survival.drink.*", "drink")

        local npc = makeFakeWorldBody({ x = 1, y = 1, toneIndex = 0 })
        npc._isManagedPhase4 = true
        T.equal(Facial.SyncBodySceneActivity(npc, "survival.eat.inventory", { now = 1000 }), true, "eat scene activates eat activity")
        Facial.Tick(1100)
        Facial.Tick(1350)
        Facial.Tick(1650)
        local m1 = Facial.GetMetrics()
        T.truthy(m1.activitiesStarted >= 1, "activity metric incremented")
        T.truthy(m1.occlusionCacheHits >= 2, "2.5s occlusion cache avoided rescanning worn items")
        T.equal(m1.occlusionCacheMisses, 1, "occlusion inspected strictly once within TTL")

        -- Stopping scene clears activity cleanly
        Facial.SyncBodySceneActivity(npc, nil, { now = 1800 })
        Facial.Tick(1900)

        -- 4. Local Player native PerformingAction / FoodType + emitter sneeze observer
        local prevGetPlayer = _G.getPlayer
        local prevGetSpecificPlayer = _G.getSpecificPlayer
        local activeVars = { PerformingAction = "eat", FoodType = "cigarettes" }
        local activeSound = nil
        local playerBody = makeFakeWorldBody({ x = 0, y = 0, toneIndex = 1 })
        playerBody.getVariableString = function(_, key) return activeVars[key] or "" end
        playerBody.getEmitter = function()
            return {
                isEmpty = function() return activeSound == nil end,
                isPlaying = function(_, s) return s == activeSound end,
            }
        end
        _G.getPlayer = function() return playerBody end
        _G.getSpecificPlayer = function() return playerBody end

        Facial.Tick(3000)
        local mSmoke = Facial.GetMetrics()
        T.truthy(mSmoke.activitiesStarted >= 2, "PerformingAction=eat + FoodType=cigarettes starts smoke activity")

        activeVars.PerformingAction = "drink_tap"
        activeVars.FoodType = ""
        Facial.Tick(3300)
        T.truthy(Facial.GetMetrics().activitiesStarted >= 3, "PerformingAction=drink_tap starts drink activity")

        activeSound = "VoiceMaleSneezeHeavy"
        Facial.Tick(3600)
        T.truthy(Facial.GetMetrics().reflexesTriggered >= 1, "player emitter VoiceMaleSneezeHeavy triggers sneeze reflex")

        _G.getPlayer = prevGetPlayer
        _G.getSpecificPlayer = prevGetSpecificPlayer
        Facial.UnregisterManagedBodyGuard("test_phase4")
        Facial.Reset()

        -- 5. DialogueQualityAudit validates performance.reflex and performance.facial.activity
        Dialogue.Define({
            owner = "test",
            pools = {
                ["test.facial_audit_pool"] = {
                    {
                        id = "valid_facial_var",
                        tier = "normal",
                        performance = { reflex = "cough", facial = { activity = "eat" } },
                        lines = { "Valid facial test line." },
                    },
                    {
                        id = "invalid_facial_var",
                        tier = "fallback",
                        performance = { reflex = "sneez_typo", facial = { activity = "bogus_act" } },
                        lines = { "Invalid facial test line." },
                    },
                },
            },
        })
        local report = Audit.ScorePool("test.facial_audit_pool")
        local sawBadReflex, sawBadAct = false, false
        for i = 1, #(report.issues or {}) do
            local k = report.issues[i].kind
            if k == "unknown_performance_reflex" then sawBadReflex = true end
            if k == "unknown_performance_activity" then sawBadAct = true end
        end
        T.truthy(sawBadReflex, "DialogueQualityAudit catches unknown performance.reflex")
        T.truthy(sawBadAct, "DialogueQualityAudit catches unknown performance.facial.activity")
        Dialogue._pools["test.facial_audit_pool"] = nil
    end)
end)

T.finish("core_performance_facial_test")
