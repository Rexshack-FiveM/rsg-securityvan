# rsg-securityvan documentation

> **For FiveM for GTA V Enhanced only.**

## Overview
Robberies of security vans on ten routes. The server decides which vans are out, whether the doors are open, who has the case and what it pays. The van and its two guards are networked entities made by the game of the nearest player; the server checks and later removes them.

## Requirements
rsg-core 2.13.3 or newer (Discord channel `securityvan`) and rsg-inventory 2.9.0 or newer (thrown weapons). rsg-anticheat has to be 1.3.0 or newer. Optional: rsg-target (without it a prompt and the E key are used), rsg-economy, rsg-reputation.

## A van
| Stage | What happens |
|---|---|
| `parked` | Waits at the first point of its route, not yet in the world |
| `rolling` | A player came within `SpawnDistance`: it drives past the other points, then on through traffic |
| `attacked` | The van is below 80% health, a guard was hurt, or a bomb went off near it. The guards stop, get out and fight |
| `open` | The rear doors are open and the case lies behind the van |

- **Opening it:** a sticky bomb has to go off within `BlastDistance` of the van. The game itself decides if that opened the rear doors, and a player's game reports it. If no game reports it, `BlastsToOpen` bombs always open them.
- The van has the settings of the game's own script: tyres that do not burst, damage scale 0.3, no explosion from a single strong blast, locked doors. It can still be wrecked; then the money is gone.
- The guards do not have to be beaten to take the case.
- A van that nobody is near for a minute, or that was left alone for `VanMinutes`, goes away and another one starts on a different route.
- The cooldown is for whoever takes the case. Helping never costs one.

## Getting away
The carrier has to be `EscapeDistance` metres from the van within `EscapeMinutes`. Being knocked out, logging out or running out of time loses the case.

## Pay
A random amount from `Config.Pay`, times rsg-economy's fare multiplier, to `Config.PayTo`. Ledger reason: `crime:securityvan`.

## Configuration
`shared/config.lua`:
| Option | Purpose |
|---|---|
| `ActiveVans`, `NextVanMinutes`, `VanMinutes` | How many vans are out, and when the next one comes |
| `SpawnDistance`, `BlipRange`, `Blip` | When it starts to drive, and the map |
| `PlayerCooldown`, `MinPolice`, `BlockedJobs` | Who can rob, and how often |
| `DriveSpeed`, `StopSpeed`, `BlastDistance`, `BlastsToOpen` | The van and its doors |
| `CrewVans` | Robberies of vans driven by players (see 1.1.0), or `false` |
| `Guards` | Model, health, accuracy and weapon of the driver and the guard |
| `UseTarget`, `Reach`, `CaseMinutes` | The case |
| `EscapeDistance`, `EscapeMinutes` | Getting away |
| `Pay`, `PayTo` | What is in the case |
| `Bomb` | The sticky bomb item, added when it is missing |
| `Reputation` | Points per track for whoever is paid, negative to take them, or `false`. Needs rsg-reputation 1.2.9 |
| `PoliceAlert`, `PoliceJob`, `PoliceBlip` | The alert |
| `Ace`, `TestCommand` | Staff command and its permission |
| `PanelPosition` | `right`, `left`, `top-left` or `top` |
| `LogAttack`, `LogPaid`, `LogLost`, `LogAdmin` | Discord log switches |

`shared/locations.lua` holds the routes: a name and five points each.

## Sticky bombs
Since rsg-inventory 2.15.0 sticky bombs come from the weapons plant (rsg-weaponplant): the weapon desk in the Ammu-Nation at Pillbox Hill sells them to people with a weapon licence. Without that resource, put them back in `Config.Shops.ammunation` of rsg-inventory.

How they work and what the anti-cheat allows: rsg-inventory and rsg-anticheat DOCS, "Thrown weapons".

## Commands
`/securityvan <1-10>` (`Config.TestCommand`, permission `Config.Ace`): sends out that van, clears your cooldown and marks the start of its route.

## Exports
Server: `IsCarrying(src)` (has a case from a van), `GetVans()` (list of `{ route, name, stage, coords }`).

## Database
None. Nothing to import. Vans and cooldowns are not kept after a restart.

## Security
- A bomb only counts when rsg-inventory took a sticky bomb item for that explosion. A client that says the doors are open is only believed within 20 seconds of such a bomb at the van.
- The entities a client makes are only accepted from the player who was asked, with the right models, and near the start of the route.
- Distance, routing bucket, job, cooldown and being alive are checked on the server before the case is given. The case is taken off the player before it is paid, and getting away faster than 70 m/s on average is not paid until that time has passed.
- A nearby client can claim that the guards noticed something. That only starts the fight.

## Notes
- Check in game: how the van drives, whether one bomb opens the doors, where the case lies, whether the guards get out, how hard they are, and whether `G` still works after the last bomb was thrown.
- The case is a local object in each player's game.
- Languages: en, de, el, es, fr, ja, nl, pl, pt-br, ro.

## Discord log
Uses the shared webhook system of rsg-core, channel `securityvan`. Set `set rsg_webhook_securityvan "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Events: `attack`, `paid`, `lost`, `admin` (`Config.LogAttack`, `LogPaid`, `LogLost`, `LogAdmin`). Use `/webhooktest securityvan` to check it.

## 1.0.1: police needed
`Config.MinPolice` is now 1, and it counts officers on duty in rsg-police (without rsg-police: everybody working the job). `/securityvan` skips it, so staff can test alone.

## 1.1.0: vans driven by players
The armoured vans of players working for rsg-armouredvan can be robbed too, in the same way and for the same pay. They are not on the map: you have to spot one.
- The driver loses the rest of the load, not money. After a robbery, the vans of that driver carry nothing worth taking for 30 minutes.
- At least `Config.MinPolice` officers have to be on duty when the bomb goes off. Whoever works as an armoured van driver cannot take a case.
- Settings: `Config.CrewVans` in `shared/config.lua`; `false` turns it off.
- Once attacked, a van that is left alone for `CrewVans.calmSeconds` seconds is calm again, and earlier bombs no longer count.
- Server exports: `AddCrewVan(src, van)` (true when the van can be robbed) and `RemoveCrewVan(src)`. Server events: `rsg-securityvan:server:crewAttacked (src)` and `rsg-securityvan:server:crewRobbed (src)`, with the driver. The van stays the property of the other resource and is never deleted here.
- `GetVans()` also lists these vans, with `driver` = the server id.

## Support
https://buymeacoffee.com/rexshack · https://rexshack.tebex.store
