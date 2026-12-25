-- Translation audit logging and coverage snapshot builders for CustomTranslationManager.
local Role = {}

function Role.attach(Manager)
    local I = Manager.Internal
    local PC_Util = I.PC_Util
    local ENGLISH = I.ENGLISH
    local MAX_COVERAGE_ENTRIES = I.MAX_COVERAGE_ENTRIES

    local function compareKeyStrAsc(left, right)
        return tostring(left) < tostring(right)
    end

    local function compareTranslationWarnings(left, right)
        local leftKey = tostring(left.modID) .. ":" .. tostring(left.systemName)
            .. ":" .. tostring(left.key) .. ":" .. tostring(left.reason)
        local rightKey = tostring(right.modID) .. ":" .. tostring(right.systemName)
            .. ":" .. tostring(right.key) .. ":" .. tostring(right.reason)
        return leftKey < rightKey
    end

    local function compareTranslationSources(left, right)
        return I.systemKey(left.modID, left.systemName) < I.systemKey(right.modID, right.systemName)
    end

    local function emptyCoverageCounts()
        return {
            total = 0, translated = 0, missing_key = 0, missing_catalog = 0,
            same_as_english = 0, extra_key = 0, english = 0, missing_english_catalog = 0,
        }
    end

    local function sortedCatalogKeys(catalog)
        local keys = {}
        for key in pairs(catalog or {}) do keys[#keys + 1] = key end
        PC_Util.sort(keys, compareKeyStrAsc)
        return keys
    end

    local function sortedSources()
        local sources = {}
        for _, systems in pairs(Manager.Systems) do
            for _, source in pairs(systems) do sources[#sources + 1] = source end
        end
        PC_Util.sort(sources, compareTranslationSources)
        return sources
    end

    local function sortedWarningEntries()
        local warnings = {}
        for _, warning in pairs(Manager.LookupDiagnostics.warningEntries or {}) do
            warnings[#warnings + 1] = warning
        end
        PC_Util.sort(warnings, compareTranslationWarnings)
        return warnings
    end

    function Manager.RecordTranslationAudit(modID, systemName, keyName, reason, language, detail, path)
        language = I.normalizeLanguage(language or I.activeLanguage())
        if Manager.TranslationAuditEnabled ~= true or language == ENGLISH then return false end
        local diagnostics = Manager.LookupDiagnostics
        diagnostics.language = language
        diagnostics.lookupCount = diagnostics.lookupCount + 1
        diagnostics.counts[reason] = (diagnostics.counts[reason] or 0) + 1

        local warningKey = I.systemKey(modID, systemName) .. "|" .. tostring(keyName) .. "|" .. tostring(reason)
        if diagnostics.warnings[warningKey] then return false end
        diagnostics.warnings[warningKey] = true
        diagnostics.warningCount = diagnostics.warningCount + 1
        diagnostics.warningEntries[warningKey] = {
            id = warningKey, modID = modID, systemName = systemName,
            key = keyName, reason = reason, language = language, detail = detail, path = path,
        }
        diagnostics.revision = diagnostics.revision + 1
        Manager.CoverageRevision = Manager.CoverageRevision + 1

        I.log("WARN", "translation_audit language=" .. tostring(diagnostics.language)
            .. " mod=" .. tostring(modID) .. " system=" .. tostring(systemName)
            .. " key=" .. tostring(keyName) .. " result=" .. tostring(reason)
            .. (detail and " detail=" .. tostring(detail) or "")
            .. (path and " path=" .. tostring(path) or ""))
        return true
    end

    function I.recordLookup(source, keyName, reason)
        if not source then return end
        Manager.RecordTranslationAudit(
            source.modID, source.systemName, keyName, reason,
            source._language, source._localizedReason, source._localizedPath
        )
    end

    function Manager.SetTranslationAuditEnabled(enabled)
        Manager.TranslationAuditEnabled = enabled == true
        I.resetLookupDiagnostics()
        if Manager.TranslationAuditEnabled == true then
            I.log("INFO", "translation_audit event=enabled language=" .. tostring(I.activeLanguage()))
        end
        return Manager.TranslationAuditEnabled
    end

    function Manager.IsTranslationAuditEnabled()
        return Manager.TranslationAuditEnabled == true
    end

    function Manager.GetTranslationAuditSnapshot()
        local source = Manager.LookupDiagnostics
        local counts = {}
        for reason, count in pairs(source.counts or {}) do counts[reason] = count end
        return {
            enabled = Manager.TranslationAuditEnabled == true,
            language = source.language or I.activeLanguage(),
            lookupCount = source.lookupCount or 0,
            warningCount = source.warningCount or 0,
            counts = counts,
            revision = source.revision or 0,
            warnings = sortedWarningEntries(),
        }
    end

    local function addCoverageEntry(snapshot, summary, status, values)
        values = values or {}
        summary.counts[status] = (summary.counts[status] or 0) + 1
        summary.counts.total = summary.counts.total + 1
        snapshot.counts[status] = (snapshot.counts[status] or 0) + 1
        snapshot.counts.total = snapshot.counts.total + 1
        if #snapshot.entries >= snapshot.maxEntries then
            snapshot.truncated = true
            return
        end
        local keyName = values.key
        snapshot.entries[#snapshot.entries + 1] = {
            id = summary.id .. "|" .. tostring(status) .. "|" .. tostring(keyName or ""),
            modID = summary.modID, systemName = summary.systemName, basePath = summary.basePath,
            key = keyName, status = status,
            englishValue = values.englishValue, localizedValue = values.localizedValue,
            currentValue = values.currentValue, englishPath = summary.englishPath,
            localizedPath = summary.localizedPath, detail = values.detail,
        }
    end

    function Manager.GetTranslationCoverageRevision()
        return Manager.CoverageRevision or 0
    end

    function Manager.GetTranslationCoverageSnapshot(language)
        language = I.normalizeLanguage(language or I.activeLanguage())
        local snapshot = {
            language = language,
            revision = Manager.GetTranslationCoverageRevision(),
            entries = {}, systems = {}, counts = emptyCoverageCounts(),
            maxEntries = MAX_COVERAGE_ENTRIES, truncated = false,
            runtimeWarnings = sortedWarningEntries(),
        }

        for _, source in ipairs(sortedSources()) do
            local summary = {
                id = I.systemKey(source.modID, source.systemName),
                modID = source.modID, systemName = source.systemName,
                basePath = source.basePath, language = language, counts = emptyCoverageCounts(),
            }
            local english, englishReason, englishPath = I.readCatalog(source, ENGLISH)
            summary.englishPath = englishPath or I.pathFor(source, ENGLISH)

            if not english then
                summary.state, summary.reason = "missing_english_catalog", englishReason
                addCoverageEntry(snapshot, summary, "missing_english_catalog", {
                    key = "[English catalog]", detail = englishReason,
                })
            else
                local englishKeys = sortedCatalogKeys(english)
                if language == ENGLISH then
                    summary.state, summary.localizedPath = "english", summary.englishPath
                    for _, keyName in ipairs(englishKeys) do
                        local value = english[keyName]
                        addCoverageEntry(snapshot, summary, "english", {
                            key = keyName, englishValue = value,
                            localizedValue = value, currentValue = value,
                        })
                    end
                else
                    local localized, localizedReason, localizedPath = I.readCatalog(source, language)
                    summary.localizedPath = localizedPath or I.pathFor(source, language)
                    summary.localizedReason = localizedReason
                    if not localized then
                        summary.state, summary.reason = "missing_catalog", localizedReason
                        for _, keyName in ipairs(englishKeys) do
                            local value = english[keyName]
                            addCoverageEntry(snapshot, summary, "missing_catalog", {
                                key = keyName, englishValue = value,
                                currentValue = value, detail = localizedReason,
                            })
                        end
                    else
                        summary.state = "available"
                        local localizedKeys, seen = sortedCatalogKeys(localized), {}
                        for _, keyName in ipairs(englishKeys) do
                            local englishValue, localizedValue = english[keyName], localized[keyName]
                            local status
                            if localizedValue == nil then status = "missing_key"
                            elseif I.likelyUntranslatedProse(englishValue, localizedValue) then status = "same_as_english"
                            else status = "translated" end
                            seen[keyName] = true
                            addCoverageEntry(snapshot, summary, status, {
                                key = keyName, englishValue = englishValue,
                                localizedValue = localizedValue, currentValue = localizedValue or englishValue,
                            })
                        end
                        for _, keyName in ipairs(localizedKeys) do
                            if not seen[keyName] then
                                addCoverageEntry(snapshot, summary, "extra_key", {
                                    key = keyName, localizedValue = localized[keyName],
                                    currentValue = localized[keyName],
                                })
                            end
                        end
                    end
                end
            end

            summary.total = summary.counts.total
            summary.missingCount = (summary.counts.missing_key or 0)
                + (summary.counts.missing_catalog or 0)
                + (summary.counts.missing_english_catalog or 0)
            snapshot.systems[#snapshot.systems + 1] = summary
        end

        snapshot.systemCount, snapshot.entryCount = #snapshot.systems, #snapshot.entries
        return snapshot
    end
end

return Role
