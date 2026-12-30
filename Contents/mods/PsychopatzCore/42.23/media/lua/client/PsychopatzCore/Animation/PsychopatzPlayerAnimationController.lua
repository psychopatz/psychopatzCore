require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISTimedActionQueue"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Animation = PsychopatzCore.Animation or {}

local Animation = PsychopatzCore.Animation
local Player = Animation.Player or {}
Animation.Player = Player

local staleActiveAtLoad = Player.active
local DEFAULT_OWNER = "PsychopatzCore.Animation"

Player.lastResult = Player.lastResult or nil
Player.loopEnabled = Player.loopEnabled == true

local function nowMillis()
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function playerName(player)
    if player and player.getUsername then
        return tostring(player:getUsername() or "local")
    end
    return "local"
end

function Player.ResolveLocalPlayer()
    if type(getSpecificPlayer) == "function" then
        local player = getSpecificPlayer(0)
        if player then return player end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

function Player.Validate(player)
    if not player then return false, "no_local_player" end
    if player.isLocalPlayer and not player:isLocalPlayer() then
        return false, "player_is_not_local"
    end
    if player.isDead and player:isDead() then
        return false, "player_is_dead"
    end
    if player.isSeatedInVehicle and player:isSeatedInVehicle() then
        return false, "player_seated_in_vehicle"
    end
    return true
end

local function actionQueue(player)
    return player and ISTimedActionQueue.getTimedActionQueue(player) or nil
end

local function queueLength(queue)
    return queue and queue.queue and #queue.queue or 0
end

local function queueIsIdle(player)
    local queue = actionQueue(player)
    return not queue or queueLength(queue) == 0
end

local function setResult(ok, reason)
    Player.lastResult = {
        ok = ok == true,
        reason = tostring(reason or "animation_failed"),
        at = nowMillis(),
    }
    return ok, reason
end

local function fail(reason)
    return setResult(false, reason)
end

local function currentEmote(player)
    return player and player.getVariableString
        and player:getVariableString("emote") or nil
end

local function emotePlaying(player)
    return player and player.getVariableBoolean
        and player:getVariableBoolean("EmotePlaying") or false
end

local function cancelActionPressed(player)
    return player and player.pressedCancelAction
        and player:pressedCancelAction() == true
end

local function playerInterruptRequested(player)
    if not player then return true, "no_player" end
    if cancelActionPressed(player) then return true, "cancel_pressed" end
    if player.isMoving and player:isMoving() == true then return true, "player_moving" end
    if player.isPlayerMoving and player:isPlayerMoving() == true then return true, "player_moving" end
    if player.isRunning and player:isRunning() == true then return true, "player_running" end
    if player.isSprinting and player:isSprinting() == true then return true, "player_sprinting" end
    if player.isAiming and player:isAiming() == true then return true, "player_aiming" end
    if player.isAttacking and player:isAttacking() == true then return true, "player_attacking" end
    if player.isHitReaction and player:isHitReaction() == true then return true, "player_hit_reaction" end
    if player.isSeatedInVehicle and player:isSeatedInVehicle() == true then return true, "player_in_vehicle" end
    if player.getMoveDelta then
        local ok, delta = pcall(player.getMoveDelta, player)
        if ok and tonumber(delta) and tonumber(delta) > 0.01 then
            return true, "player_move_delta"
        end
    end
    return false, nil
end

local function clearAnimVarsOnBody(player)
    if not player or type(player.setVariable) ~= "function" then return end
    player:setVariable("PNC_AnimActive", false)
    player:setVariable("PNC_AnimStyle", "")
    player:setVariable("PNC_AnimRole", "")
    player:setVariable("PNC_AnimPhase", "")
end

local function markActionInactive(action, reason, ok)
    local active = Player.active
    if not active or active.action ~= action then return end
    active.finished = true
    setResult(ok == true, reason)
end

local PlayerAction = Player.Action
    or ISBaseTimedAction:derive("PsychopatzCorePlayerAnimationAction")
Player.Action = PlayerAction

function PlayerAction:new(character, entry, active)
    local action = ISBaseTimedAction.new(self, character)
    action.controller = Player
    action.entry = entry
    action.activeRecord = active
    action.stopOnWalk = true
    action.stopOnRun = true
    action.stopOnAim = true
    action.useProgressBar = false
    action.ignoreHandsWounds = true
    action.loopRequested = active.loopRequested == true
    action.maxTime = tonumber(entry.debugDuration) or 120
    return action
end

