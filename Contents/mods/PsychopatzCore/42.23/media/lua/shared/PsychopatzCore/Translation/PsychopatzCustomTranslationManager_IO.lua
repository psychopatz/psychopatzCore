-- File I/O, manifest shard merging, and catalog loader for CustomTranslationManager.
local Role = {}

function Role.attach(Manager)
    local I = Manager.Internal
    local Json = I.Json
    local Manifest = I.Manifest
    local ENGLISH = I.ENGLISH
    local MAX_FILE_BYTES = I.MAX_FILE_BYTES
    local MAX_ENTRIES = I.MAX_ENTRIES
    local MAX_KEY_LENGTH = I.MAX_KEY_LENGTH

    function I.pathFor(source, language)
        return source.basePath .. "/" .. language .. "/"
            .. source.systemName .. "/" .. source.systemName .. ".json"
    end

    local function legacyPathFor(source, language)
        return source.basePath .. "/" .. language .. "/" .. source.systemName .. ".json"
    end

    local function readText(modID, path)
        if type(getModFileReader) ~= "function" then
            return nil, "getModFileReader_unavailable"
        end
        local ok, reader = pcall(getModFileReader, modID, path, false)
        if not ok then return nil, "getModFileReader_failed" end
        if not reader then return nil, "file_missing:" .. path end

        local lines, totalBytes = {}, 0
        local readOK, readResult = pcall(function()
            local line = reader:readLine()
            while line ~= nil do
                line = tostring(line)
                totalBytes = totalBytes + #line + 1
                if totalBytes > MAX_FILE_BYTES then error("file_too_large") end
                lines[#lines + 1] = line
                line = reader:readLine()
            end
            return table.concat(lines, "\n")
        end)
        pcall(function() reader:close() end)
        if not readOK then return nil, tostring(readResult) end
        return readResult
    end

    local function decodeCatalog(raw, path)
        if type(raw) ~= "string" then return nil, "json_text_missing:" .. path end
        local value, reason = Json.Decode(raw, {
            maxString = MAX_FILE_BYTES, maxDepth = 4,
            maxCollection = MAX_ENTRIES, preserveNull = true,
        })
        if type(value) ~= "table" then
            return nil, "json_root_must_be_object:" .. tostring(reason or path)
        end
        local count = 0
        for key, text in pairs(value) do
            count = count + 1
            if count > MAX_ENTRIES then return nil, "too_many_entries:" .. path end
            if type(key) ~= "string" or #key == 0 or #key > MAX_KEY_LENGTH then
                return nil, "invalid_key:" .. path
            end
            if type(text) ~= "string" or text == "" then
                return nil, "translation_values_must_be_nonempty_strings:" .. key
            end
        end
        return value
    end

    local function manifestPathFor(source)
        return source.basePath .. "/" .. tostring(source.manifestPath)
    end

    local function decodeManifest(raw, path)
        if type(raw) ~= "string" then
            return nil, "manifest_text_missing:" .. tostring(path)
        end
        local value, reason = Json.Decode(raw, {
            maxString = MAX_FILE_BYTES, maxDepth = 4,
            maxCollection = Manifest.MAX_SHARDS * 8 + 8, preserveNull = true,
        })
        if type(value) ~= "table" then
            return nil, "manifest_json_root_invalid:" .. tostring(reason or path)
        end
        local valid, normalized = Manifest.Validate(value)
        if not valid then return nil, normalized end
        return normalized
    end

    local function readManifest(source)
        if source._manifestState == "loaded" then
            return source._manifest, nil, source._manifestPath
        end
        if source._manifestState == "error" then
            return nil, source._manifestReason, source._manifestPath
        end
        local path = manifestPathFor(source)
        source._manifestPath = path
        local raw, readReason = readText(source.modID, path)
        if not raw then
            source._manifestState, source._manifestReason = "error", readReason
            return nil, readReason, path
        end
        local manifest, reason = decodeManifest(raw, path)
        if not manifest then
            source._manifestState, source._manifestReason = "error", reason
            return nil, reason, path
        end
        source._manifestState, source._manifest, source._manifestReason = "loaded", manifest, nil
        return manifest, nil, path
    end

    local function mergeManifestShards(source, language)
        local manifest, reason, manifestPath = readManifest(source)
        if not manifest then return nil, reason, manifestPath end
        local paths = manifest.languages[language]
        if type(paths) ~= "table" then
            return nil, "manifest_language_missing:" .. language, manifestPath
        end
        local catalog = {}
        for index = 1, #paths do
            local shardPath = source.basePath .. "/" .. paths[index]
            local raw, readReason = readText(source.modID, shardPath)
            if not raw then return nil, readReason, shardPath end
            local shard, decodeReason = decodeCatalog(raw, shardPath)
            if not shard then return nil, decodeReason, shardPath end
            for key, text in pairs(shard) do
                if catalog[key] ~= nil then
                    return nil, "duplicate_key:" .. key, shardPath
                end
                catalog[key] = text
            end
        end
        source._lastShardCount = #paths
        return catalog, nil, manifestPath
    end

    local function isMissingReason(reason)
        return type(reason) == "string" and string.sub(reason, 1, 13) == "file_missing:"
    end

    function I.readCatalog(source, language)
        Manager._decodedCatalogCache = Manager._decodedCatalogCache or {}
        local cacheKey = I.systemKey(source.modID, source.systemName) .. ":" .. tostring(language)
        local cached = Manager._decodedCatalogCache[cacheKey]
        if cached then
            source._lastShardCount = cached.shardCount or 0
            return cached.catalog, cached.reason, cached.path
        end
        local catalog, reason, resolvedPath
        if source.manifestPath then
            catalog, reason, resolvedPath = mergeManifestShards(source, language)
        else
            local nestedPath = I.pathFor(source, language)
            local raw, readReason = readText(source.modID, nestedPath)
            if raw then
                local decodeReason
                catalog, decodeReason = decodeCatalog(raw, nestedPath)
                reason, resolvedPath = decodeReason, nestedPath
            elseif isMissingReason(readReason) then
                local legacyPath = legacyPathFor(source, language)
                if legacyPath ~= nestedPath then
                    raw, readReason = readText(source.modID, legacyPath)
                    if raw then
                        local decodeReason
                        catalog, decodeReason = decodeCatalog(raw, legacyPath)
                        reason, resolvedPath = decodeReason, legacyPath
                    else
                        catalog, reason, resolvedPath = nil, readReason, legacyPath
                    end
                else
                    catalog, reason, resolvedPath = nil, readReason, nestedPath
                end
            else
                catalog, reason, resolvedPath = nil, readReason, nestedPath
            end
        end
        if catalog ~= nil then
            Manager._decodedCatalogCache[cacheKey] = {
                catalog = catalog, reason = reason,
                path = resolvedPath, shardCount = source._lastShardCount or 0,
            }
        end
        return catalog, reason, resolvedPath
    end

    function I.loadSystem(source)
        local language = I.activeLanguage()
        if source._state == "loaded" and source._language == language then
            return true, Manager.Data[source.modID] and Manager.Data[source.modID][source.systemName]
        end
        if source._state == "loading" then return false, "recursive_load" end
        source._state, source._language = "loading", language
        source._localizedAvailable, source._localizedReason, source._localizedPath = false, nil, nil
        source._lastShardCount, source._localizedKeys, source._untranslatedKeys = 0, {}, {}

        local english, englishReason, englishPath = I.readCatalog(source, ENGLISH)
        if not english then
            source._state = "error"
            I.setDiagnostic(source, {
                state = "error", language = language,
                englishPath = englishPath or I.pathFor(source, ENGLISH),
                manifestPath = source._manifestPath, reason = englishReason,
            })
            I.log("ERROR", "Unable to load " .. I.systemKey(source.modID, source.systemName)
                .. ": " .. tostring(englishReason))
            return false, englishReason
        end

        local resolved = {}
        for key, text in pairs(english) do resolved[key] = text end

        local localizedReason, localizedPath, usedEnglishFallback = nil, nil, false
        if language ~= ENGLISH then
            local localized, reason, path = I.readCatalog(source, language)
            localizedPath, localizedReason = path, reason
            source._localizedReason = reason
            if localized then
                source._localizedAvailable = true
                source._localizedKeys = localized
                for key, text in pairs(localized) do
                    resolved[key] = text
                    if I.likelyUntranslatedProse(english[key], text) then
                        source._untranslatedKeys[key] = true
                    end
                end
            else
                usedEnglishFallback = true
            end
            source._localizedPath = localizedPath
        end

        I.dataFor(source.modID)[source.systemName] = resolved
        source._state, source._language = "loaded", language
        local diag = {
            state = "loaded", language = language,
            englishPath = englishPath or I.pathFor(source, ENGLISH),
            localizedPath = localizedPath or I.pathFor(source, language),
            manifestPath = source._manifestPath,
            shardCount = source._lastShardCount or 0,
            usedEnglishFallback = usedEnglishFallback,
            localizedReason = localizedReason,
            entryCount = 0,
        }
        for _ in pairs(resolved) do diag.entryCount = diag.entryCount + 1 end
        I.setDiagnostic(source, diag)
        return true, resolved
    end
end

return Role
