-- Loads all canonical build-agnostic PsychopatzCore base actor archetypes.
-- Safe and idempotent in both live PZ and headless Lua tests.

require "PsychopatzCore/Definitions/Archetypes/General"
require "PsychopatzCore/Definitions/Archetypes/Medic"
require "PsychopatzCore/Definitions/Archetypes/Mechanic"
require "PsychopatzCore/Definitions/Archetypes/Provisioner"
require "PsychopatzCore/Definitions/Archetypes/Builder"
require "PsychopatzCore/Definitions/Archetypes/Scavenger"
require "PsychopatzCore/Definitions/Archetypes/Arms"
require "PsychopatzCore/Definitions/Archetypes/Quartermaster"
require "PsychopatzCore/Definitions/Archetypes/Outfitter"
require "PsychopatzCore/Definitions/Archetypes/Tech"
require "PsychopatzCore/Definitions/Archetypes/Drifter"
require "PsychopatzCore/Definitions/Archetypes/GuardShotgun"
require "PsychopatzCore/Definitions/Archetypes/GuardSidearm"

local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
return Actors.Archetypes
