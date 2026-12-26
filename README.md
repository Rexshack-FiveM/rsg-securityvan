# rsg-securityvan

> **For FiveM for GTA V Enhanced only.** Not tested on a live server.

Security van robberies, alone or with friends. The ten routes, the van, its settings and how it is opened come from GTA Online.

1. **Get a sticky bomb.** The weapon desk in the Ammu-Nation at Pillbox Hill sells them to people with a weapon licence (rsg-weaponplant), and they can be robbed from the vans of the weapons plant. You need one or two.
2. **Find a van.** Two are out at a time. A van shows on your map within 800 metres and drives its route when somebody comes near.
3. **Attack it.** Shoot at it or bomb it: the van stops, and the driver and the guard get out and fight. The police are told where it is.
4. **Blow the rear doors open.** Throw a sticky bomb at the back, get clear, press `G`.
5. **Take the case** behind the van and **get 300 metres away**. You are paid when you are there.

The case is worth $800 to $1400 in cash. Whoever carries it gets all of it, so agree on the split first. If you are knocked out on the way, it is gone. If the van is wrecked before its doors are open, the money burns.

## Install
1. Requires rsg-core 2.13.3 or newer (Discord channel) and rsg-inventory 2.9.0 or newer (sticky bombs). With rsg-anticheat you need 1.3.0 or newer: older versions ban everybody who uses a sticky bomb. rsg-target, rsg-economy and rsg-reputation (1.2.9 adds the text) are used when they run.
2. Add `ensure rsg-securityvan` to server.cfg after rsg-core and rsg-inventory.
3. No tables. The item `weapon_stickybomb` (600 g, stacks to 5) is added to your items by itself when it is missing.

Settings: `shared/config.lua`. The routes are in `shared/locations.lua`. Language: `setr rsg_locale "en"` (en, de, el, es, fr, ja, nl, pl, pt-br, ro).

To try it: `/securityvan 7` (1 to 10, permission `rsg.admin`) sends out that van, clears your cooldown and marks the start of its route. `/giveitem <your id> weapon_stickybomb 5` gives you bombs.

See DOCS.md for details.

## Police and reputation
- **Police alert:** everybody working as police is told when a van is attacked and gets a mark on the map for 3 minutes. Turn it off with `Config.PoliceAlert = false`. Vans only start driving while at least 1 officer is on duty (`Config.MinPolice`).
- Whoever is working as police, medic or armoured van driver cannot take the case.
- **Reputation:** whoever brings the case away gets 5 Street points and loses 5 Citizen points, when rsg-reputation is running. Change it with `Config.Reputation`, or set it to `false`.

## Discord log
Uses the shared webhook system of rsg-core, channel `securityvan`. Set `set rsg_webhook_securityvan "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Logged: attacks on a van (`Config.LogAttack`), cases brought away with the pay (`Config.LogPaid`), the staff command (`Config.LogAdmin`) and, off by default, cases lost on the way (`Config.LogLost`).

## 1.1.0: vans driven by players
The armoured vans of players working for rsg-armouredvan can be robbed too, in the same way and for the same pay. They are not on the map: you have to spot one.
- The driver loses the rest of the load, not money. After a robbery, the vans of that driver carry nothing worth taking for 30 minutes.
- At least `Config.MinPolice` officers have to be on duty when the bomb goes off. Whoever works as an armoured van driver cannot take a case.
- Settings: `Config.CrewVans` in `shared/config.lua`; `false` turns it off.

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store