function PlayerAction:isValidStart()
    local valid = Player.Validate(self.character)
    return valid == true
end

function PlayerAction:isValid()
    local valid = Player.Validate(self.character)
    return valid == true
end

function PlayerAction:start()
    local entry = self.entry
    self:setActionAnim(tostring(entry.action))
    for _, variable in ipairs(entry.variables or {}) do
        if variable.name and variable.value ~= nil then
            local value = variable.value
            if variable.kind == "BOOL" then value = tostring(value) == "true" end
            self:setAnimVariable(variable.name, value)
        end
    end
    self:setOverrideHandModels(nil, nil)
    local event = entry.event
        or (self.activeRecord.actionEvents
            and self.activeRecord.actionEvents[entry.action])
    if event and self.character.reportEvent then
        self.character:reportEvent(event)
    end
end

function PlayerAction:stop()
    markActionInactive(self, "player_action_stopped", false)
    ISBaseTimedAction.stop(self)
end

function PlayerAction:perform()
    local active = self.activeRecord
    if self.loopRequested == true then
        self:beginAddingActions()
        local nextAction = PlayerAction:new(self.character, self.entry, active)
        nextAction.loopRequested = true
        ISTimedActionQueue.add(nextAction)
        self:endAddingActions()
        ISBaseTimedAction.perform(self)

        if Player.active == active then
            active.action = nextAction
            active.loopCount = (tonumber(active.loopCount) or 0) + 1
            active.startedAt = nowMillis()
            setResult(true, "player_action_replayed")
        end
        return
    end
    markActionInactive(self, "player_action_finished", true)
    ISBaseTimedAction.perform(self)
end

local function stopInternal(active, reason)
    if active.mode == "player_anim_vars" then
        clearAnimVarsOnBody(active.body)
        Player.active = nil
        setResult(true, reason or "stopped")
        return true, tostring(reason or "stopped")
    end

    if active.mode == "player_emote_state" then
        local player = Player.ResolveLocalPlayer()
        if player == active.body and currentEmote(player) == active.entry.emote
            and emotePlaying(player)
        then
            player:setVariable("EmotePlaying", false)
        end
        Player.active = nil
        setResult(true, reason or "stopped")
        return true, tostring(reason or "stopped")
    end

    local queue = actionQueue(active.body)
    if queue and queue.current == active.action and queueLength(queue) > 1 then
        return fail("debug_action_has_queued_actions")
    end

    if active.action then
        active.action:forceStop()
        if active.action.action then active.action.action:stop() end
    end
    Player.active = nil
    setResult(true, reason or "stopped")
    return true, tostring(reason or "stopped")
end

local function normalizePlayArguments(player, entry, options)
    if type(player) == "table" and player.playable ~= nil then
        return Player.ResolveLocalPlayer(), player, entry
    end
    return player or Player.ResolveLocalPlayer(), entry, options
end

function Player.Play(player, entry, options)
    player, entry, options = normalizePlayArguments(player, entry, options)
    options = type(options) == "table" and options or {}
    if type(entry) ~= "table" or entry.playable ~= true
        or (entry.mode ~= "emote"
            and (not entry.action or tostring(entry.action) == ""))
        or (entry.mode == "emote"
            and (not entry.emote or tostring(entry.emote) == ""))
    then
        return fail("selected_entry_has_no_player_action")
    end

    local valid, reason = Player.Validate(player)
    if not valid then return fail(reason) end
    if not queueIsIdle(player) then return fail("player_action_busy") end

    local owner = tostring(options.owner or DEFAULT_OWNER)
    if owner == "" then owner = DEFAULT_OWNER end
    if Player.active then
        if Player.active.owner ~= owner then
            return fail("animation_owned_by_other")
        end
        local stopped = stopInternal(Player.active, "replaced")
        if not stopped then return false, "animation_stop_pending" end
    end

    local loopRequested = options.loop
    if loopRequested == nil then loopRequested = Player.loopEnabled end
    local active = {
        body = player,
        playerName = playerName(player),
        entry = entry,
        owner = owner,
        loopRequested = loopRequested == true,
        loopCount = 0,
        startedAt = nowMillis(),
        actionEvents = options.actionEvents or {},
    }
    active.handle = {
        controller = Player,
        owner = owner,
        record = active,
    }

    if entry.mode == "emote" then
        if type(player.playEmote) ~= "function" then
            return fail("player_emote_api_unavailable")
        end
        player:playEmote(tostring(entry.emote))
        active.mode = "player_emote_state"
        Player.active = active
        setResult(true, "player_emote_started")
        return true, "player_emote_started", active.handle
    end

    active.mode = "player_action_context"
    active.action = PlayerAction:new(player, entry, active)
    Player.active = active
    ISTimedActionQueue.add(active.action)
    setResult(true, "player_action_started")
    return true, "player_action_started", active.handle
