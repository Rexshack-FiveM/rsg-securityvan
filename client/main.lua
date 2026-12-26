-- The map, the panel, the case and what the other file shares. The server decides everything that matters.
Van = { list = {}, run = nil, busy = false } -- list: [route] = the van as the server sees it; run: a case on its way
local blips, police, panelOn = {}, nil, false
local prop, zone -- the case behind the van: { id, object }, and its target zone

function Van.notify(key, kind, ...) exports['rsg-core']:Notify({ description = L(key, ...), type = kind, icon = 'lock' }) end

local function load(request, loaded, name, ms)
    local limit = GetGameTimer() + ms
    request(name)
    while not loaded(name) and GetGameTimer() < limit do Wait(10) end
    return loaded(name)
end
function Van.model(name)
    local hash = joaat(name)
    return IsModelInCdimage(hash) and load(RequestModel, HasModelLoaded, hash, 8000) and hash or nil
end

function Van.entity(net)
    if net and NetworkDoesNetworkIdExist(net) then
        local ent = NetworkGetEntityFromNetworkId(net)
        if ent ~= 0 and DoesEntityExist(ent) then return ent end
    end
end

-- Where a van is right now, as well as this player can know.
function Van.pos(v)
    if v.case then return v.case end
    local ent = v.nets and Van.entity(v.nets[1])
    return ent and GetEntityCoords(ent) or v.pos
end

---------------------------------------------------------------- map
local function makeBlip(pos, cfg, key)
    local b = AddBlipForCoord(pos.x, pos.y, pos.z)
    SetBlipSprite(b, cfg.sprite)
    SetBlipColour(b, cfg.colour)
    SetBlipScale(b, cfg.scale)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(L(key))
    EndTextCommandSetBlipName(b)
    return b
end
local function removeBlip(route)
    if blips[route] and DoesBlipExist(blips[route]) then RemoveBlip(blips[route]) end
    blips[route] = nil
end

CreateThread(function()
    while Config.BlipRange do
        local me = GetEntityCoords(PlayerPedId())
        for route in pairs(blips) do if not Van.list[route] then removeBlip(route) end end
        for route, v in pairs(Van.list) do
            local pos = Van.pos(v)
            if v.crew or #(me - pos) > Config.BlipRange then removeBlip(route) -- vans of players are not on the map
            elseif blips[route] then SetBlipCoords(blips[route], pos.x, pos.y, pos.z)
            else
                blips[route] = makeBlip(pos, Config.Blip, 'blip_van')
                SetBlipAsShortRange(blips[route], true)
            end
        end
        Wait(500)
    end
end)

---------------------------------------------------------------- panel
-- The van the player is busy with: the nearest one within 100 metres that is attacked or open, or any with a bomb in hand.
local function current()
    local me, best, gap = GetEntityCoords(PlayerPedId()), nil, 100.0
    local bomb = GetSelectedPedWeapon(PlayerPedId()) == joaat(Config.Bomb.item.weapon.hash)
    for _, v in pairs(Van.list) do
        local own = v.crew == GetPlayerServerId(PlayerId())
        local d = v.nets and not own and (v.stage ~= 'rolling' or bomb) and #(me - Van.pos(v))
        if d and d < gap then best, gap = v, d end
    end
    return best
end

