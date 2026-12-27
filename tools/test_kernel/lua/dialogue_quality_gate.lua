-- Tier 0 deterministic dialogue & story quality gate runner.
-- Auto-discovers PsychopatzCore + current repository Dialogue packs (zero
-- hardcoded paths or pack lists) and runs DialogueQualityAudit.VerifyGate.
-- Invoked by tools/test_kernel/py/tier0_gates.py across all 3 repos.

local repoRoot = assert(os.getenv("PZ_TEST_REPOSITORY"), "PZ_TEST_REPOSITORY required")
local coreRepo = os.getenv("PZ_TEST_CORE_REPOSITORY") or repoRoot
local coreRuntime = os.getenv("PZ_TEST_CORE_RUNTIME") or "42.23"
local repoRuntime = os.getenv("PZ_TEST_REPO_RUNTIME") or coreRuntime
local ownerFilter = os.getenv("PZ_DIALOGUE_AUDIT_OWNER")
if ownerFilter == "" then ownerFilter = nil end

local function addLuaRoot(root)
    if not root or root == "" then return end
    local entry = root .. "/?.lua"
    if not string.find(package.path, entry, 1, true) then
        package.path = entry .. ";" .. package.path
    end
end

local function listModDirs(baseRepo)
    local modsDir = baseRepo .. "/Contents/mods"
    local cmd = string.format('find %q -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort', modsDir)
    local h = io.popen(cmd, "r")
    if not h then return {} end
    local out = {}
    for line in h:lines() do
        if line ~= "" then out[#out + 1] = line end
    end
    h:close()
    return out
end

local function listDialogueLua(sharedRoot)
    local cmd = string.format(
        'find %q -type f -path "*/Dialogue/*.lua" ! -path "*/Dialogue/Text/*" ! -path "*/Dialogue/Compat/*" 2>/dev/null | sort',
        sharedRoot
    )
    local h = io.popen(cmd, "r")
    if not h then return {} end
    local out = {}
    local prefixLen = #sharedRoot + 1
    for full in h:lines() do
        local rel = string.sub(full, prefixLen + 1)
        if rel ~= "" then
            out[#out + 1] = string.gsub(rel, "%.lua$", "")
        end
    end
    h:close()
    return out
end

local function collectRepoDialogueModules(baseRepo, runtimeVer)
    local mods = listModDirs(baseRepo)
    local modules = {}
    for i = 1, #mods do
        local modDir = mods[i]
        local rtShared = modDir .. "/" .. runtimeVer .. "/media/lua/shared"
        local commonShared = modDir .. "/common/media/lua/shared"
        addLuaRoot(rtShared)
        addLuaRoot(commonShared)
        local found = listDialogueLua(commonShared)
        for j = 1, #found do
            modules[#modules + 1] = found[j]
        end
    end
    return modules
end

local coreMods = collectRepoDialogueModules(coreRepo, coreRuntime)
local repoMods = (repoRoot ~= coreRepo) and collectRepoDialogueModules(repoRoot, repoRuntime) or {}

if #coreMods == 0 and #repoMods == 0 then
    print("PASS dialogue_quality: 0 dialogue packs in repo")
    os.exit(0)
end

local Audit = require("PsychopatzCore/ConvoEngine/DialogueQualityAudit")

local loadErrors = {}
local function loadList(list)
    -- Load Social/Commands/World/Questions packs before Stories so fragments & pools exist.
    local stories, nonStories = {}, {}
    for i = 1, #list do
        if string.find(list[i], "/Stories/", 1, true) then
            stories[#stories + 1] = list[i]
        else
            nonStories[#nonStories + 1] = list[i]
        end
    end
    for i = 1, #nonStories do
        local ok, err = pcall(require, nonStories[i])
        if not ok then loadErrors[#loadErrors + 1] = "load_error " .. nonStories[i] .. ": " .. tostring(err) end
    end
    for i = 1, #stories do
        local ok, err = pcall(require, stories[i])
        if not ok then loadErrors[#loadErrors + 1] = "load_error " .. stories[i] .. ": " .. tostring(err) end
    end
end

loadList(coreMods)
loadList(repoMods)

-- Allow adopter repositories (e.g. ProjectHoomans) to register domain-owned
-- Dialogue.KnownWhenKeys via their canonical ResponseCatalog_Core module.
pcall(require, "PNC/ConvoEngine/Dialogue/ResponseCatalog_Core")

local res = Audit.VerifyGate({
    owner = ownerFilter,
    minStoryScore = 85,
    minHighFreqScore = 80,
    allowDuplicates = false,
})

for i = 1, #loadErrors do
    table.insert(res.violations, 1, loadErrors[i])
    res.passed = false
end

if res.passed then
    print("PASS " .. res.summary)
    if os.getenv("PZ_DIALOGUE_FEELING_REPORT") == "1" and res.report and res.report.feelingCoverage then
        local fc = res.report.feelingCoverage
        print(string.format("FEELING_COVERAGE pools=%d eligible=%d feelingAware=%d exempt=%d(composed=%d) flat=%d",
            fc.poolCount, fc.eligiblePools or fc.poolCount, fc.feelingAwarePools,
            fc.exemptPools or 0, fc.composedPools or 0, fc.flatPools))
        local feelings = Audit.CANONICAL_FEELINGS or {}
        local parts = {}
        for i = 1, #feelings do
            local f = feelings[i]
            local b = fc.perFeeling and fc.perFeeling[f] or { exact = 0, family = 0 }
            parts[#parts + 1] = string.format("%s:%d+%d", f, b.exact or 0, b.family or 0)
        end
        print("  exact+family: " .. table.concat(parts, " | "))
        if type(fc.upgradeBacklog) == "table" and #fc.upgradeBacklog > 0 then
            print("  upgrade_backlog (" .. tostring(#fc.upgradeBacklog) .. " remaining, showing top " .. tostring(math.min(12, #fc.upgradeBacklog)) .. "):")
            for i = 1, math.min(12, #fc.upgradeBacklog) do
                local r = fc.upgradeBacklog[i]
                print(string.format("    - %s (%s) pol=%s hf=%s exact=%d fam=%d uniq=%d",
                    r.poolID, r.owner, tostring(r.policy or "interactive"), tostring(r.highFrequency), r.exactHits, r.familyHits, r.uniqueVariants))
            end
        else
            print("  upgrade_backlog: 0 remaining (100% covered!)")
        end
    end
    os.exit(0)
else
    print("FAIL " .. res.summary)
    for i = 1, math.min(#res.violations, 25) do
        print("  - " .. res.violations[i])
    end
    os.exit(1)
end
