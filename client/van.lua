-- The van and its guards. The nearest player's game makes them; after that whoever has control of them runs what they do.
local group = select(2, AddRelationshipGroup('RSG_VAN_GUARD'))
SetRelationshipBetweenGroups(1, group, group)
local DRIVE = joaat('SCRIPT_TASK_VEHICLE_DRIVE_TO_COORD')
local WANDER = joaat('SCRIPT_TASK_VEHICLE_DRIVE_WANDER')
local STYLE = 786603   -- how the game drives it: stops for lights and goes around things
local REAR = { 2, 3 }  -- the two rear doors
local ready = {}       -- [van id] = the entity this game has set up
local told = {}        -- [van id] = the last point its driver was sent to
local blownAt = {}     -- [van id] = time of the last report

---------------------------------------------------------------- making it
local function netOf(ent)
    local tries = 0
    while not NetworkGetEntityIsNetworked(ent) and tries < 40 do NetworkRegisterEntityAsNetworked(ent) Wait(25) tries = tries + 1 end
    return NetworkGetNetworkIdFromEntity(ent)
end

local function arm(ped)
    local cfg = Config.Guards
    SetEntityAsMissionEntity(ped, true, true)
    SetPedRelationshipGroupHash(ped, group)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetPedMoney(ped, 0)
    SetPedMaxHealth(ped, 200)
    SetEntityHealth(ped, cfg.health)
    GiveWeaponToPed(ped, joaat(cfg.weapon), 250, false, true)
    SetPedAccuracy(ped, cfg.accuracy)
    SetPedCombatAttributes(ped, 5, true)   -- fights armed people
    SetPedCombatAttributes(ped, 46, true)  -- never gives up
    SetPedCombatAttributes(ped, 1, false)  -- does not fight from the van
    SetPedCombatAttributes(ped, 3, true)   -- gets out of it
    SetPedFleeAttributes(ped, 0, false)
end

