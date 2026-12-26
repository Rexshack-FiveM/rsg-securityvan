-- Security van robberies. The server owns all of it: which vans are out, where they are on their route, whether the doors are open, who
-- has the case and what it pays. A bomb only counts when rsg-inventory took the item for it. A player's game makes the van.
local core = exports['rsg-core']
local vans = {}        -- [route] = { id, route, stage, ... }. stage: 'parked', 'rolling', 'attacked' or 'open'
                       -- a van that a player drives for work (rsg-armouredvan) has crew = the driver, and a text as its route
local crews = {}       -- [src] = the van that player drives
local crewCooldown = {} -- [citizenid] = time their van was robbed
local runs = {}        -- [src] = a case on its way
local cooldown = {}    -- [citizenid] = time the last case was taken
local nextAt = {}      -- times at which another van goes out
local litter = {}      -- { at, ents }: what is left of vans that are done
local last = {}        -- [src] = { [what] = time of the last report }
local nextId = 0
local VAN, GUARD = joaat('stockade') & 0xFFFFFFFF, joaat(Config.Guards.model) & 0xFFFFFFFF
local HEALTH = 1000    -- of the van, as in the game

local blocked = {}
for _, job in ipairs(Config.BlockedJobs) do blocked[job] = true end

local function fail(err, arg) return { ok = false, err = err, arg = arg } end
local function notify(src, key, kind, icon, ...) core:Notify(src, { description = L(key, ...), type = kind, icon = icon or 'lock' }) end
local function flat(a, b) return #(vector2(a.x, a.y) - vector2(b.x, b.y)) end
local function posOf(src)
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 then return GetEntityCoords(ped), ped end
end
local function int(v, min, max)
    v = math.tointeger(v)
    return v and v >= min and v <= max and v or nil
end
local function jobOf(src)
    local j = core:GetJob(src)
    return j and j.name
end
local function log(on, event, src, title, level, fields)
    if on then core:Log('securityvan', event, { src = src, title = title, level = level, fields = fields }) end
end
local function routeField(i)
    local r = Config.Routes[i]
    return { name = 'Route', value = r and ('%d, %s'):format(i, r.name) or 'van driven by a player' }
end
local function nameOf(v) return v.crew and L('crew_name') or Config.Routes[v.route].name end

