-- Shared group bond plan builders and default cross-mod template registration.
return function(Generator, Internal)
    local hashInt = Internal.hashInt
    local isFemaleActor = Internal.isFemaleActor
    local surnameOf = Internal.surnameOf

    local function parentKindFor(actor)
        return isFemaleActor(actor) and "mother" or "father"
    end

    local function siblingKindFor(actor)
        return isFemaleActor(actor) and "sister" or "brother"
    end

    local function buildDeclarativePlan(spec)
        return function(actors, seed, ctx)
            local links = {}
            local identities = {}
            local count = #actors
            local h = hashInt(tostring(seed) .. ":decl_tpl")
            local famId = "fam:" .. tostring(ctx.groupID or ctx.seed or seed)
            local familySurname = surnameOf(actors[1]) or "Hayes"
            for idx, roleDef in ipairs(spec.roles or {}) do
                if idx <= count and type(roleDef) == "table" then
                    local minA = tonumber(roleDef.minAge) or 22
                    local maxA = tonumber(roleDef.maxAge) or math.max(minA, 45)
                    local span = math.max(1, maxA - minA + 1)
                    identities[idx] = {
                        familyId = roleDef.sharedFamily == true and famId or nil,
                        surname = roleDef.sharedSurname == true and familySurname or nil,
                        age = minA + ((h + idx * 13) % span),
                    }
                end
            end
            for _, l in ipairs(spec.links or {}) do
                local a, b = tonumber(l.a), tonumber(l.b)
                if a and b and a <= count and b <= count and a ~= b then
                    local kindAB = l.kindAB
                    if kindAB == "parent" then
                        kindAB = parentKindFor(actors[b])
                    elseif kindAB == "sibling" then
                        kindAB = siblingKindFor(actors[b])
                    end
                    links[#links + 1] = {
                        a = a, b = b, kindAB = kindAB, kindBA = l.kindBA,
                        standingAB = l.standingAB, standingBA = l.standingBA,
                    }
                end
            end
            return { links = links, identities = identities }
        end
    end

    local function buildFamilyUnitPlan(actors, seed, ctx)
        local links = {}
        local identities = {}
        local count = #actors
        local famId = "fam:" .. tostring(ctx.groupID or ctx.seed or seed)
        local familySurname = surnameOf(actors[1]) or "Hayes"

        -- Member 1 is primary parent (age 44-56), Member 2 is either second parent (spouse)
        -- when count >= 3 and roll hits, or adult child (age 20-28).
        local h = hashInt(tostring(seed) .. ":fam_shape")
        local baseParentAge = 44 + (h % 13)
        local childAge = math.max(19, baseParentAge - (22 + ((h / 7) % 8)))
        local hasTwoParents = count >= 3 and ((h % 3) ~= 0)

        identities[1] = { familyId = famId, age = baseParentAge, surname = familySurname }
        if hasTwoParents then
            local p2Age = math.max(40, baseParentAge + ((h % 5) - 2))
            identities[2] = { familyId = famId, age = p2Age, surname = familySurname }
            links[#links + 1] = { a = 1, b = 2, kindAB = "spouse" }

            -- Remaining members up to 4 are children (siblings to each other); 5+ are family friends.
            local childIndices = {}
            for i = 3, math.min(count, 4) do
                local cAge = math.max(18, math.floor(childAge) - ((i - 3) * 3))
                identities[i] = { familyId = famId, age = cAge, surname = familySurname }
                links[#links + 1] = { a = i, b = 1, kindAB = parentKindFor(actors[1]) }
                links[#links + 1] = { a = i, b = 2, kindAB = parentKindFor(actors[2]) }
                childIndices[#childIndices + 1] = i
            end
            if #childIndices >= 2 then
                links[#links + 1] = {
                    a = childIndices[1],
                    b = childIndices[2],
                    kindAB = siblingKindFor(actors[childIndices[2]]),
                }
            end
            for i = 5, count do
                links[#links + 1] = { a = i, b = 1, kindAB = "friend" }
            end
        else
            -- Single parent + 1..2 children, plus optional friend(s)
            local maxChild = math.min(count, 3)
            for i = 2, maxChild do
                local cAge = math.max(18, math.floor(childAge) - ((i - 2) * 3))
                identities[i] = { familyId = famId, age = cAge, surname = familySurname }
                links[#links + 1] = { a = i, b = 1, kindAB = parentKindFor(actors[1]) }
            end
            if maxChild >= 3 then
                links[#links + 1] = {
                    a = 2,
                    b = 3,
                    kindAB = siblingKindFor(actors[3]),
                }
            end
            for i = maxChild + 1, count do
                local friendTarget = ((i % 2) == 0) and 1 or 2
                links[#links + 1] = { a = i, b = friendTarget, kindAB = "friend" }
            end
        end
        return { links = links, identities = identities }
    end

    local function buildSiblingsAndFriendsPlan(actors, seed, ctx)
        local links = {}
        local identities = {}
        local count = #actors
        local famId = "fam:" .. tostring(ctx.groupID or ctx.seed or seed)
        local familySurname = surnameOf(actors[1]) or "Carter"
        local h = hashInt(tostring(seed) .. ":sib_shape")
        local age1 = 24 + (h % 12)
        local age2 = math.max(18, age1 - (2 + (h % 5)))

        identities[1] = { familyId = famId, age = age1, surname = familySurname }
        identities[2] = { familyId = famId, age = age2, surname = familySurname }
        links[#links + 1] = { a = 1, b = 2, kindAB = siblingKindFor(actors[2]) }

        for i = 3, count do
            identities[i] = { age = 22 + ((h + i * 7) % 16) }
            if i == 3 and ((h % 3) == 0) then
                -- Partner of sibling 1, friend of sibling 2 (zero bloodline conflict)
                links[#links + 1] = { a = 1, b = 3, kindAB = "lover" }
                links[#links + 1] = { a = 2, b = 3, kindAB = "friend" }
            else
                links[#links + 1] = { a = 1, b = i, kindAB = "friend" }
                if i <= 4 then
                    links[#links + 1] = { a = 2, b = i, kindAB = "friend" }
                end
            end
        end
        return { links = links, identities = identities }
    end

    local function buildCoupleAndCrewPlan(actors, seed)
        local links = {}
        local identities = {}
        local count = #actors
        local h = hashInt(tostring(seed) .. ":couple_shape")
        local isSpouse = (h % 2) == 0
        local age1 = 25 + (h % 18)
        local age2 = math.max(20, age1 + ((h % 7) - 3))
        local sharedSurname = isSpouse and (surnameOf(actors[1]) or "Bennett") or nil

        identities[1] = { age = age1, surname = sharedSurname }
        identities[2] = { age = age2, surname = sharedSurname }
        links[#links + 1] = { a = 1, b = 2, kindAB = isSpouse and "spouse" or "lover" }

        for i = 3, count do
            identities[i] = { age = 21 + ((h + i * 11) % 24) }
            if i == count and count >= 4 and (h % 4) == 0 then
                links[#links + 1] = { a = 1, b = i, kindAB = "rival" }
                links[#links + 1] = { a = 2, b = i, kindAB = "friend" }
            else
                links[#links + 1] = { a = 1, b = i, kindAB = "friend" }
            end
        end
        return { links = links, identities = identities }
    end

    local function buildFracturedCrewPlan(actors, seed)
        local links = {}
        local identities = {}
        local count = #actors
        local h = hashInt(tostring(seed) .. ":fractured_shape")
        for i = 1, count do
            identities[i] = { age = 22 + ((h + i * 9) % 25) }
        end
        local tensionKind = ((h % 3) == 0) and "ex_lover" or "rival"
        links[#links + 1] = { a = 1, b = 2, kindAB = tensionKind }
        if count >= 3 then
            links[#links + 1] = { a = 1, b = 3, kindAB = "close_friend" }
            links[#links + 1] = { a = 2, b = 3, kindAB = "friend" }
        end
        for i = 4, count do
            local ally = ((i % 2) == 0) and 1 or 2
            links[#links + 1] = { a = ally, b = i, kindAB = "friend" }
        end
        return { links = links, identities = identities }
    end

    local function buildFoundFamilySquadPlan(actors, seed)
        local links = {}
        local identities = {}
        local count = #actors
        local h = hashInt(tostring(seed) .. ":squad_shape")
        for i = 1, count do
            identities[i] = { age = 23 + ((h + i * 7) % 26) }
        end
        links[#links + 1] = { a = 1, b = 2, kindAB = "close_friend" }
        for i = 3, count do
            links[#links + 1] = { a = 1, b = i, kindAB = "friend" }
            if i <= 4 then
                links[#links + 1] = { a = i - 1, b = i, kindAB = "friend" }
            end
        end
        return { links = links, identities = identities }
    end

    Internal.buildDeclarativePlan = buildDeclarativePlan

    function Internal.registerDefaults()
        if Generator._defaultsLoaded == true then return end
        Generator._defaultsLoaded = true

        Generator.RegisterTemplate("family_unit", {
            minMembers = 2,
            weights = {
                default = 24, refugee = 38, settler = 34, survivor = 28,
                scavenger = 20, trader = 22, merchant = 22, caravan = 20,
                looter = 8, bandit = 8, raider = 8,
            },
            plan = buildFamilyUnitPlan,
        })
        Generator.RegisterTemplate("siblings_and_friends", {
            minMembers = 2,
            weights = {
                default = 22, refugee = 24, settler = 22, trader = 20,
                scavenger = 24, looter = 18, bandit = 18,
            },
            plan = buildSiblingsAndFriendsPlan,
        })
        Generator.RegisterTemplate("couple_and_crew", {
            minMembers = 2,
            weights = {
                default = 22, refugee = 20, settler = 24, trader = 20,
                scavenger = 20, looter = 14, bandit = 14,
            },
            plan = buildCoupleAndCrewPlan,
        })
        Generator.RegisterTemplate("fractured_crew", {
            minMembers = 2,
            weights = {
                default = 14, refugee = 6, settler = 8, trader = 10,
                scavenger = 18, looter = 42, bandit = 42, raider = 42,
            },
            plan = buildFracturedCrewPlan,
        })
        Generator.RegisterTemplate("found_family_squad", {
            minMembers = 2,
            weights = {
                default = 18, trader = 28, merchant = 28, caravan = 28,
                militia = 35, guard = 35, looter = 18,
            },
            plan = buildFoundFamilySquadPlan,
        })
    end
end
