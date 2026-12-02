-- Dirty-shard queue and time-budgeted incremental flush scheduler.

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
    table.sort(items, function(a, b)
        if a.entry.priority ~= b.entry.priority then
            return a.entry.priority < b.entry.priority
        end
        return a.key < b.key
    end)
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

return FlushScheduler
