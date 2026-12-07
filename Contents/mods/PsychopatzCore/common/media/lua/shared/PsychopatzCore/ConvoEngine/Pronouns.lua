-- ConvoEngine: hand-written
-- Canonical actor pronoun builder shared across PsychopatzCore, ProjectHoomans,
-- DynamicTrading, and future mods (Kahlua2-safe Lua 5.1).
--
-- Canonical plain-English pronoun fields (Option A — zero legacy aliases):
--   .he_she          ("he" / "she" / "they")
--   .him_her         ("him" / "her" / "them")
--   .his_her         ("his" / "her" / "their")
--   .his_hers        ("his" / "hers" / "theirs")
--   .himself_herself ("himself" / "herself" / "themselves")
--   .is_are          ("is" / "is" / "are")
--   .was_were        ("was" / "was" / "were")
--   .plural          (boolean)

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Pronouns = PsychopatzCore.ConvoEngine.Pronouns or {}
PsychopatzCore.ConvoEngine.Pronouns = Pronouns

Pronouns.VERSION = 1

local function detectFemale(actor)
    if actor == nil then return nil end
    if type(actor) == "table" then
        if actor.female ~= nil then return actor.female == true end
        if actor.isFemale ~= nil then
            if type(actor.isFemale) == "function" then
                local ok, res = pcall(actor.isFemale, actor)
                if ok then return res == true end
            else
                return actor.isFemale == true
            end
        end
        if type(actor.gender) == "string" then
            local g = string.lower(actor.gender)
            if g == "female" or g == "f" then return true end
            if g == "male" or g == "m" then return false end
        end
    elseif type(actor.isFemale) == "function" then
        local ok, res = pcall(actor.isFemale, actor)
        if ok then return res == true end
    end
    return nil
end

function Pronouns.Build(actor, opts)
    opts = type(opts) == "table" and opts or {}
    if opts.plural == true then
        return {
            he_she = "they",
            him_her = "them",
            his_her = "their",
            his_hers = "theirs",
            himself_herself = "themselves",
            is_are = "are",
            was_were = "were",
            plural = true,
        }
    end
    local female = detectFemale(actor)
    if female == true then
        return {
            he_she = "she",
            him_her = "her",
            his_her = "her",
            his_hers = "hers",
            himself_herself = "herself",
            is_are = "is",
            was_were = "was",
            plural = false,
        }
    elseif female == false then
        return {
            he_she = "he",
            him_her = "him",
            his_her = "his",
            his_hers = "his",
            himself_herself = "himself",
            is_are = "is",
            was_were = "was",
            plural = false,
        }
    end
    return {
        he_she = "they",
        him_her = "them",
        his_her = "their",
        his_hers = "theirs",
        himself_herself = "themselves",
        is_are = "are",
        was_were = "were",
        plural = true,
    }
end

function Pronouns.Attach(tokens, prefix, actor, opts)
    if type(tokens) ~= "table" or type(prefix) ~= "string" or prefix == "" then
        return tokens
    end
    local p = Pronouns.Build(actor, opts)
    tokens[prefix .. ".he_she"] = p.he_she
    tokens[prefix .. ".him_her"] = p.him_her
    tokens[prefix .. ".his_her"] = p.his_her
    tokens[prefix .. ".his_hers"] = p.his_hers
    tokens[prefix .. ".himself_herself"] = p.himself_herself
    tokens[prefix .. ".is_are"] = p.is_are
    tokens[prefix .. ".was_were"] = p.was_were
    tokens[prefix .. ".plural"] = p.plural
    return tokens
end

return Pronouns
