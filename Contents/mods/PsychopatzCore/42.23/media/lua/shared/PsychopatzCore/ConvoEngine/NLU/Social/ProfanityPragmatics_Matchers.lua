-- Surface string matchers and intensifier stripping for ProfanityPragmatics.
-- Kahlua2 / Lua 5.1 safe (no bare table.sort, no next(), no hot-path closures).

local Matchers = {}

function Matchers.TrimLower(s)
    if type(s) ~= "string" then return "" end
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "%s+", " ")
    return string.lower(s)
end

function Matchers.StripPunct(s)
    s = string.gsub(s, "[%.%!%?%,%:%;]+", " ")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "%s+", " ")
    return s
end

function Matchers.IsSecondPerson(text)
    return string.find(text, "%f[%a]you%f[%A]") ~= nil
        or string.find(text, "%f[%a]you're%f[%A]") ~= nil
        or string.find(text, "%f[%a]youre%f[%A]") ~= nil
        or string.find(text, "%f[%a]your%f[%A]") ~= nil
        or string.find(text, "%f[%a]yourself%f[%A]") ~= nil
        or string.find(text, "%f[%a]u%f[%A]") ~= nil
end

function Matchers.IsSelfDirected(text)
    if Matchers.IsSecondPerson(text) then return false end
    return string.find(text, "^i[' ]?m ") ~= nil
        or string.find(text, "^i am ") ~= nil
        or string.find(text, "^im ") ~= nil
        or string.find(text, "^i feel ") ~= nil
end

function Matchers.IsNegatedCompliment(text)
    return string.find(text, "^you'?re not ") ~= nil
        or string.find(text, "^you are not ") ~= nil
        or string.find(text, "^you aren'?t ") ~= nil
        or string.find(text, "^youre not ") ~= nil
        or string.find(text, "^you aint ") ~= nil
        or string.find(text, "^you ain't ") ~= nil
end

function Matchers.IsPositiveProfanity(text)
    if string.find(text, "^thank fuck") ~= nil
        or string.find(text, "^thank fucking god") ~= nil
        or string.find(text, "^thank god") ~= nil
    then
        return "THANK"
    end
    if string.find(text, "^hell yeah") ~= nil
        or string.find(text, "^hell yes") ~= nil
        or string.find(text, "^fuck yeah") ~= nil
        or string.find(text, "^fuck yes") ~= nil
        or string.find(text, "^damn right") ~= nil
    then
        return "AGREE"
    end
    if string.find(text, "fucking awesome") ~= nil
        or string.find(text, "fucking great") ~= nil
        or string.find(text, "fucking amazing") ~= nil
        or string.find(text, "fucking brilliant") ~= nil
        or string.find(text, "fucking legend") ~= nil
        or string.find(text, "damn good") ~= nil
        or string.find(text, "damn right you") ~= nil
        or string.find(text, "badass") ~= nil
    then
        return "COMPLIMENT"
    end
    return nil
end

function Matchers.MatchWorldComplaint(text)
    local target = string.match(text, "^fuck this (.+)$")
        or string.match(text, "^fuck these (.+)$")
        or string.match(text, "^fuck that (.+)$")
        or string.match(text, "^fuck the (.+)$")
        or string.match(text, "^damn this (.+)$")
        or string.match(text, "^damn these (.+)$")
        or string.match(text, "^goddamn this (.+)$")
        or string.match(text, "^this goddamn (.+)$")
        or string.match(text, "^this fucking (.+)$")
        or string.match(text, "^these fucking (.+)$")
        or string.match(text, "^i fucking hate this (.+)$")
        or string.match(text, "^i fucking hate these (.+)$")
        or string.match(text, "^i hate this fucking (.+)$")
        or string.match(text, "^i hate these fucking (.+)$")
    if target and target ~= "" and not string.find(target, "^you%f[%A]") and target ~= "guy" then
        return Matchers.StripPunct(target)
    end
    return nil
end

function Matchers.IsHostileDismissal(text)
    return string.find(text, "^fuck off") ~= nil
        or string.find(text, "^go fuck yourself") ~= nil
        or string.find(text, "^shut up") ~= nil
        or string.find(text, "^shut the fuck up") ~= nil
        or string.find(text, "^go to hell") ~= nil
        or string.find(text, "^piss off") ~= nil
        or string.find(text, "^screw off") ~= nil
        or string.find(text, "^get lost") ~= nil
        or string.find(text, "^get the fuck out") ~= nil
        or string.find(text, "^get out of my face") ~= nil
        or string.find(text, "^nobody likes you") ~= nil
        or string.find(text, "^no one likes you") ~= nil
        or string.find(text, "^nobody cares") ~= nil
        or string.find(text, "^no one cares") ~= nil
        or string.find(text, "^who asked you") ~= nil
        or string.find(text, "^did i ask") ~= nil
        or string.find(text, "^mind your own business") ~= nil
        or string.find(text, "waste of space") ~= nil
        or string.find(text, "waste of oxygen") ~= nil
        or string.find(text, "^you'?re nothing%f[%A]") ~= nil
        or string.find(text, "^you are nothing%f[%A]") ~= nil
        or string.find(text, "^you mean nothing%f[%A]") ~= nil