function Van.panel()
    local v = not Van.run and current()
    if IsPauseMenuActive() or not (Van.run or v) then
        if panelOn then SendNUIMessage({ action = 'hide' }) panelOn = false end
        return
    end
    panelOn = true
    local d = { action = 'panel', position = Config.PanelPosition, title = L('panel_title'), rows = {}, hints = {} }
    if Van.run then
        local p, c = GetEntityCoords(PlayerPedId()), Van.run.from
        d.status = L('stage_run')
        d.rows[1] = { L('panel_away'), math.max(0, math.ceil(Config.EscapeDistance - #(vector2(p.x, p.y) - vector2(c.x, c.y)))) .. ' m' }
    else
        d.status = L(v.stage == 'open' and 'stage_case' or 'stage_doors')
        if not v.crew then d.rows[1] = { L('panel_guards'), tostring(v.left) } end
        if v.stage ~= 'open' then d.hints[1] = { 'G', L('hint_detonate') } end
    end
    SendNUIMessage(d)
end
CreateThread(function()
    while true do
        Wait(500)
        if panelOn or Van.run or next(Van.list) then Van.panel() end
    end
end)

---------------------------------------------------------------- the case: rsg-target, or a prompt and the E key
local function useTarget() return Config.UseTarget and GetResourceState('rsg-target') == 'started' end
local function canTake()
    return prop ~= nil and not Van.busy and not Van.run and not IsEntityDead(PlayerPedId()) and not IsPedInAnyVehicle(PlayerPedId(), false)
end

local GRAB = 'anim@scripted@player@freemode@tun_prep_ig1_grab_low@male@' -- the one the game uses here
local function take()
    if not canTake() then return end
    Van.busy = true
    local id, ped = prop.id, PlayerPedId()
    local ok, err = pcall(function()
        TaskTurnPedToFaceEntity(ped, prop.object, 600)
        if load(RequestAnimDict, HasAnimDictLoaded, GRAB, 3000) then
            TaskPlayAnim(ped, GRAB, 'grab_low', 8.0, -8.0, 1200, 0, 0.0, false, false, false)
            Wait(700)
            RemoveAnimDict(GRAB)
        end
        local res = Callback.await('take', id)
        if res and res.ok then PlaySoundFrontend(-1, 'PICKUP_DEFAULT', 'HUD_FRONTEND_STANDARD_PICKUPS_SOUNDSET', true)
        else Van.notify(res and res.err or 'err_generic', 'error', res and res.arg) end
    end)
    Van.busy = false
    if not ok then print(('^1[rsg-securityvan] %s^0'):format(err)) end
end

local function dropCase()
    if zone and GetResourceState('rsg-target') == 'started' then exports['rsg-target']:removeZone(zone) end
    if prop and DoesEntityExist(prop.object) then DeleteEntity(prop.object) end
    prop, zone = nil, nil
end
AddEventHandler('onClientResourceStop', function(res) if res == 'rsg-target' then zone = nil end end)

-- Every player has their own copy of the case, so nothing is spawned over the network.
local function placeCase(v)
    local model = Van.model('prop_security_case_01')
    if not model then return end
    local ok, z = GetGroundZFor_3dCoord(v.case.x, v.case.y, v.case.z + 1.0, false)
    local object = CreateObjectNoOffset(model, v.case.x, v.case.y, ok and z or v.case.z - 1.0, false, false, false)
    SetModelAsNoLongerNeeded(model)
    if object == 0 then return end
    PlaceObjectOnGroundProperly(object)
    FreezeEntityPosition(object, true)
    SetEntityCollision(object, false, false)
    prop = { id = v.id, object = object, pos = GetEntityCoords(object) }
end

CreateThread(function()
    while true do
        local wait, me, want = 500, GetEntityCoords(PlayerPedId()), nil
        for _, v in pairs(Van.list) do if v.case and #(me - v.case) < 60.0 then want = v break end end
        if prop and (not want or prop.id ~= want.id) and not Van.busy then dropCase() end
        if want and not prop then placeCase(want) end
        if prop then
            if useTarget() then
                zone = zone or exports['rsg-target']:addSphereZone({ coords = prop.pos, radius = 0.8, name = 'rsg-securityvan', options = {
                    { name = 'securityvan_take', label = L('target_case'), icon = 'fa-solid fa-suitcase', distance = Config.Reach + 0.5, canInteract = canTake, onSelect = function() take() end },
                } })
            elseif #(me - prop.pos) < Config.Reach + 0.5 and canTake() then
                wait = 0
                BeginTextCommandDisplayHelp('STRING')
                AddTextComponentSubstringPlayerName(L('prompt_case'))
                EndTextCommandDisplayHelp(0, false, true, -1)
                if IsControlJustPressed(0, 38) then take() end
            end
        end
        Wait(wait)
    end
end)

---------------------------------------------------------------- from the server
RegisterNetEvent('rsg-securityvan:client:van', function(route, v) Van.list[route] = v end)
RegisterNetEvent('rsg-securityvan:client:pos', function(route, id, pos)
    local v = Van.list[route]
    if v and v.id == id then v.pos = pos end
end)
RegisterNetEvent('rsg-securityvan:client:run', function(run) Van.run = run Van.panel() end)
RegisterNetEvent('rsg-securityvan:client:waypoint', function(route)
    local r = Config.Routes[route]
    if r then SetNewWaypoint(r.points[1].x, r.points[1].y) end
end)

local function removePolice()
    if police and DoesBlipExist(police) then RemoveBlip(police) end
    police = nil
end
RegisterNetEvent('rsg-securityvan:client:alarm', function(pos)
    if not Config.PoliceBlip then return end
    removePolice()
    local b = makeBlip(pos, Config.PoliceBlip, 'blip_alarm')
    police = b
    SetTimeout(Config.PoliceBlip.seconds * 1000, function() if police == b then removePolice() end end)
end)

CreateThread(function()
    local list
    repeat list = Callback.await('vans') if not list then Wait(5000) end until list
    for _, e in ipairs(list) do if not Van.list[e.route] then Van.list[e.route] = e.van end end
end)

-- Back at the character screen.
AddEventHandler('rsg-core:client:dataChanged', function(data)
    if data then return end
    Van.run = nil
    removePolice()
    Van.panel()
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    dropCase()
    removePolice()
    for route in pairs(blips) do removeBlip(route) end
end)