RegisterNetEvent('rsg-securityvan:client:make', function(d)
    local points = Config.Routes[d.route].points
    local a, b = points[1], points[2]
    local model, guard = Van.model('stockade'), Van.model(Config.Guards.model)
    if not model or not guard then return end
    RequestCollisionAtCoord(a.x, a.y, a.z)
    local ents = { CreateVehicle(model, a.x, a.y, a.z + 1.0, GetHeadingFromVector_2d(b.x - a.x, b.y - a.y), true, true) }
    local van = ents[1]
    if van ~= 0 then
        SetEntityAsMissionEntity(van, true, true)
        SetEntityLoadCollisionFlag(van, true)
        SetVehicleOnGroundProperly(van)
        SetVehicleEngineOn(van, true, true, false)
        SetVehicleDoorsLocked(van, 7) -- nobody gets in, but it can be damaged
        SetEntityMaxHealth(van, 1000)
        SetEntityHealth(van, 1000)
        for seat = -1, 0 do
            local ped = CreatePedInsideVehicle(van, 26, guard, seat, true, true)
            if ped ~= 0 then
                ents[#ents + 1] = ped
                arm(ped)
            end
        end
    end
    SetModelAsNoLongerNeeded(model)
    SetModelAsNoLongerNeeded(guard)
    local nets = {}
    if #ents == 3 then
        for i, e in ipairs(ents) do nets[i] = netOf(e) end
        Wait(300)
    end
    if #nets == 3 and Callback.await('made', d.id, nets) then return end
    for _, e in ipairs(ents) do if e ~= 0 and DoesEntityExist(e) then DeleteEntity(e) end end
end)

---------------------------------------------------------------- what it does
-- Settings of the game's own script. Not all of them travel over the network, so every game sets them for itself.
local function setup(v, van)
    if ready[v.id] == van then return end
    ready[v.id] = van
    SetVehicleTyresCanBurst(van, false)
    SetVehicleStrong(van, true)
    SetVehicleExplodesOnHighExplosionDamage(van, false)
    SetVehicleDamageScale(van, 0.3)
    for _, door in ipairs(REAR) do SetVehicleIndividualDoorsLocked(van, door, 2) end
end

local function mine(ent) return ent and NetworkHasControlOfEntity(ent) end

local function drive(v, van, driver)
    if IsPedDeadOrDying(driver, true) or GetVehiclePedIsIn(driver, false) ~= van then return end
    local p = Config.Routes[v.route].points[v.next]
    local status = GetScriptTaskStatus(driver, p and DRIVE or WANDER)
    if told[v.id] == v.next and status ~= 7 then return end -- 7: has no such task
    told[v.id] = v.next
    if p then TaskVehicleDriveToCoord(driver, van, p.x, p.y, p.z, Config.DriveSpeed, 0, GetEntityModel(van), STYLE, 10.0, -1.0)
    else TaskVehicleDriveWander(driver, van, Config.DriveSpeed, STYLE) end
end

-- The nearest player who is on their feet or in a car, as seen from a guard.
local function target(ped)
    local pos, best, gap = GetEntityCoords(ped), nil, 80.0
    for _, id in ipairs(GetActivePlayers()) do
        local p = GetPlayerPed(id)
        local d = p ~= 0 and not IsPedDeadOrDying(p, true) and #(GetEntityCoords(p) - pos)
        if d and d < gap then best, gap = p, d end
    end
    return best
end

local function fight(van, ped, driver)
    if IsPedDeadOrDying(ped, true) then return end
    if van and GetVehiclePedIsIn(ped, false) == van then
        if GetEntitySpeed(van) > Config.StopSpeed then
            if ped == driver then TaskVehicleTempAction(ped, van, 27, 2500) end -- brakes until it stands
        elseif not GetIsTaskActive(ped, 2) then TaskLeaveVehicle(ped, van, 256) end
        return
    end
    if IsPedInCombat(ped, 0) then return end
    local t = target(ped)
    if t then TaskCombatPed(ped, t, 0, 16) end
end

-- The doors are open for everybody: also in games where the bomb did not break them.
local function openDoors(v, van)
    if ready[v.id] == 'open' then return end
    ready[v.id] = 'open'
    for _, door in ipairs(REAR) do
        SetVehicleIndividualDoorsLocked(van, door, 1)
        if mine(van) and not HaveVehicleRearDoorsBeenBlownOpenByStickybomb(van) then SetVehicleDoorBroken(van, door, false) end
    end
end

local function step(route, v)
    v.route = route
    local van = v.nets and Van.entity(v.nets[1])
    if not van then return end
    if v.stage == 'open' then openDoors(v, van) else
        setup(v, van)
        if HaveVehicleRearDoorsBeenBlownOpenByStickybomb(van) and GetGameTimer() - (blownAt[v.id] or -5000) > 1500 then
            blownAt[v.id] = GetGameTimer()
            TriggerServerEvent('rsg-securityvan:server:blown', v.id)
        end
    end
    local driver, noticed = Van.entity(v.nets[2]), false
    for i = 2, 3 do
        local ped = Van.entity(v.nets[i])
        if ped then
            if v.stage == 'rolling' then
                noticed = noticed or IsPedInCombat(ped, 0) or IsPedBeingJacked(ped)
            elseif mine(ped) then fight(van, ped, driver) end
        end
    end
    if v.stage ~= 'rolling' then return end
    if noticed then TriggerServerEvent('rsg-securityvan:server:alarm', v.id) end
    if mine(driver) then drive(v, van, driver) end
end

CreateThread(function()
    while true do
        Wait(next(Van.list) and 1000 or 2000)
        local ids = {}
        for route, v in pairs(Van.list) do
            ids[v.id] = true
            local ok, err = pcall(step, route, v)
            if not ok then print(('^1[rsg-securityvan] %s^0'):format(err)) end
        end
        for _, t in ipairs({ ready, told, blownAt }) do for id in pairs(t) do if not ids[id] then t[id] = nil end end end
    end
end)