end

function Matchers.IsMockingPhrase(text)
    return string.find(text, "make fun of you") ~= nil
        or string.find(text, "making fun of you") ~= nil
        or string.find(text, "laughing at you") ~= nil
        or string.find(text, "laugh at you") ~= nil
        or string.find(text, "you'?re a joke") ~= nil
        or string.find(text, "you are a joke") ~= nil
        or string.find(text, "^what a joke") ~= nil
        or string.find(text, "^nice try") ~= nil
        or string.find(text, "^pathetic attempt") ~= nil
        or string.find(text, "^you call that ") ~= nil
        or string.find(text, "^cry about it") ~= nil
        or string.find(text, "^cry me a river") ~= nil
        or string.find(text, "^boo hoo") ~= nil
        or string.find(text, "^keep dreaming") ~= nil
        or string.find(text, "^are you even trying") ~= nil
        or string.find(text, "^is that all you got") ~= nil
        or string.find(text, "^is that all you've got") ~= nil
end

function Matchers.IsNonProfaneThreat(text)
    return string.find(text, "^i[' ]?ll kick your ass") ~= nil
        or string.find(text, "^i[' ]?ll beat you up") ~= nil
        or string.find(text, "^i[' ]?ll knock you out") ~= nil
        or string.find(text, "^i[' ]?ll break your face") ~= nil
        or string.find(text, "^i[' ]?ll end you") ~= nil
        or string.find(text, "^i[' ]?ll make you regret") ~= nil
        or string.find(text, "^you[' ]?ll regret that") ~= nil
        or string.find(text, "^you'?re going to regret") ~= nil
        or string.find(text, "^you'?re dead%f[%A]") ~= nil
        or string.find(text, "^you'?re done for%f[%A]") ~= nil
end

function Matchers.IsProfaneThreat(text)
    return string.find(text, "%f[%a]fuck you up%f[%A]") ~= nil
        or string.find(text, "^i[' ]?ll fuck you") ~= nil
        or string.find(text, "^i will fuck you") ~= nil
        or string.find(text, "^im gonna fuck you") ~= nil
        or string.find(text, "^i'm gonna fuck you") ~= nil
        or string.find(text, "^gonna fuck you") ~= nil
end

-- Classifies severe/vile accusations and abusive harassment (pedophile/necrophilia/sexual abuse)
-- into the non-mirrorable vile_harassment tier without touching benign OOD sentences.
function Matchers.IsVileHarassment(text)
    if type(text) ~= "string" or text == "" then return false end
    return string.find(text, "%f[%a]pedophile%f[%A]") ~= nil
        or string.find(text, "%f[%a]paedophile%f[%A]") ~= nil
        or string.find(text, "%f[%a]pedo%f[%A]") ~= nil
        or string.find(text, "%f[%a]pedos%f[%A]") ~= nil
        or string.find(text, "%f[%a]necrophile%f[%A]") ~= nil
        or string.find(text, "%f[%a]necrophilia%f[%A]") ~= nil
        or string.find(text, "sex with the dead", 1, true) ~= nil
        or string.find(text, "sex with dead", 1, true) ~= nil
        or string.find(text, "sex with a zombie", 1, true) ~= nil
        or string.find(text, "sex with zombies", 1, true) ~= nil
        or string.find(text, "sex with a corpse", 1, true) ~= nil
        or string.find(text, "sex with corpses", 1, true) ~= nil
        or string.find(text, "fuck the dead", 1, true) ~= nil
        or string.find(text, "fucking the dead", 1, true) ~= nil
        or string.find(text, "fucked the dead", 1, true) ~= nil
        or string.find(text, "fuck a corpse", 1, true) ~= nil
        or string.find(text, "fuck corpses", 1, true) ~= nil
        or string.find(text, "fuck a zombie", 1, true) ~= nil
        or string.find(text, "fuck zombies", 1, true) ~= nil
        or string.find(text, "screw the dead", 1, true) ~= nil
        or string.find(text, "screwing the dead", 1, true) ~= nil
        or string.find(text, "%f[%a]rapist%f[%A]") ~= nil
        or string.find(text, "rape you", 1, true) ~= nil
        or string.find(text, "gonna rape", 1, true) ~= nil
        or string.find(text, "%f[%a]molester%f[%A]") ~= nil
        or string.find(text, "molest kids", 1, true) ~= nil
        or string.find(text, "molest children", 1, true) ~= nil
        or string.find(text, "touch kids", 1, true) ~= nil
        or string.find(text, "touching kids", 1, true) ~= nil
        or string.find(text, "sick pervert", 1, true) ~= nil
        or string.find(text, "disgusting pervert", 1, true) ~= nil
        or string.find(text, "creepy pervert", 1, true) ~= nil
        or string.find(text, "you pervert", 1, true) ~= nil
        or string.find(text, "you'?re a pervert") ~= nil
        or string.find(text, "you are a pervert", 1, true) ~= nil
        or string.find(text, "sick fuck", 1, true) ~= nil
end

