-- Built-in Core destination scorers for PsychopatzDestinationDirector.
local Role = {}

function Role.attach(Director)
    local I = Director.Internal
    local ScavengeLedger = I.ScavengeLedger
    local CorridorGraph = I.CorridorGraph
    local Diplomacy = I.Diplomacy

    function Director.InstallBuiltinScorers()
        Director.RegisterScorer("core.resources", {
            priority = 10,
            score = function(ctx)
                if type(ctx.resourceValueFn) == "function" then
                    local val, needs = ctx.resourceValueFn(ctx.group, ctx.location)
                    return (tonumber(val) or 0) * (tonumber(ctx.profile.resourceWeight) or 1.0), needs
                end
                local pot = type(ctx.location.resourcePotential) == "table"
                    and ctx.location.resourcePotential or {}
                local sum = (tonumber(pot.food) or 0) + (tonumber(pot.water) or 0)
                    + (tonumber(pot.medical) or 0) + (tonumber(pot.supplies) or 0)
                return (sum * 0.4) * (tonumber(ctx.profile.resourceWeight) or 1.0)
            end,
        })

        Director.RegisterScorer("core.distance", {
            priority = 15,
            score = function(ctx)
                return -(tonumber(ctx.distance) or 0) / 10 * (tonumber(ctx.profile.distanceWeight) or 0.08)
            end,
        })

        Director.RegisterScorer("core.danger", {
            priority = 20,
            score = function(ctx)
                return -(tonumber(ctx.location.danger) or 0) * (tonumber(ctx.profile.dangerWeight) or 1.1)
            end,
        })

        Director.RegisterScorer("core.unvisited", {
            priority = 25,
            score = function(ctx)
                local visited = type(ctx.group.visited) == "table" and ctx.group.visited or nil
                if visited and visited[ctx.location.id] then return 0 end
                return tonumber(ctx.profile.unvisitedBonus) or 22
            end,
        })

        Director.RegisterScorer("core.tags", {
            priority = 30,
            score = function(ctx)
                local weights = type(ctx.profile.tagWeights) == "table" and ctx.profile.tagWeights or nil
                local tags = type(ctx.location.tags) == "table" and ctx.location.tags or nil
                if not weights or not tags then return 0 end
                local sum = 0
                for tag, enabled in pairs(tags) do
                    if enabled == true and weights[tag] ~= nil then
                        sum = sum + (tonumber(weights[tag]) or 0)
                    end
                end
                return sum
            end,
        })

        Director.RegisterScorer("core.scavenge_depletion", {
            priority = 35,
            score = function(ctx)
                local val = -(tonumber(ctx.location.scavengedLevel) or 0) * 0.65
                if ScavengeLedger and type(ScavengeLedger.GetDepletion) == "function"
                    and ctx.location.type ~= "SETTLEMENT"
                then
                    local dep = ScavengeLedger.GetDepletion(
                        ctx.location.x, ctx.location.y, ctx.worldAgeHours
                    )
                    if dep >= (ScavengeLedger.EXHAUSTED_THRESHOLD or 0.9) then
                        val = val - 180
                    elseif dep > 0 then
                        val = val - (dep * 90)
                    end
                end
                return val
            end,
        })

        Director.RegisterScorer("core.recent_threat", {
            priority = 40,
            score = function(ctx)
                local avoided = type(ctx.group.recentAvoidedLocations) == "table"
                    and ctx.group.recentAvoidedLocations[ctx.location.id] or 0
                return (tonumber(avoided) or 0) > ctx.worldAgeHours and -250 or 0
            end,
        })

        Director.RegisterScorer("core.mission_and_home", {
            priority = 45,
            score = function(ctx)
                local g, loc = ctx.group, ctx.location
                local homeID = g.homeCommunityId or g.homeCommunityID
                local locCID = loc.communityId or loc.communityID
                if homeID and (tonumber(g.carriedSupplies) or 0) >= 24
                    and (loc.type == "SETTLEMENT" or locCID == homeID)
                then return 120 end
                if g.mission == "RETURN_HOME" and homeID and loc.type == "SETTLEMENT" then return 40 end
                if g.mission == "REST" and type(loc.tags) == "table" and loc.tags.SAFE == true then return 30 end
                if loc.type == "SETTLEMENT" and (tonumber(ctx.profile.settlementPreference) or 0) ~= 0 then
                    return tonumber(ctx.profile.settlementPreference) or 0
                end
                return 0
            end,
        })

        Director.RegisterScorer("core.looter_raid", {
            priority = 50,
            scope = { locationType = "SETTLEMENT" },
            score = function(ctx)
                if Diplomacy and type(Diplomacy.IsLooterType) == "function"
                    and Diplomacy.IsLooterType(ctx.group.groupType)
                then return 65 end
                return 0
            end,
        })

        Director.RegisterScorer("core.trader_shortage_demand", {
            priority = 55,
            scope = { locationType = "SETTLEMENT" },
            score = function(ctx)
                local upType = string.upper(tostring(ctx.group.groupType or ""))
                if upType ~= "TRADER" and upType ~= "CARAVAN" then return 0 end
                if not (CorridorGraph and CorridorGraph.State and CorridorGraph.State.anchors) then return 0 end
                local loc = ctx.location
                local cid = loc.communityId or loc.communityID
                    or (type(loc.sourceSite) == "table" and loc.sourceSite.occupantCommunityID)
                local anchor = cid and CorridorGraph.State.anchors[tostring(cid)] or nil
                if not anchor then return 0 end
                if anchor.demandLevel == "critical" then return 140 end
                if anchor.demandLevel == "shortage" then return 85 end
                return 0
            end,
        })

        Director.RegisterScorer("core.desperation", {
            priority = 60,
            score = function(ctx)
                if Diplomacy and type(Diplomacy.ComputeDesperation) == "function" then
                    local desp = Diplomacy.ComputeDesperation(ctx.group)
                    if desp >= (Diplomacy.DESPERATION_HOSTILE_THRESHOLD or 0.75) then
                        local pot = type(ctx.location.resourcePotential) == "table"
                            and ctx.location.resourcePotential or {}
                        return ((tonumber(pot.food) or 0) + (tonumber(pot.water) or 0)) * 0.25
                    end
                end
                return 0
            end,
        })
    end
end

return Role
