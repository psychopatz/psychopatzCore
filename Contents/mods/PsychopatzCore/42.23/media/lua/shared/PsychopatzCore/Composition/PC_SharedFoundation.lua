PsychopatzCore = PsychopatzCore or {}

local Core = PsychopatzCore

-- Language foundation: provider-neutral semantic language (defines data and
-- parser APIs only; installs no callbacks and has no LLM dependency).
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
require "PsychopatzCore/ConvoEngine/Foundation"

require "PsychopatzCore/Runtime/PC_RuntimeRole"
require "PsychopatzCore/Collections/PC_RingBuffer"
require "PsychopatzCore/Events/PC_EventBus"
require "PsychopatzCore/Translation/PsychopatzCustomTranslationManager"
require "PsychopatzCore/Translation/PsychopatzCoreTranslation"

-- Conversation foundation
require "PsychopatzCore/Conversation/Registry/PsychopatzConversationRegistry"
require "PsychopatzCore/Conversation/PsychopatzSocialFlavor"
require "PsychopatzCore/Conversation/PsychopatzNameParts"
-- Public, opt-in voice transport. Loading this module only defines the API;
-- it installs no event or tick listeners until a mod registers a source.
require "PsychopatzCore/Voice/PsychopatzVoiceGateway"
require "PsychopatzCore/Journal/PC_JournalService"

-- World foundation
require "PsychopatzCore/Radio/PC_RadioDeviceState"
require "PsychopatzCore/Spatial/PC_Distance"
require "PsychopatzCore/Spatial/PsychopatzSpatialRelation"
require "PsychopatzCore/Spatial/PsychopatzLocationCallout"
require "PsychopatzCore/World/PC_GridRegion"
require "PsychopatzCore/World/PC_GridRegionEditor"
require "PsychopatzCore/World/PsychopatzSquareRules"
require "PsychopatzCore/World/PC_ZoneRegistry"
require "PsychopatzCore/World/PC_PlayerProximity"
require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

require "PsychopatzCore/Content/PsychopatzDeterministicContent"

-- Features: the bootstrap performs one configuration read. The metric backend,
-- callbacks, GUI, networking, and history storage are not required or created
-- in OFF mode.
local ProfilerBootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
local BridgeBootstrap = require "PsychopatzCore/Bridge/PsychopatzBridgeBootstrap"

-- Diagnostics
require "PsychopatzCore/ZombieKillDetector/PsychopatzZombieKillDetector"
require "PsychopatzCore/Debug/PsychopatzDebug"
require "PsychopatzCore/Debug/PsychopatzDebugSettings"
require "PsychopatzCore/Translation/PsychopatzCoreTranslationDiagnostics"
require "PsychopatzCore/Debug/PsychopatzDebugTrace"

-- Radio
require "PsychopatzCore/Radio/RadioFrequencies/PsychopatzRadioFrequencies"
require "PsychopatzCore/Radio/CustomChannels/PsychopatzCustomRadio"
require "PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals"

-- Traits (recovery must load after the registry so unknown traits are judged
-- against the same catalog the registry populates; self-installs OnCreatePlayer).
require "PsychopatzCore/Traits/PsychopatzTraitRegistry"
require "PsychopatzCore/Traits/PsychopatzTraitRecovery"

ProfilerBootstrap.Initialize()
BridgeBootstrap.Initialize()

return Core
