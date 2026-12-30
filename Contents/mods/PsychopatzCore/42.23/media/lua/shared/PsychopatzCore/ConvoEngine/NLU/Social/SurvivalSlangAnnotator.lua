-- Self-registering Proof Pack #2 pragmatic annotator for 1993 Knox survival slang.
-- Demonstrates zero-Core-edit extensibility: registers "core.survival_slang"
-- onto PsychopatzSemanticParser without touching Parser or Parser_Pipeline.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero hot-path closures).

local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"
require "PsychopatzCore/Definitions/Lexicons/SurvivalSlangLexicon_EN"

local DOMAIN = "survival_slang"
local LANG = "EN"

local SlangAnnotator = {}

function SlangAnnotator.Annotate(rawText, result, _options)
    if type(rawText) ~= "string" or type(result) ~= "table" then return result end
    local clean = string.lower(rawText)
    clean = string.gsub(clean, "[%.%!%?%,%:%;]+", " ")
    local tokens = {}
    for w in string.gmatch(clean, "%S+") do
        tokens[#tokens + 1] = w
    end
    if #tokens == 0 then return result end

    local match = LexiconRegistry.MatchTokens(DOMAIN, tokens, LANG, clean)
    if not match or not match.entry then return result end
    local entry = match.entry

    result.diagnostics = type(result.diagnostics) == "table" and result.diagnostics or {}
    result.diagnostics.survivalSlangMatch = {
        canonical = entry.canonical,
        concept = entry.kind,
        severity = entry.severity,
    }

    local selIR = result.selected and result.selected.ir or nil
    local selConf = result.selected and tonumber(result.selected.confidence) or 0
    local selIntent = selIR and string.upper(tostring(selIR.intent or "")) or ""

    -- Guard fatigue slang ("i'm wiped out", "i'm dead tired") from being stolen by BRAG.
    if entry.kind == "fatigue"
        and (string.find(clean, "^i'?m ") ~= nil or string.find(clean, "^i am ") ~= nil or string.find(clean, "^im ") ~= nil or string.find(clean, "^i feel ") ~= nil)
        and (selIR == nil or selConf < 0.70 or selIntent == "BRAG" or selIntent == "ASK_CLARIFICATION")
    then
        local IR = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
        local fIR = IR.New({
            intent = "INFORM",
            speechAct = "INFORM",
            subject = "FATIGUE",
            confidence = 0.88,
            rawText = rawText,
            normalizedText = clean,
            socialContext = { selfDirected = true, target = "SELF", directed = false },
            slots = { state = { type = "FATIGUE", value = "tired" } },
            provenance = { pattern = "lexicon.survival_slang_fatigue", parser = "survival_slang_annotator" },
            diagnostics = { recommendedRoute = "DIRECT", matchedPattern = "lexicon.survival_slang_fatigue" },
        })
        local desc = {
            patternID = "lexicon.survival_slang_fatigue",
            pass = "exact", score = 0.88, confidence = 0.88,
            selected = true, recovered = false, ir = fIR,
        }
        result.candidates = { desc }
        result.selected = desc
        result.selectedIndex = 1
        result.diagnostics.candidateCount = 1
        result.diagnostics.noMatch = false
        result.diagnostics.selectedPattern = desc.patternID
        result.diagnostics.selectedConfidence = desc.confidence
        selIR = fIR
        selConf = 0.88
    end

    -- Route weather slang statements ("it's pouring out here", "freezing out here") to COMPLAIN/WEATHER,
    -- except personal gear/clothing conditions ("my clothes are soaked") which belong to SurvivalAffordances.
    local isPersonalWetClothes = (entry.canonical == "soaked" and string.find(clean, "clothes", 1, true) ~= nil)
    if entry.kind == "weather" and not isPersonalWetClothes and (selIR == nil or selConf < 0.65 or selIntent == "ASK_CLARIFICATION") then
        local IR = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
        local WEATHER_LABELS = {
            pouring = "this rain",
            soaked = "this rain",
            freezing = "this cold",
            ["bitter cold"] = "this cold",
            sweltering = "this heat",
        }
        local targetLabel = WEATHER_LABELS[entry.canonical] or "this weather"
        local wIR = IR.New({
            intent = "COMPLAIN",
            speechAct = "COMPLAIN",
            subject = "WEATHER",
            confidence = 0.86,
            rawText = rawText,
            normalizedText = clean,
            socialContext = { directed = false, worldDirected = true, target = "WORLD" },
            slots = { complaintTarget = { type = "TEXT", value = targetLabel } },
            provenance = { pattern = "lexicon.survival_slang_weather", parser = "survival_slang_annotator" },
            diagnostics = { recommendedRoute = "DIRECT", matchedPattern = "lexicon.survival_slang_weather" },
        })
        local desc = {
            patternID = "lexicon.survival_slang_weather",
            pass = "exact", score = 0.86, confidence = 0.86,
            selected = true, recovered = false, ir = wIR,
        }
        result.candidates = { desc }
        result.selected = desc
        result.selectedIndex = 1
        result.diagnostics.candidateCount = 1
        result.diagnostics.noMatch = false
        result.diagnostics.selectedPattern = desc.patternID
        result.diagnostics.selectedConfidence = desc.confidence
        selIR = wIR
        selConf = 0.86
    end

    if (selIR == nil or selConf < 0.65) and string.find(rawText, ",", 1, true) then
        local tail = string.match(rawText, ",%s*(.+)$")
        if tail and #tail >= 3 then
            local Parser = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
            local sub = Parser.ParseCandidates(tail, { _annotatorsApplied = true })
            if type(sub) == "table" and sub.selected and sub.selected.ir
                and (tonumber(sub.selected.confidence) or 0) >= 0.70
            then
                result.candidates = sub.candidates
                result.selected = sub.selected
                result.selectedIndex = sub.selectedIndex
                result.diagnostics.noMatch = false
                result.diagnostics.selectedPattern = sub.selected.patternID
                result.diagnostics.selectedConfidence = sub.selected.confidence
                selIR = result.selected.ir
                selConf = tonumber(result.selected.confidence) or 0
            end
        end
    end

    if (selIR == nil or selConf < 0.65)
        and (string.find(rawText, "?", 1, true)
            or string.find(clean, "^any ") ~= nil
            or string.find(clean, "^got any ") ~= nil
            or string.find(clean, "^are there ") ~= nil)
    then
        -- Try re-parsing with canonical English word first (e.g. "deadheads" -> "zombies")
        local CANON_REPLACE = {
            zombies = "zombies",
            ammo = "ammo",
            food = "food",
            cigarettes = "cigarettes",
        }
        local canonWord = CANON_REPLACE[entry.kind]
        if canonWord and match.matchedText and match.matchedText ~= "" then
            local replaced = string.gsub(clean, match.matchedText, canonWord)
            if replaced ~= clean then
                local Parser = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
                local sub = Parser.ParseCandidates(replaced, { _annotatorsApplied = true })
                if type(sub) == "table" and sub.selected and sub.selected.ir
                    and (tonumber(sub.selected.confidence) or 0) >= 0.70
                then
                    result.candidates = sub.candidates
                    result.selected = sub.selected
                    result.selectedIndex = sub.selectedIndex
                    result.diagnostics.noMatch = false
                    result.diagnostics.selectedPattern = sub.selected.patternID
                    result.diagnostics.selectedConfidence = sub.selected.confidence
                    selIR = result.selected.ir
                    selConf = tonumber(sub.selected.confidence) or 0.85
                    canonWord = nil
                end
            end
        end
        if not selIR or selConf < 0.65 then
            local IR = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
            local qSubject = (entry.kind == "zombies") and "AREA_SAFETY" or string.upper(entry.kind)
            local qIR = IR.New({
                intent = "QUESTION",
                speechAct = "QUESTION",
                subject = qSubject,
                confidence = 0.85,
                rawText = rawText,
                normalizedText = clean,
                slots = {},
                provenance = { pattern = "lexicon.survival_slang_question", parser = "survival_slang_annotator" },
                diagnostics = { recommendedRoute = "DIRECT", matchedPattern = "lexicon.survival_slang_question" },
            })
            local desc = {
                patternID = "lexicon.survival_slang_question",
                pass = "exact",
                score = 0.85,
                confidence = 0.85,
                selected = true,
                recovered = false,
                ir = qIR,
            }
            result.candidates = { desc }
            result.selected = desc
            result.selectedIndex = 1
            result.diagnostics.candidateCount = 1
            result.diagnostics.noMatch = false
            result.diagnostics.selectedPattern = desc.patternID
            result.diagnostics.selectedConfidence = desc.confidence
            selIR = qIR
        end
    end

    if type(selIR) == "table" then
        selIR.slots = type(selIR.slots) == "table" and selIR.slots or {}
        if selIR.slots.slangConcept == nil then
            selIR.slots.slangConcept = { type = "TEXT", value = entry.kind }
        end
        if selIR.slots.slangSeverity == nil then
            selIR.slots.slangSeverity = { type = "TEXT", value = entry.severity }
        end
        selIR.extensions = type(selIR.extensions) == "table" and selIR.extensions or {}
        selIR.extensions.survivalSlang = {
            canonical = entry.canonical,
            concept = entry.kind,
            severity = entry.severity,
        }
    end
    return result
end

local Parser = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
if type(Parser) == "table" and type(Parser.RegisterPragmaticAnnotator) == "function" then
    Parser.RegisterPragmaticAnnotator("core.survival_slang", SlangAnnotator.Annotate, {
        priority = 40,
    })
end

return SlangAnnotator
