-- Dirty-shard queue and time-budgeted incremental flush scheduler.

local function _sortAsc(a, b) return a < b end
local function _sortDirtyItems(a, b)
    if a.entry.priority ~= b.entry.priority then
        return a.entry.priority < b.entry.priority
    end
    return a.key < b.key
end
local WorldIndex = require "PsychopatzCore/Storage/PsychopatzWorldIndex"
local WorldCatalog = require "PsychopatzCore/Storage/PsychopatzWorldCatalog"

local FlushScheduler = {}

function FlushScheduler.markDirty(queue, desc, tier, bucketIdx)
    local key = desc.storeId .. "|" .. tostring(tier or "") .. "|" .. tostring(bucketIdx or "")
    queue[key] = {
        storeId = desc.storeId,
        tier = tier,
        bucketIdx = bucketIdx,
        priority = desc.priority,
    }
    return true
end

function FlushScheduler.getDirtyCount(queue, mountedUuid)
    local count = 0
    for _, _ in pairs(queue) do count = count + 1 end
    if WorldCatalog.isDirty() and mountedUuid then count = count + 1 end
    return count
end

function FlushScheduler.pump(state, queue, commitFn, nowMsFn, budgetMs)
    local start, flushed = nowMsFn(), 0
    if WorldCatalog.isDirty() and state.mountedUuid then
        if WorldIndex.flushCatalogIfDirty(state) then flushed = flushed + 1 end
        if budgetMs > 0 and (nowMsFn() - start) >= budgetMs then
            state.diag.lastFlushMs = nowMsFn() - start
            return flushed
        end
    end
    local items = {}
    for key, entry in pairs(queue) do
        items[#items + 1] = { key = key, entry = entry }
    end
    table.sort(items, _sortDirtyItems)
    for i = 1, #items do
        local item = items[i]
        if commitFn(item.entry.storeId, item.entry.tier, item.entry.bucketIdx) then
            queue[item.key] = nil
            flushed = flushed + 1
        end
        if budgetMs > 0 and (nowMsFn() - start) >= budgetMs then
            break
        end
    end
    state.diag.lastFlushMs = nowMsFn() - start
    return flushed
end

function FlushScheduler.registerSaveCallback(callbacks, id, fn)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then
        return false, "invalid_save_callback"
    end
    callbacks[id] = fn
    return true
end

function FlushScheduler.unregisterSaveCallback(callbacks, id)
    if type(id) ~= "string" or id == "" then return false end
    callbacks[id] = nil
    return true
end

function FlushScheduler.runSaveCallbacks(state, callbacks, reason)
    local ids = {}
    for id, _ in pairs(callbacks) do
        ids[#ids + 1] = id
    end
    table.sort(ids, _sortAsc)
    local ran = 0
    for i = 1, #ids do
        local id = ids[i]
        local fn = callbacks[id]
        if type(fn) == "function" then
            local ok, err = pcall(fn, reason)
            ran = ran + 1
            if not ok then
                state.diag.errors = state.diag.errors + 1
                print("[PsychopatzCore.Storage] WARN save_callback_error id=" .. id .. " err=" .. tostring(err))
            end
        end
    end
    return ran
end

function FlushScheduler.flushAll(state, queue, commitFn, nowMsFn, force)
    local t0 = nowMsFn()
    local n = FlushScheduler.pump(state, queue, commitFn, nowMsFn, 0)
    WorldIndex.writeManifestAndIndex(state, nowMsFn, force == true)
    state.diag.lastFlushMs = nowMsFn() - t0
    return n
end

function FlushScheduler.checkpoint(state, queue, callbacks, commitFn, ensureMountedFn, nowMsFn, reason)
    if not state.mountedUuid and not ensureMountedFn() then return 0 end
    local t0, before = nowMsFn(), state.diag.commits
    FlushScheduler.runSaveCallbacks(state, callbacks, reason or "checkpoint")
    FlushScheduler.pump(state, queue, commitFn, nowMsFn, 0)
    WorldIndex.writeManifestAndIndex(state, nowMsFn, false)
    state.diag.lastFlushMs = nowMsFn() - t0
    return state.diag.commits - before
end

return FlushScheduler