-- Players on their feet or in a car, alive and in the normal world, with their distance to a place. Nearest first.
local function around(at, range)
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        local pos = posOf(id)
        local d = pos and GetPlayerRoutingBucket(id) == 0 and core:IsDead(id) == false and #(pos - at)
        if d and d <= range then list[#list + 1] = { src = id, dist = d } end
    end
    table.sort(list, function(a, b) return a.dist < b.dist end)
    return list
end

local function police()
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if jobOf(id) == Config.PoliceJob then list[#list + 1] = id end
    end
    return list
end

-- Officers on duty, for Config.MinPolice. Without rsg-police everybody working the job counts.
local function onDuty()
    if GetResourceState('rsg-police') == 'started' then
        local ok, list = pcall(function() return exports['rsg-police']:GetOfficers() end)
        if ok and type(list) == 'table' then return #list end
    end
    return #police()
end

---------------------------------------------------------------- what the players see
local function alive(ent) return ent and DoesEntityExist(ent) and GetEntityHealth(ent) > 100 end
local function guardsLeft(v)
    local n = 0
    for i = 2, 3 do if v.ents and alive(v.ents[i]) then n = n + 1 end end
    return n
end
local function view(v)
    return { id = v.id, stage = v.stage, pos = v.pos, nets = v.nets, next = v.next, left = v.left, case = v.case, crew = v.crew }
end
local function sync(v) TriggerClientEvent('rsg-securityvan:client:van', -1, v.route, view(v)) end

---------------------------------------------------------------- vans
local function remove(ents) for _, e in ipairs(ents or {}) do if DoesEntityExist(e) then DeleteEntity(e) end end end

local function send(route)
    nextId = nextId + 1
    local v = { id = nextId, route = route, stage = 'parked', pos = Config.Routes[route].points[1], next = 2, left = 2, tries = 0 }
    vans[route] = v
    sync(v)
    return v
end

local function sendOne(skip)
    local free = {}
    for i in ipairs(Config.Routes) do if not vans[i] and i ~= skip then free[#free + 1] = i end end
    if #free > 0 then send(free[math.random(#free)]) end
end

-- The van is done. What is left of it stays for a while, so that it does not vanish in front of the players.
local function finish(v, minutes)
    if vans[v.route] ~= v then return end
    vans[v.route] = nil
    TriggerClientEvent('rsg-securityvan:client:van', -1, v.route, nil)
    if v.crew then -- the van itself belongs to rsg-armouredvan
        if crews[v.crew] == v then crews[v.crew] = nil end
        return
    end
    if v.ents then litter[#litter + 1] = { at = os.time(), ents = v.ents } end
    nextAt[#nextAt + 1] = { at = os.time() + math.floor(minutes * 60), skip = v.route }
end

-- The van and its two guards were made by the asked player's game: { van, driver, guard }. Nothing else is taken.
local function takeEntities(src, nets, at)
    if type(nets) ~= 'table' or #nets ~= 3 then return end
    local ents, list = {}, {}
    for i = 1, 3 do
        local net, ent, tries = int(nets[i], 1, 65535), 0, 0
        if not net then return end
        for j = 1, i - 1 do if list[j] == net then return end end
        repeat
            ent = NetworkGetEntityFromNetworkId(net)
            if ent and ent ~= 0 and DoesEntityExist(ent) then break end
            tries = tries + 1
            Wait(100)
        until tries > 30
        if not ent or ent == 0 or not DoesEntityExist(ent) or NetworkGetEntityOwner(ent) ~= src then return end
        if GetEntityModel(ent) & 0xFFFFFFFF ~= (i == 1 and VAN or GUARD) or GetEntityType(ent) ~= (i == 1 and 2 or 1) then return end
        if GetEntityRoutingBucket(ent) ~= 0 or #(GetEntityCoords(ent) - at) > 60.0 then return end
        ents[i], list[i] = ent, net
    end
    return ents, list
end

local function byId(id)
    for _, v in pairs(vans) do if v.id == id then return v end end
end

Callback.register('made', function(src, id, nets)
    local v = byId(id)
    if not v or v.host ~= src or v.stage ~= 'parked' then return false end
    local ents, list = takeEntities(src, nets, v.pos)
    if not ents or vans[v.route] ~= v or v.host ~= src or v.stage ~= 'parked' then return false end
    v.ents, v.nets, v.stage, v.madeAt, v.nearAt = ents, list, 'rolling', os.time(), os.time()
    sync(v)
    return true
end)

local function attack(v, src)
    if v.stage ~= 'rolling' then return end
    v.stage, v.attackAt = 'attacked', os.time()
    sync(v)
    if not src then
        local first = around(v.pos, 100.0)[1]
        src = first and first.src
    end
    if Config.PoliceAlert then
        core:NotifyJob(Config.PoliceJob, { description = L('police_alert', nameOf(v)), type = 'warn', icon = 'shield' })
        if Config.PoliceBlip then for _, id in ipairs(police()) do TriggerClientEvent('rsg-securityvan:client:alarm', id, v.pos) end end
    end
    log(Config.LogAttack, 'attack', src, 'Security van attacked', 'warn', { routeField(v.route) })
    if v.crew then TriggerEvent('rsg-securityvan:server:crewAttacked', v.crew) end
end

local function open(v)
    if v.stage ~= 'rolling' and v.stage ~= 'attacked' or v.opening then return end
    attack(v, v.blast and v.blast.src)
    v.opening = true
    SetTimeout(1500, function() -- the blast is over and the van has settled
        if vans[v.route] ~= v then return end
        local van, at = v.ents[1], v.blast and v.blast.pos or v.pos
        if DoesEntityExist(van) then
            local p, a = GetEntityCoords(van), math.rad(GetEntityHeading(van))
            at = vector3(p.x + math.sin(a) * 5.0, p.y - math.cos(a) * 5.0, p.z) -- behind it, as in the game
        end
        v.case, v.stage, v.openAt = at, 'open', os.time()
        sync(v)
        for _, p in ipairs(around(at, 60.0)) do if p.src ~= v.crew then notify(p.src, 'doors_open', 'success', 'star') end end
        if v.crew then
            local cid = core:GetCitizenId(v.crew)
            if cid then crewCooldown[cid] = os.time() end
            if crews[v.crew] == v then crews[v.crew] = nil end
            TriggerEvent('rsg-securityvan:server:crewRobbed', v.crew)
        end
    end)
end

-- A sticky bomb that somebody really had. Server only, so no client can say this.
AddEventHandler('rsg-inventory:server:blast', function(src, hash, pos)
    if hash ~= Config.Bomb.item.weapon.hash then return end
    for _, v in pairs(vans) do
        if v.ents and not v.case and DoesEntityExist(v.ents[1]) then
            v.pos = GetEntityCoords(v.ents[1])
            if #(pos - v.pos) <= Config.BlastDistance then
                if v.crew and Config.MinPolice > 0 and onDuty() < Config.MinPolice then return notify(src, 'crew_police', 'error', 'lock', Config.MinPolice) end
                v.blast = { at = os.time(), src = src, pos = pos, n = (v.blast and v.blast.n or 0) + 1 }
                attack(v, src)
                return
            end
        end
    end
end)

-- Reports are only taken once in a while.
local function slow(src, what, ms)
    local now = GetGameTimer()
    last[src] = last[src] or {}
    if last[src][what] and now - last[src][what] < ms then return false end
    last[src][what] = now
    return true
end

-- A player's game sees that the rear doors are gone. True only when a real bomb went off at the van just now.
RegisterNetEvent('rsg-securityvan:server:blown', function(id)
    local src = source
    local v = byId(id)
    if not v or not v.blast or os.time() - v.blast.at > 20 or not slow(src, 'blown', 500) then return end
    local pos = posOf(src)
    if pos and #(pos - v.pos) < 400.0 then open(v) end
end)

-- The guards noticed something that the server cannot see: shots that missed, or somebody at the door.
RegisterNetEvent('rsg-securityvan:server:alarm', function(id)
    local src = source
    local v = byId(id)
    if not v or v.crew or v.stage ~= 'rolling' or not slow(src, 'alarm', 1000) then return end
    local pos = posOf(src)
    if pos and #(pos - v.pos) < 150.0 then attack(v) end
end)

---------------------------------------------------------------- the case
Callback.register('take', function(src, id)
    local v, cid = byId(id), core:GetCitizenId(src)
    if not v or v.stage ~= 'open' or not cid or core:IsDead(src) ~= false or GetPlayerRoutingBucket(src) ~= 0 then return fail('err_generic') end
    local pos, ped = posOf(src)
    if not pos or GetVehiclePedIsIn(ped, false) ~= 0 or flat(pos, v.case) > Config.Reach + 1.5 or math.abs(pos.z - v.case.z) > 5.0 then return fail('err_generic') end
    if blocked[jobOf(src) or ''] then return fail('err_job') end
    if runs[src] then return fail('err_carrying') end
    local now = os.time()
    local wait = (cooldown[cid] or 0) + Config.PlayerCooldown * 60 - now
    if wait > 0 then return fail('err_cooldown', math.ceil(wait / 60)) end
    cooldown[cid] = now
    runs[src] = { route = v.route, from = v.case, at = now }
    finish(v, Config.NextVanMinutes)
    TriggerClientEvent('rsg-securityvan:client:run', src, { from = v.case })
    notify(src, 'case_taken', 'success', 'star')
    return { ok = true }
end)

local function endRun(src)
    local run = runs[src]
    if not run then return end
    runs[src] = nil
    TriggerClientEvent('rsg-securityvan:client:run', src, nil)
    return run
end

local function lose(src, key)
    local run = endRun(src)
    if not run then return end
    notify(src, key, 'error')
    log(Config.LogLost, 'lost', src, 'Security van case lost', 'info', { routeField(run.route), { name = 'Why', value = key } })
end

local function reputation(src)
    if type(Config.Reputation) ~= 'table' or GetResourceState('rsg-reputation') ~= 'started' then return end
    CreateThread(function()
        for track, points in pairs(Config.Reputation) do
            local ok, err = pcall(function()
                if points > 0 then exports['rsg-reputation']:Add(src, track, points, 'crime_securityvan')
                elseif points < 0 then exports['rsg-reputation']:Remove(src, track, -points, 'crime_securityvan') end
            end)
            if not ok then print(('^1[rsg-securityvan] reputation failed: %s^0'):format(err)) end
        end
    end)
end

local function pay(src)
    local run = endRun(src) -- before paying, so a case is never paid twice
    if not run then return end
    local sum = math.floor(Economy.Price('fare', math.random(Config.Pay.min, Config.Pay.max)))
    if sum <= 0 or not core:AddMoney(src, Config.PayTo, sum, 'crime:securityvan') then return notify(src, 'err_generic', 'error') end
    notify(src, 'paid', 'success', 'money', sum)
    reputation(src)
    log(Config.LogPaid, 'paid', src, 'Security van robbed', 'success', { routeField(run.route), { name = 'Paid', value = '$' .. sum } })
end

---------------------------------------------------------------- once a second
-- Waiting at the start of the route: the nearest player's game makes the van.
local function tickParked(v, now)
    if v.host then
        if now - v.hostAt < 25 then return end
        v.host = nil
        v.tries = v.tries + 1
        if v.tries >= 4 then return finish(v, 0) end
    end
    if not v.staff and Config.MinPolice > 0 and onDuty() < Config.MinPolice then return end
    local list = around(v.pos, Config.SpawnDistance)
    local p = list[v.tries % math.max(1, #list) + 1] -- somebody else when it did not work
    if not p then return end
    v.host, v.hostAt = p.src, now
    TriggerClientEvent('rsg-securityvan:client:make', p.src, { id = v.id, route = v.route })
end

-- A van with a player at the wheel: only bombs matter. rsg-armouredvan looks after the van.
local function tickCrew(v, now)
    if v.opening then return end -- the case still comes
    local van = v.ents[1]
    if not DoesEntityExist(van) then return finish(v) end
    v.pos = GetEntityCoords(van)
    if v.blast and v.blast.n >= Config.BlastsToOpen and now - v.blast.at >= 2 then return open(v) end
    if v.stage == 'attacked' and now - math.max(v.attackAt, v.blast and v.blast.at or 0) > Config.CrewVans.calmSeconds then -- it got away
        v.stage, v.blast = 'rolling', nil
        sync(v)
    end
end

local function tickVan(v, now)
    if v.stage == 'parked' then return tickParked(v, now) end
    if v.stage == 'open' then
        if now - v.openAt > Config.CaseMinutes * 60 then finish(v, Config.NextVanMinutes) end
        return
    end
    if v.crew then return tickCrew(v, now) end
    local van = v.ents[1]
    if not DoesEntityExist(van) then
        if v.opening then return end -- the case still comes
        return finish(v, v.stage == 'rolling' and 0 or Config.NextVanMinutes)
    end
    v.pos = GetEntityCoords(van)
    local near = around(v.pos, 1000.0)
    if near[1] and near[1].dist < 400.0 then v.nearAt = now end
    -- Nobody is there any more, or it drove long enough without anybody close by.
    if now - v.nearAt > 60 or v.stage == 'rolling' and now - v.madeAt > Config.VanMinutes * 60 and (not near[1] or near[1].dist > 150.0) then
        return finish(v, 0)
    end
    if v.stage == 'attacked' and now - v.attackAt > 1200 then return finish(v, Config.NextVanMinutes) end
    if now - v.madeAt < 5 then return end -- the health has to reach the server first
    if GetEntityHealth(van) <= 0 or GetVehicleEngineHealth(van) <= -3999.0 then
        if v.opening then return end
        for _, p in ipairs(near) do if p.dist < 80.0 then notify(p.src, 'van_wrecked', 'error', 'warn') end end
        return finish(v, Config.NextVanMinutes)
    end
    -- Doors that the game did not report: enough bombs always open them.
    if v.blast and v.blast.n >= Config.BlastsToOpen and now - v.blast.at >= 2 then return open(v) end
    local left, changed = guardsLeft(v), false
    if left ~= v.left then v.left, changed = left, true end
    if v.stage == 'rolling' then
        v.full = v.full or { GetEntityHealth(v.ents[2]), GetEntityHealth(v.ents[3]) }
        local hurt = GetEntityHealth(van) < HEALTH * 0.8
        for i = 1, 2 do if not DoesEntityExist(v.ents[i + 1]) or GetEntityHealth(v.ents[i + 1]) < v.full[i] then hurt = true end end
        if hurt then return attack(v) end
        local points = Config.Routes[v.route].points
        if points[v.next] and flat(v.pos, points[v.next]) < 20.0 then v.next, changed = v.next + 1, true end
    end
    if changed then return sync(v) end
    if now % 2 == 0 and Config.BlipRange then
        for _, p in ipairs(near) do TriggerClientEvent('rsg-securityvan:client:pos', p.src, v.route, v.id, v.pos) end
    end
end

local function tickRun(src, run, now)
    if core:IsDead(src) ~= false then return lose(src, 'lost_dead') end
    local pos, took = posOf(src), now - run.at
    if not pos then return end
    if took > Config.EscapeMinutes * 60 then return lose(src, 'lost_time') end
    local away = flat(pos, run.from)
    if away >= Config.EscapeDistance and took >= away / 70 and GetPlayerRoutingBucket(src) == 0 then pay(src) end
end

local function guarded(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then print(('^1[rsg-securityvan] %s^0'):format(tostring(err))) end
end

local function tickLitter(now)
    for i = #litter, 1, -1 do
        local l = litter[i]
        local at = DoesEntityExist(l.ents[1]) and GetEntityCoords(l.ents[1])
        if now - l.at > 300 or not at or now - l.at > 5 and not around(at, 120.0)[1] then
            remove(l.ents)
            table.remove(litter, i)
        end
    end
end

CreateThread(function()
    for _ = 1, math.min(Config.ActiveVans, #Config.Routes) do sendOne() end
    while true do
        Wait(1000)
        local now, list = os.time(), {}
        for _, v in pairs(vans) do list[#list + 1] = v end
        for _, v in ipairs(list) do if vans[v.route] == v then guarded(tickVan, v, now) end end
        list = {}
        for src in pairs(runs) do list[#list + 1] = src end
        for _, src in ipairs(list) do if runs[src] then guarded(tickRun, src, runs[src], now) end end
        guarded(tickLitter, now)
        for i = #nextAt, 1, -1 do
            if now >= nextAt[i].at then
                local skip, out = table.remove(nextAt, i).skip, 0
                for _, v in pairs(vans) do if not v.crew then out = out + 1 end end
                if out < Config.ActiveVans then sendOne(skip) end -- staff may have sent one meanwhile
            end
        end
    end
end)

Callback.register('vans', function()
    local list = {}
    for route, v in pairs(vans) do list[#list + 1] = { route = route, van = view(v) } end
    return list
end)

---------------------------------------------------------------- the sticky bomb
local function ensureItem()
    local inv = exports['rsg-inventory']
    for _ = 1, 60 do
        if GetResourceState('rsg-inventory') == 'started' then
            local ok, items = pcall(function() return inv:Items() end)
            if ok and type(items) == 'table' and next(items) then
                if items[Config.Bomb.name] then return end
                local added, err = inv:AddItemDefinition(Config.Bomb.name, Config.Bomb.item)
                if not added then print(('^1[rsg-securityvan] item %s was not added: %s^0'):format(Config.Bomb.name, tostring(err))) end
                return
            end
        end
        Wait(1000)
    end
end
CreateThread(ensureItem)
AddEventHandler('onResourceStart', function(res) if res == 'rsg-inventory' then CreateThread(ensureItem) end end)

-- Staff: /securityvan <1-10>
if Config.TestCommand then
    RegisterCommand(Config.TestCommand, function(src, args)
        if src == 0 then return print('Use this command in game.') end
        if not IsPlayerAceAllowed(src, Config.Ace) then return notify(src, 'err_access', 'error') end
        local route = int(tonumber(args[1]), 1, #Config.Routes)
        if not route then return notify(src, 'usage', 'info', 'info', Config.TestCommand, #Config.Routes) end
        local old = vans[route]
        if old then remove(old.ents) end
        send(route).staff = true -- goes without police
        local cid = core:GetCitizenId(src)
        if cid then cooldown[cid] = nil end
        TriggerClientEvent('rsg-securityvan:client:waypoint', src, route)
        notify(src, 'van_sent', 'success', 'info', route, Config.Routes[route].name)
        log(Config.LogAdmin, 'admin', src, 'Security van sent out by staff', 'admin', { routeField(route) })
    end, false)
end

---------------------------------------------------------------- vans that players drive for work
-- A van with valuables is on the road. False when it cannot be robbed: switched off, or this driver was robbed not long ago.
local function addCrew(src, van)
    src, van = tonumber(src), tonumber(van)
    if not src or not van or not Config.CrewVans or not DoesEntityExist(van) then return false end
    if crews[src] then finish(crews[src]) end
    local cid, now = core:GetCitizenId(src), os.time()
    if not cid or now - (crewCooldown[cid] or -math.huge) < Config.CrewVans.driverMinutes * 60 then return false end
    nextId = nextId + 1
    local v = { id = nextId, route = 'crew' .. nextId, crew = src, stage = 'rolling', ents = { van }, nets = { NetworkGetNetworkIdFromEntity(van) },
        pos = GetEntityCoords(van), left = 0, next = 0, madeAt = now }
    vans[v.route], crews[src] = v, v
    sync(v)
    return true
end
-- The van is empty or gone. A case that already lies on the road stays there.
local function removeCrew(src)
    local v = crews[tonumber(src)]
    if v and not v.opening then finish(v) end
end
exports('AddCrewVan', addCrew)
exports('RemoveCrewVan', removeCrew)

---------------------------------------------------------------- coming and going
local function gone(src)
    removeCrew(src)
    last[src] = nil
    endRun(src)
    for _, v in pairs(vans) do if v.host == src and v.stage == 'parked' then v.host = nil end end
end
AddEventHandler('rsg-core:server:playerUnloaded', gone)
AddEventHandler('playerDropped', function() gone(source) end)
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for _, v in pairs(vans) do if not v.crew then remove(v.ents) end end
    for _, l in ipairs(litter) do remove(l.ents) end
end)

exports('IsCarrying', function(src) return runs[tonumber(src)] ~= nil end) -- has a case from a van
exports('GetVans', function()
    local list = {}
    for route, v in pairs(vans) do list[#list + 1] = { route = route, name = nameOf(v), driver = v.crew, stage = v.stage, coords = v.pos } end
    return list
end)