end

-- Lightweight solo player AnimVars lane (used for in-person conversation emotions).
-- Never queues a TimedAction; cancelled on frame 0 by WASD, Sprint, Aim, Attack,
-- HitReaction, Vehicle, or Esc.
function Player.PlayAnimVars(animID, opts)
    opts = type(opts) == "table" and opts or {}
    local player = opts.player or Player.ResolveLocalPlayer()
    local valid, reason = Player.Validate(player)
    if not valid then return fail(reason) end
    if type(player.setVariable) ~= "function" then
        return fail("player_anim_vars_unavailable")
    end
    local interrupted, intReason = playerInterruptRequested(player)
    if interrupted then
        return fail(intReason or "player_busy")
    end

    local style = opts.style
    local role = opts.role or "Solo"
    local phase = opts.phase
    local durationMs = tonumber(opts.durationMs)
    local resolvedID = tostring(animID or "")

    if (not style or style == "") and resolvedID ~= "" then
        local Anims = PsychopatzCore and PsychopatzCore.Performance
            and PsychopatzCore.Performance.Animations or nil
        if Anims and type(Anims.ResolvePlayer) == "function" then
            local resolved = Anims.ResolvePlayer(resolvedID, {
                actorID = opts.actorID or playerName(player),
                intensity = opts.intensity,
            })
            if resolved then
                style = resolved.style
                role = resolved.role or role
                phase = phase or resolved.phase
                durationMs = durationMs or resolved.durationMs
                resolvedID = resolved.id
            end
        end
    end

    if type(style) ~= "string" or style == "" then
        return fail("player_anim_vars_unresolved")
    end
    phase = (type(phase) == "string" and phase ~= "") and phase or "play"
    durationMs = math.max(250, math.min(10000, tonumber(durationMs) or 2200))

    local owner = tostring(opts.owner or "PsychopatzCore.Conversation.PlayerEmotion")
    if Player.active then
        if Player.active.mode ~= "player_anim_vars" and Player.active.owner ~= owner then
            return fail("animation_owned_by_other")
        end
        stopInternal(Player.active, "replaced")
    end

    local startedAt = tonumber(opts.now) or nowMillis()
    player:setVariable("PNC_AnimActive", true)
    player:setVariable("PNC_AnimStyle", style)
    player:setVariable("PNC_AnimRole", role)
    player:setVariable("PNC_AnimPhase", phase)

    local active = {
        mode = "player_anim_vars",
        body = player,
        playerName = playerName(player),
        owner = owner,
        startedAt = startedAt,
        expiresAt = startedAt + durationMs,
        entry = {
            id = resolvedID,
            style = style,
            role = role,
            phase = phase,
            anim = resolvedID,
            durationMs = durationMs,
        },
    }
    active.handle = {
        controller = Player,
        owner = owner,
        record = active,
    }
    Player.active = active
    setResult(true, "player_anim_vars_started")
    return true, resolvedID, active.handle
end

function Player.ClearAnimVars(player, reason)
    local active = Player.active
    if active and active.mode == "player_anim_vars" then
        return stopInternal(active, reason or "cleared")
    end
    clearAnimVarsOnBody(player or Player.ResolveLocalPlayer())
    return true, reason or "cleared"
end

function Player.Stop(handle, reason)
    local active = Player.active
    if not active then return fail("nothing_playing") end
    if not handle then return fail("animation_handle_required") end
    if handle ~= active.handle then
        return fail("animation_handle_not_active")
    end
    return stopInternal(active, reason or "stopped")
end

function Player.Replay(handle)
    local active = Player.active
    if not active then return fail("nothing_playing") end
    if not handle then return fail("animation_handle_required") end
    if handle ~= active.handle then
        return fail("animation_handle_not_active")
    end
    if not active.entry then
        return fail("nothing_playing")
    end
    local entry, owner = active.entry, active.owner
    local stopped, reason = stopInternal(active, "replay")
    if not stopped then return false, reason end
    return Player.Play(active.body, entry, {
        owner = owner,
        loop = Player.loopEnabled,
        actionEvents = active.actionEvents,
    })
end

function Player.IsLoopEnabled()
    return Player.loopEnabled == true
