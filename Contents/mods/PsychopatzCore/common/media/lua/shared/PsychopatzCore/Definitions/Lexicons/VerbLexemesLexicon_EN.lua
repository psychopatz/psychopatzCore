local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("verb_lexemes", { owner = "PsychopatzCore", whenKeys = { "verbPredicate" }, forms = { "verb", "phrase" }, kinds = { "move", "hold", "transfer", "use_item", "world_op", "posture", "vehicle", "combat_stance", "emote", "social_act", "control" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "pred_camp", form = "verb", kind = "hold", severity = "mild", aliases = { "bivouac", "camp", "camping", "encamp", "make camp", "pred_camp", "set up camp" } },
    { canonical = "pred_combat", form = "verb", kind = "combat_stance", severity = "mild", aliases = { "attack", "attacking", "cease fire", "engage", "engaging", "fall back", "fight", "fighting", "fire", "firing", "hold fire", "kill", "killing", "pred_combat", "retreat", "retreating", "shoot", "shooting" } },
    { canonical = "pred_control", form = "verb", kind = "control", severity = "mild", aliases = { "abort", "aborting", "cancel", "canceling", "halt", "pause", "pausing", "pred_control", "resume", "resuming" } },
    { canonical = "pred_emote", form = "verb", kind = "emote", severity = "mild", aliases = { "cheer", "cheering", "clap", "clapping", "dance", "dancing", "pred_emote", "salute", "saluting", "wave", "waving" } },
    { canonical = "pred_equip", form = "verb", kind = "use_item", severity = "mild", aliases = { "arm", "equip", "equipping", "holster", "holstering", "pred_equip", "unequip", "unequipping", "wear", "wearing", "wield", "wielding" } },
    { canonical = "pred_follow", form = "verb", kind = "hold", severity = "mild", aliases = { "accompany", "come", "come with", "coming", "follow", "following", "pred_follow", "stick", "tag along" } },
    { canonical = "pred_gift_offer", form = "phrase", kind = "social_act", severity = "mild", aliases = { "brought", "brought you", "gifted", "give you", "hand you", "offer you", "pred_gift_offer" } },
    { canonical = "pred_guard", form = "verb", kind = "hold", severity = "mild", aliases = { "cover", "covering", "defend", "defending", "guard", "guarding", "keep watch", "overwatch", "pred_guard", "protect", "protecting", "watch", "watching" } },
    { canonical = "pred_heal", form = "verb", kind = "use_item", severity = "mild", aliases = { "bandage", "bandaging", "fix", "fixing", "heal", "healing", "mend", "patch", "patch up", "patching", "pred_heal", "stitch", "tend", "treat", "treating" } },
    { canonical = "pred_hold", form = "verb", kind = "hold", severity = "mild", aliases = { "freeze", "hang", "hold", "hold up", "holding", "pred_hold", "remain", "stay", "stay put", "staying", "stop", "wait", "waiting" } },
    { canonical = "pred_move", form = "verb", kind = "move", severity = "mild", aliases = { "approach", "go", "going", "head", "head home", "heading", "jog", "jogging", "march", "move", "moving", "pred_move", "run", "running", "sprint", "sprinting", "walk", "walking" } },
    { canonical = "pred_posture", form = "verb", kind = "posture", severity = "mild", aliases = { "crouch", "crouching", "duck", "kneel", "lie down", "pred_posture", "rest", "resting", "sit", "sit down", "sitting", "sleep", "sleeping", "sneak", "sneaking", "stand", "stand up", "standing" } },
    { canonical = "pred_transfer_drop", form = "verb", kind = "transfer", severity = "mild", aliases = { "discard", "drop", "dropping", "dump", "dumping", "leave", "leaving", "pred_transfer_drop", "put down", "set down" } },
    { canonical = "pred_transfer_give", form = "verb", kind = "transfer", severity = "mild", aliases = { "gift", "gifting", "give", "giving", "hand", "hand over", "handing", "offer", "offering", "pass", "passing", "pred_transfer_give", "share", "sharing", "toss", "tossing" } },
    { canonical = "pred_transfer_store", form = "verb", kind = "transfer", severity = "mild", aliases = { "chuck in", "deposit", "dump in", "pack", "packing", "place", "placing", "pred_transfer_store", "put", "put away", "putting", "stash", "stash away", "stashing", "store", "storing", "stow", "stowing", "toss in" } },
    { canonical = "pred_transfer_take", form = "verb", kind = "transfer", severity = "mild", aliases = { "bring", "bringing", "clear out", "collect", "collecting", "empty", "emptying", "fetch", "fetching", "gather", "gathering", "get", "getting", "grab", "grabbing", "loot", "looting", "pick", "pick up", "picking", "pickup", "pred_transfer_take", "ransack", "ransacking", "scavenge", "scavenging", "scoop up", "search", "searching", "snag", "take", "taking" } },
    { canonical = "pred_use_item", form = "verb", kind = "use_item", severity = "mild", aliases = { "consume", "consuming", "drink", "drinking", "eat", "eating", "fill", "filling", "pred_use_item", "read", "reading", "refill", "refilling", "reload", "reloading", "smoke", "smoking", "use", "using" } },
    { canonical = "pred_vehicle", form = "verb", kind = "vehicle", severity = "mild", aliases = { "board", "boarding", "exit", "get in", "get out", "hop in", "hop out", "pred_vehicle" } },
    { canonical = "pred_world_op", form = "verb", kind = "world_op", severity = "mild", aliases = { "barricade", "barricading", "board up", "boarding up", "close", "closing", "extinguish", "lock", "locking", "open", "opening", "pred_world_op", "refuel", "repair", "shut", "shutting", "switch", "switch off", "switch on", "toggle", "turn", "turn off", "turn on", "unbarricade", "unboard", "unlock", "unlocking" } },
}

LexiconRegistry.RegisterPack("verb_lexemes", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
