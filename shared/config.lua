Config = {}

-- Vans on the road. There are 10 routes; when a van is robbed or done, another one goes out on a different route.
Config.ActiveVans = 2        -- how many are out at once (1 to 10)
Config.NextVanMinutes = 10   -- minutes after a robbery before the next van goes out
Config.VanMinutes = 25       -- a van that nobody touches drives this long, then it is gone and the next one comes at once
Config.SpawnDistance = 250.0 -- a van waits at the start of its route until a player is this close
Config.BlipRange = 800.0     -- it shows on the map within this many metres (false: never, players have to spot it)
Config.Blip = { sprite = 67, colour = 47, scale = 0.9 }

Config.PlayerCooldown = 30   -- minutes before the same character can take another case. Helping somebody else is always possible
Config.MinPolice = 1         -- officers on duty (rsg-police) needed before vans go out (0: none). The staff test command skips this
Config.BlockedJobs = { 'police', 'ambulance', 'armouredvan' } -- whoever is working one of these cannot take the case

-- Vans that players drive for rsg-armouredvan can be robbed in the same way, for the same pay and with the same cooldown. They are not on the
-- map. MinPolice counts when the bomb goes off. false: those vans cannot be robbed.
Config.CrewVans = {
    driverMinutes = 30,      -- after a robbery the vans of that driver carry nothing worth taking for this long
    calmSeconds = 60,        -- an attacked van that got away: the bombs so far no longer count
}

-- The van.
Config.DriveSpeed = 20.0     -- metres per second, as in the game
Config.StopSpeed = 2.0       -- the guards get out below this speed after an attack
Config.BlastDistance = 12.0  -- a sticky bomb this close to the van counts as an attack on it
Config.BlastsToOpen = 2      -- the game decides if a bomb opened the doors. If it does not say so, this many bombs always do

-- The driver and the guard. Milder than in the game, because players only have pistols.
Config.Guards = {
    model = 's_m_m_armoured_01',
    health = 170,            -- 100 is dead, 200 is a normal player at full health
    accuracy = 12,           -- percent
    weapon = 'WEAPON_PISTOL',
}

Config.UseTarget = true      -- rsg-target for the case; without it a prompt and the E key are used
Config.Reach = 2.0           -- metres from the case
Config.CaseMinutes = 10      -- minutes the case lies behind the van

Config.EscapeDistance = 300.0 -- get the case this far from the van to be paid
Config.EscapeMinutes = 15     -- or it is lost

-- What is in the case, in dollars. rsg-economy's fare multiplier is applied on top.
Config.Pay = { min = 800, max = 1400 }
Config.PayTo = 'cash'        -- 'cash' or 'bank'

-- The sticky bomb. Added to the items when it is missing; made and sold by the weapons plant (rsg-weaponplant).
Config.Bomb = { name = 'weapon_stickybomb', item = { label = 'Sticky bomb', weight = 600, stack = 5, description = 'Throw it, get clear, then press G.',
    weapon = { hash = 'WEAPON_STICKYBOMB', throwable = true, explosion = 2 } } }

-- Reputation for a finished robbery (needs rsg-reputation): points per track. Negative numbers take reputation away. false for none.
Config.Reputation = { street = 5, citizen = -5 }

-- The guards call the police when the van is attacked.
Config.PoliceAlert = true
Config.PoliceJob = 'police'
Config.PoliceBlip = { sprite = 161, colour = 47, scale = 1.0, seconds = 180 } -- on their map; false for none

Config.Ace = 'rsg.admin'     -- permission for the staff command
Config.TestCommand = 'securityvan' -- /securityvan <1-10>: sends out that van, clears your cooldown and sets a waypoint (false for none)

Config.PanelPosition = 'right' -- the on-screen panel: 'right', 'left', 'top-left' or 'top'

-- Discord log (rsg-core webhook channel "securityvan").
Config.LogAttack = true
Config.LogPaid = true
Config.LogLost = false       -- a case that was lost on the way
Config.LogAdmin = true       -- the staff command