end

function Player.SetLoopEnabled(enabled)
    Player.loopEnabled = enabled == true
    local active = Player.active
    if active then
        active.loopRequested = Player.loopEnabled
        if active.action then active.action.loopRequested = Player.loopEnabled end
    end
    return setResult(true, Player.loopEnabled and "loop_enabled" or "loop_disabled")
end

function Player.ToggleLoop()
    return Player.SetLoopEnabled(not Player.loopEnabled)
end

function Player.GetActiveRecord()
    return Player.active
end

function Player.GetActiveHandle()
    return Player.active and Player.active.handle or nil
end

function Player.HoldCurrentFrame()
    return fail("action_context_has_no_safe_frame_freeze")
end

function Player.IsHoldPoseEnabled()
    return false
end

function Player.SetHoldPose()
    return fail("action_context_has_no_safe_pose_hold")
end

function Player.Maintain(nowOverride)
    local active = Player.active
    if not active then return false end

    local player = active.mode == "player_anim_vars" and active.body or Player.ResolveLocalPlayer()
    if active.mode ~= "player_anim_vars" and player ~= active.body then
        stopInternal(active, "local_player_changed")
        return false
    end
    local valid, reason = Player.Validate(player)
    if not valid then
        stopInternal(active, reason)
        return false
    end

    if active.mode == "player_anim_vars" then
        local interrupted, intReason = playerInterruptRequested(player)
        if interrupted then
            stopInternal(active, intReason or "player_interrupted")
            return false
        end
        local current = tonumber(nowOverride) or nowMillis()
        if current >= (tonumber(active.expiresAt) or 0) then
            stopInternal(active, "player_anim_vars_finished")
            return false
        end
        return true
    end

    if active.mode == "player_emote_state" then
        local emote = currentEmote(player)
        if emote ~= active.entry.emote and emote ~= nil and emote ~= "" then
            Player.active = nil
            setResult(true, "player_emote_finished")
            return false
        end
        if not emotePlaying(player) then
            if cancelActionPressed(player) then
                Player.active = nil
                setResult(true, "player_emote_cancelled")
                return false
            end
            if active.loopRequested then
                player:playEmote(tostring(active.entry.emote))
                active.loopCount = (tonumber(active.loopCount) or 0) + 1
                active.startedAt = nowMillis()
                setResult(true, "player_emote_replayed")
                return true
            end
            Player.active = nil
            setResult(true, "player_emote_finished")
            return false
        end
        return true
    end

    local queue = actionQueue(player)
    if active.finished or not queue or queue.current ~= active.action then
        Player.active = nil
        return false
    end
    return true
end

function Player.Runtime()
    local active = Player.active
    local currentPlayer = Player.ResolveLocalPlayer()
    local playerValid, playerReason = Player.Validate(currentPlayer)
    local busy = currentPlayer and not queueIsIdle(currentPlayer) or false
    if playerValid and busy and not active then playerReason = "player_action_busy" end

    local action = active and active.action or nil
    local javaAction = action and action.action or nil
    local actionTime = javaAction and javaAction.getCurrentTime
        and tonumber(javaAction:getCurrentTime()) or nil
    local actionDuration = action and action.getDuration
        and tonumber(action:getDuration()) or nil
    local entry = active and active.entry or nil
    return {
        active = active ~= nil,
        mode = active and active.mode or nil,
        owner = active and active.owner or nil,
        playerAvailable = currentPlayer ~= nil,
        playerReady = playerValid == true and not busy,
        playerBusy = busy,
        playerReason = playerReason,
        playerName = active and active.playerName
            or (currentPlayer and playerName(currentPlayer) or nil),
        requestedState = entry and entry.state or nil,
        requestedAction = entry and entry.action or nil,
        requestedEmote = entry and entry.emote or nil,
        requestedClip = entry and entry.anim or nil,
        node = entry and entry.node or nil,
        looped = entry and entry.looped == true or false,
        loopRequested = active and active.loopRequested == true or false,
        loopCount = active and tonumber(active.loopCount) or 0,
        actionTime = actionTime,
        actionDuration = actionDuration,
        actionSource = entry and (entry.bridgePath or entry.path) or nil,
        result = Player.lastResult,
    }
end

