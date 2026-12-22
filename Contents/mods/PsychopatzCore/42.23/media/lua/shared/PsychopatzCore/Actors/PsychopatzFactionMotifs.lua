-- Shared name-to-emblem motif table for PsychopatzCore.
-- Allows generated faction banners to echo the faction's actual name
-- (e.g. "The Red Wolves" -> red + Pawprint, "Pine Hollow" -> green + Tree).
-- Pure Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.FactionMotifs = PsychopatzCore.FactionMotifs or {}

local Motifs = PsychopatzCore.FactionMotifs

-- Ordered from more specific to broader so the first matching keyword wins.
local COLOR_RULES = {
    { color = "red",    words = { "red", "crimson", "blood", "rust", "rusted", "scar", "scarred", "brick" } },
    { color = "orange", words = { "copper", "cinder", "ember", "flame", "burning", "burnt", "amber", "kiln", "diesel" } },
    { color = "gold",   words = { "gold", "goldleaf", "brass", "sun", "lantern", "light", "dawn", "day" } },
    { color = "green",  words = { "green", "greenfield", "greenlight", "pine", "cedar", "oak", "maple", "willow", "elm", "sycamore", "hickory", "walnut", "timber", "bluegrass", "orchard", "grove", "hollow" } },
    { color = "blue",   words = { "blue", "river", "riverside", "ohio", "salt", "lake", "fallas", "clearwater", "stillwater", "harbor", "creek", "echo", "cold" } },
    { color = "black",  words = { "black", "blacktop", "coal", "soot", "ash", "ashfall", "dead", "crow", "crows", "raven", "ravens", "shadow", "night" } },
    { color = "gray",   words = { "iron", "ironwheel", "steel", "stone", "limestone", "gravel", "millstone", "tin", "silver", "rail", "railroad", "boxcar", "wreckage", "scrap", "scrapyard", "switchyard", "tollhouse", "tollbooth" } },
    { color = "white",  words = { "white", "chalk", "pale", "frost", "snow", "birch", "fairview", "quiet" } },
    { color = "purple", words = { "dusk", "twilight", "velvet", "royal" } },
}

local SYMBOL_RULES = {
    { symbol = "Pawprint",      words = { "wolf", "wolves", "hound", "hounds", "dog", "dogs", "jackal", "jackals", "mongrel", "mongrels", "pack", "stray", "strays", "fang", "fangs", "copperhead" } },
    { symbol = "CrossedSwords", words = { "raider", "raiders", "reaver", "reavers", "cutthroat", "cutthroats", "knife", "knives", "razor", "crowbar", "outlaw", "outlaws", "militia", "bruiser", "bruisers" } },
    { symbol = "Skull",         words = { "skull", "skulls", "dead", "crow", "crows", "raven", "ravens", "vulture", "vultures", "rat", "rats", "bone", "wreckage" } },
    { symbol = "Fire",          words = { "fire", "cinder", "burning", "burnt", "ash", "ashfall", "soot", "kiln", "ember", "coal", "diesel" } },
    { symbol = "Tree",          words = { "pine", "pinecrest", "cedar", "oak", "oakridge", "maple", "willow", "elm", "sycamore", "hickory", "walnut", "timber", "timberline", "orchard", "grove", "ashwood", "sawmill" } },
    { symbol = "Leaf",          words = { "bluegrass", "greenfield", "clover", "hollow", "valley", "meadow", "fields", "farmstead", "barn" } },
    { symbol = "House",         words = { "homestead", "homesteaders", "settlement", "township", "townsfolk", "neighbors", "neighborhood", "residents", "commons", "compound", "holdfast" } },
    { symbol = "Heart",         words = { "hope", "faith", "haven", "sanctuary", "refuge", "fellowship", "second chance", "families", "family", "harbor" } },
    { symbol = "Sun",           words = { "dawn", "day", "light", "lantern", "sun", "bright", "greenlight" } },
    { symbol = "Moon",          words = { "night", "moon", "quiet", "stillwater", "dusk" } },
    { symbol = "Diamond",       words = { "gold", "goldleaf", "brass", "copper", "silver", "amber", "exchange", "mercantile", "brokers", "trading", "supply", "freight", "dealers", "outfitters", "provisioners", "barterers", "caravan", "traders", "peddlers", "carriers", "merchants" } },
    { symbol = "Lightning",     words = { "express", "freeway", "highway", "interstate", "route", "milepost", "runners", "bypass" } },
    { symbol = "Star",          words = { "watch", "guard", "stewards", "charter", "council", "union", "pact", "crossroads" } },
    { symbol = "Eye",           words = { "scout", "scouts", "lookout", "watch", "ridge", "hawk" } },
}

local wordLookupColor = {}
for i = 1, #COLOR_RULES do
    local rule = COLOR_RULES[i]
    for j = 1, #rule.words do
        local w = rule.words[j]
        if wordLookupColor[w] == nil then
            wordLookupColor[w] = rule.color
        end
    end
end

local wordLookupSymbol = {}
for i = 1, #SYMBOL_RULES do
    local rule = SYMBOL_RULES[i]
    for j = 1, #rule.words do
        local w = rule.words[j]
        if wordLookupSymbol[w] == nil then
            wordLookupSymbol[w] = rule.symbol
        end
    end
end

-- Returns (colorID_or_nil, symbolID_or_nil) matching the given faction name.
-- Uses direct O(1) word lookup with zero intermediate table allocations.
function Motifs.MatchFactionName(name)
    if type(name) ~= "string" or name == "" then
        return nil, nil
    end
    local lowered = string.lower(name)
    local colorMatch = nil
    local symbolMatch = nil
    for word in string.gmatch(lowered, "[%a]+") do
        if colorMatch == nil then
            local c = wordLookupColor[word]
            if c ~= nil then colorMatch = c end
        end
        if symbolMatch == nil then
            local s = wordLookupSymbol[word]
            if s ~= nil then symbolMatch = s end
        end
        if colorMatch ~= nil and symbolMatch ~= nil then
            return colorMatch, symbolMatch
        end
    end
    return colorMatch, symbolMatch
end

return Motifs