function Matchers.HasSelfInsultCue(mainClause, entry)
    if entry and entry.form == "adj" then return true end
    return string.find(mainClause, "%f[%a]a%f[%A]") ~= nil
        or string.find(mainClause, "%f[%a]an%f[%A]") ~= nil
        or string.find(mainClause, "%f[%a]so%f[%A]") ~= nil
        or string.find(mainClause, "%f[%a]such%f[%A]") ~= nil
        or string.find(mainClause, "%f[%a]fucking%f[%A]") ~= nil
        or string.find(mainClause, "^i feel ") ~= nil
end

function Matchers.IsIdentityIntro(clean, selIR, selIntent, result)
    if selIR and (selIntent == "INTRODUCE" or selIR.subject == "IDENTITY" or tostring(selIR.action or "") == "INTRODUCE") then
        return true
    end
    if result and result.selected and string.find(tostring(result.selected.patternID or ""), "intro", 1, true) ~= nil then
        return true
    end
    return string.find(clean, "is my name", 1, true) ~= nil
        or string.find(clean, "my name is", 1, true) ~= nil
end

-- Recognizes compound/offense-specific apologies ("Look, I crossed the line - I'm sorry.",
-- "Sorry about my mouth earlier - I shouldn't have snapped at you.") while excluding sympathy.
function Matchers.IsSpecificApology(clean)
    if type(clean) ~= "string" or clean == "" then return false end
    if string.find(clean, "sorry to hear", 1, true) ~= nil
        or string.find(clean, "sorry for your loss", 1, true) ~= nil
        or string.find(clean, "sorry you went through", 1, true) ~= nil
        or string.find(clean, "sorry that happened", 1, true) ~= nil
    then
        return false
    end
    return string.find(clean, "%f[%a]i'?m really sorry%f[%A]") ~= nil
        or string.find(clean, "%f[%a]i'?m truly sorry%f[%A]") ~= nil
        or string.find(clean, "%f[%a]i'?m so sorry%f[%A]") ~= nil
        or string.find(clean, "%f[%a]i'?m sorry%f[%A]") ~= nil
        or string.find(clean, "%f[%a]i am sorry%f[%A]") ~= nil
        or string.find(clean, "%f[%a]i am really sorry%f[%A]") ~= nil
        or string.find(clean, "%f[%a]im sorry%f[%A]") ~= nil
        or string.find(clean, "%f[%a]im really sorry%f[%A]") ~= nil
        or string.find(clean, "%f[%a]i apologize%f[%A]") ~= nil
        or string.find(clean, "^sorry about ") ~= nil
        or string.find(clean, "^sorry for ") ~= nil
        or string.find(clean, "%f[%a]forgive me%f[%A]") ~= nil
end

Matchers.BARE_VENT_PHRASES = {
    ["fuck"] = true, ["f*ck"] = true, ["shit"] = true, ["sh*t"] = true,
    ["damn"] = true, ["dammit"] = true, ["damnit"] = true, ["damn it"] = true,
    ["goddamn"] = true, ["goddamn it"] = true, ["goddammit"] = true,
    ["god damn"] = true, ["god damn it"] = true,
    ["what the fuck"] = true, ["what the hell"] = true, ["wtf"] = true,
    ["holy shit"] = true, ["holy fuck"] = true, ["holy hell"] = true,
    ["oh shit"] = true, ["oh fuck"] = true, ["oh damn"] = true, ["oh hell"] = true,
    ["ah shit"] = true, ["aw shit"] = true, ["aw fuck"] = true,
    ["bullshit"] = true, ["crap"] = true, ["oh crap"] = true,
    ["bloody hell"] = true, ["jesus christ"] = true, ["christ"] = true,
    ["for fucks sake"] = true, ["for fuck's sake"] = true, ["fucks sake"] = true,
}

local INTENSIFIER_PATTERNS = {
    "%f[%a]goddamn it%f[%A]",
    "%f[%a]god damn it%f[%A]",
    "%f[%a]damn it%f[%A]",
    "%f[%a]dammit%f[%A]",
    "%f[%a]damnit%f[%A]",
    "%f[%a]goddamn%f[%A]",
    "%f[%a]fucking%f[%A]",
    "%f[%a]fuckin%f[%A]",
    "%f[%a]for fucks sake%f[%A]",
    "%f[%a]for fuck's sake%f[%A]",
}

function Matchers.StripProfaneIntensifiers(rawText)
    local text = Matchers.TrimLower(rawText)
    if text == "" then return nil, false end
    local stripped = text
    local changed = false
    for i = 1, #INTENSIFIER_PATTERNS do
        local nextText, n = string.gsub(stripped, INTENSIFIER_PATTERNS[i], " ")
        if n > 0 then
            stripped = nextText
            changed = true
        end
    end
    if not changed then return nil, false end
    stripped = string.gsub(stripped, "%s+", " ")
    stripped = string.gsub(stripped, "^%s+", "")
    stripped = string.gsub(stripped, "%s+$", "")
    stripped = string.gsub(stripped, "[,%.%!%?]+$", "")
    if stripped == "" then return nil, false end
    return stripped, true
end

return Matchers
