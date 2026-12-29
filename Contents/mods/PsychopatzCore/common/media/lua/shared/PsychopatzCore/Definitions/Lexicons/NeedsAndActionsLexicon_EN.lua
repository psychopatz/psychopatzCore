local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("needs_and_actions", { owner = "PsychopatzCore", whenKeys = { "needs_and_actionsConcept" }, forms = { "noun", "phrase" }, kinds = { "action" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "accept", form = "phrase", kind = "action", severity = "mild", aliases = { "accept", "go ahead", "of course", "ok", "okay", "please do", "sure", "sure thing", "yeah", "yeah please", "yep", "yes", "yes please", "you can have it", "yup" } },
    { canonical = "acknowledge", form = "phrase", kind = "action", severity = "mild", aliases = { "acknowledge", "i hear you", "i see what you mean", "i understand", "i understand what you mean", "understood" } },
    { canonical = "agree", form = "phrase", kind = "action", severity = "mild", aliases = { "agree", "all right", "fine by me", "i agree", "sounds good", "that sounds good", "that works", "works for me" } },
    { canonical = "any_item", form = "noun", kind = "action", severity = "mild", aliases = { "any_item", "anything", "item", "items", "something", "stuff", "thing", "things" } },
    { canonical = "apologize", form = "phrase", kind = "action", severity = "mild", aliases = { "apologies", "apologize", "i am sorry", "i'm sorry", "sorry" } },
    { canonical = "camp", form = "phrase", kind = "action", severity = "mild", aliases = { "camp", "camping", "rest here" } },
    { canonical = "disagree", form = "phrase", kind = "action", severity = "mild", aliases = { "disagree", "i disagree", "i do not agree", "i don't agree", "i'd rather not", "not really", "not this time", "that does not work", "that doesn't work" } },
    { canonical = "farewell", form = "phrase", kind = "action", severity = "mild", aliases = { "bye", "catch you later", "farewell", "good bye", "goodbye", "got to go", "gotta go", "have to go", "heading out", "i gotta go", "i have to go", "i'm heading out", "im heading out", "see ya", "see you", "see you around", "see you later", "see you soon", "take care", "talk later", "talk to you later", "we are done", "we're done" } },
    { canonical = "fatigue", form = "phrase", kind = "action", severity = "mild", aliases = { "exhausted", "fatigue", "sleepy", "tired", "worn out" } },
    { canonical = "fetch", form = "noun", kind = "action", severity = "mild", aliases = { "bring", "fetch", "get", "grab" } },
    { canonical = "follow", form = "phrase", kind = "action", severity = "mild", aliases = { "come along", "come on", "come on guys", "come with me", "follow", "follow me", "let's go", "let's go guys", "let's move", "lets go", "lets go guys", "lets move", "move out", "on me", "roll out", "with me" } },
    { canonical = "gift", form = "noun", kind = "action", severity = "mild", aliases = { "gift", "present" } },
    { canonical = "give", form = "noun", kind = "action", severity = "mild", aliases = { "give", "hand", "pass" } },
    { canonical = "greet", form = "phrase", kind = "action", severity = "mild", aliases = { "good afternoon", "good evening", "good meeting you", "good morning", "greet", "happy to meet you", "hello", "hello there", "hey", "hey there", "hi", "hi there", "it is good to see you", "it is nice to meet you", "it is nice to see you", "it's good to see you", "it's nice to meet you", "it's nice to see you", "its good to see you", "its nice to meet you", "its nice to see you" } },
    { canonical = "have", form = "noun", kind = "action", severity = "mild", aliases = { "carry", "carrying", "got", "have" } },
    { canonical = "hear", form = "noun", kind = "action", severity = "mild", aliases = { "hear", "heard" } },
    { canonical = "help", form = "noun", kind = "action", severity = "mild", aliases = { "help" } },
    { canonical = "hunger", form = "noun", kind = "action", severity = "mild", aliases = { "famished", "hunger", "hungry", "starving" } },
    { canonical = "more", form = "phrase", kind = "action", severity = "mild", aliases = { "anything else", "continue", "go on", "keep going", "more", "what else" } },
    { canonical = "refuse", form = "phrase", kind = "action", severity = "mild", aliases = { "keep it", "leave it", "nah", "no", "no thanks", "nope", "not now", "refuse" } },
    { canonical = "skepticism", form = "phrase", kind = "action", severity = "mild", aliases = { "as if", "i do not believe that", "i don't believe that", "right sure", "skepticism", "sure you did", "yeah right" } },
    { canonical = "stop", form = "noun", kind = "action", severity = "mild", aliases = { "halt", "stop" } },
    { canonical = "take", form = "noun", kind = "action", severity = "mild", aliases = { "take" } },
    { canonical = "thank", form = "phrase", kind = "action", severity = "mild", aliases = { "thank", "thank you", "thanks" } },
    { canonical = "thirst", form = "noun", kind = "action", severity = "mild", aliases = { "parched", "thirst", "thirsty" } },
    { canonical = "wait", form = "phrase", kind = "action", severity = "mild", aliases = { "stay", "stay here", "stay right here", "wait", "wait here" } },
    { canonical = "want", form = "noun", kind = "action", severity = "mild", aliases = { "need", "needs", "want", "wants" } },
}

LexiconRegistry.RegisterPack("needs_and_actions", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