function Player.Dump()
    local runtime = Player.Runtime()
    print("[PsychopatzCore][ANIMATION] active=" .. tostring(runtime.active)
        .. " player=" .. tostring(runtime.playerName or "-")
        .. " mode=" .. tostring(runtime.mode or "-")
        .. " action=" .. tostring(runtime.requestedAction or "-")
        .. " emote=" .. tostring(runtime.requestedEmote or "-")
        .. " node=" .. tostring(runtime.node or "-")
        .. " clip=" .. tostring(runtime.requestedClip or "-")
        .. " loop=" .. tostring(runtime.loopRequested)
        .. " repeats=" .. tostring(runtime.loopCount or 0)
        .. " time=" .. tostring(runtime.actionTime or "-"))
    return runtime
end

local WATCHGUARD_INTERVAL_MS = 1500
local WATCHGUARD_ORPHAN_GRACE_MS = 2500
Player._animVarOwners = type(Player._animVarOwners) == "table" and Player._animVarOwners or {}
Player._watchguardOrphanSince = Player._watchguardOrphanSince or nil
Player._watchguardNextAt = Player._watchguardNextAt or 0

function Player.RegisterAnimVarOwner(ownerID, checkFn)
    if type(ownerID) ~= "string" or ownerID == "" or type(checkFn) ~= "function" then
        return false
    end
    Player._animVarOwners[ownerID] = checkFn
    return true
end

function Player.UnregisterAnimVarOwner(ownerID)
    if type(ownerID) ~= "string" or ownerID == "" then return false end
    Player._animVarOwners[ownerID] = nil
    return true
end

local function hasAnimVarsActive(player)
    if not player then return false end
    if player.getVariableBoolean then
        local ok, v = pcall(player.getVariableBoolean, player, "PNC_AnimActive")
        if ok and v == true then return true end
    end
    if player.getVariableString then
        local ok, s = pcall(player.getVariableString, player, "PNC_AnimActive")
        if ok and tostring(s or "") == "true" then return true end
    end
    return false
end

local function isOwnedExternally(player)
    for _, checkFn in pairs(Player._animVarOwners) do
        if type(checkFn) == "function" then
            local ok, owned = pcall(checkFn, player)
            if ok and owned == true then return true end
        end
    end
    return false
end

function Player.WatchguardCheck(nowOverride, playerOverride)
    local now = tonumber(nowOverride) or nowMillis()
    if nowOverride == nil and now < (tonumber(Player._watchguardNextAt) or 0) then
        return false, "throttled"
    end
    Player._watchguardNextAt = now + WATCHGUARD_INTERVAL_MS

    if Player.active ~= nil then
        Player._watchguardOrphanSince = nil
        return false, "owned_by_controller"
    end

    local player = playerOverride or Player.ResolveLocalPlayer()
    if not player or not hasAnimVarsActive(player) then
        Player._watchguardOrphanSince = nil
        return false, "clean"
    end

    if isOwnedExternally(player) then
        Player._watchguardOrphanSince = nil
        return false, "owned_externally"
    end

    local since = tonumber(Player._watchguardOrphanSince)
    if not since then
        Player._watchguardOrphanSince = now
        return false, "orphan_grace"
    end
    if (now - since) < WATCHGUARD_ORPHAN_GRACE_MS then
        return false, "orphan_grace"
    end

    clearAnimVarsOnBody(player)
    Player._watchguardOrphanSince = nil
    setResult(true, "watchguard_cleared_orphan_anim_vars")
    print("[PsychopatzCore][WATCHGUARD] cleared orphaned player AnimVars after "
        .. tostring(now - since) .. "ms")
    return true, "watchguard_cleared_orphan_anim_vars"
end

local function onTick()
    if Player.active ~= nil then
        Player.Maintain()
    else
        Player.WatchguardCheck()
    end
end

if not Player._tickHook then
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not tickBus then
        local mod = require "PsychopatzCore/Events/PC_TickBus"
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
    end
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("pc.player_animation", onTick, {
            priority = 30,
            isActive = function()
                return Player.active ~= nil
                    or nowMillis() >= (tonumber(Player._watchguardNextAt) or 0)
            end,
        })
        Player._tickHook = true
    end
end

local function onResetLua()
    if Player.active then
        stopInternal(Player.active, "lua_reset")
    else
        clearAnimVarsOnBody(Player.ResolveLocalPlayer())
    end
    Player._watchguardOrphanSince = nil
end

if Events and Events.OnResetLua and Events.OnResetLua.Add
    and not Player._resetHook
then
    Events.OnResetLua.Add(onResetLua)
    Player._resetHook = true
end

if staleActiveAtLoad and Player.active == staleActiveAtLoad then
    stopInternal(staleActiveAtLoad, "module_reload")
end

return Player
