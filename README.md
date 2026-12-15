# Improved Siegeengines

A UCP3 module for Stronghold Crusader that makes the AI use its siege engines properly:
catapults and trebuchets shoot from range instead of rolling up to the wall, siege tents stop
drifting away in long games and are placed by the engine's range, siege towers find walls to
dock at (diagonal ones too) or walk with the army until they can, and portable shields stay
with their own troops. The player-facing description is in
[module/locale/description-en.md](module/locale/description-en.md).

## What it does

**Catapults and trebuchets pick their own targets.** An AI catapult or trebuchet looks all the
way round, as far as it can throw, for the nearest enemy wall, tower or gatehouse, and shoots
it from where it stands. Civilian buildings are only shot at once no fortification is in reach. It only rolls closer when nothing
at all is in reach. (The game's own search looks one direction at a time and ignores walls
that have been shot down a bit, which is why catapults used to drive right up to the wall.)
A tower, gatehouse or other building is aimed at the way an attack-building order aims: at its
centre and at the height it stands on, so a tower on a hill is not shot at the slope below it.

**Siege engines stop to shoot on the way.** The game only looks for a target while a siege engine
stands still, so AI catapults and fire ballistas on a raid, marching with the army or creeping
towards the walls rolled past everything in range. Now a walking AI catapult or trebuchet looks
all round every few moments and stops to shoot as soon as an enemy wall, tower, gatehouse or
building is in its range. A walking AI fire ballista stops for what it would shoot standing
still: enemy troops in its range, else an enemy building that burns.

**On to the next opponent.** A catapult or trebuchet only aims at the player its army was sent
against. Once that player is beaten (his lord is dead), it shoots at any other enemy in range
instead of standing idle.

**Other enemies in reach.** When nothing of the player it was sent against is in reach, a
catapult or trebuchet shoots other enemies' walls and buildings in reach instead of rolling past
them. The besieged player's still come first. Buildings that are already destroyed are never
aimed at.

**No more shooting at ruins.** A siege engine aiming at a building - a fire ballista at
something that burns, or a catapult ordered at a building - went on shooting the empty spot once
that building was destroyed, and never moved on. That was the game checking only the building's
number, which stays the same until another building takes it. Now a destroyed target is dropped
and the engine picks a new one. This covers fire ballistas too.

**Better aim.** The game lets an AI catapult's rock land up to 12 tiles short of its target and 6
to the side, so at long range most rocks hit open ground in front of the wall. The miss is now
halved and centred on the target (a setting; 100% keeps the game's aim). Your own engines aim as
before.

**Siege tent spots are used again.** Once a spot's troop is gone, nothing stands on it and no
enemy soldier is close enough to attack an engine there, the AI can put a new tent on it. In
the unmodified game a spot stayed used for the rest of the game, which is why tents ended up so
far away in long games.

**Tents for ranged engines go by range.** Catapult, trebuchet and fire ballista tents go where
the engine can reach the castle: measured from the enemy's walls, towers and gatehouses, 0 to 10
tiles (a setting) short of the engine's range, so it can hit things further inside too.
Sites no enemy troop can reach, such as archers and crossbowmen on towers, come first, with 6
tiles to spare: in range if possible, else elsewhere; with none at all, in range, else where it
would go without them. Tower ballistas don't count.
Ram, siege tower and shield tents go 6 tiles plus 0 to 10 (the same setting) beyond
archer and crossbow reach of the castle, such a site first; the engine then walks to the wall.

**Engineers always get into their tent.** When a tent's entrance is blocked it moves to a free
side, and engineers that gave up on a tent - or got stuck on the way - are sent again, with idle
engineers nearby filling in. A tent walled in completely gets its engineers as soon as a way
opens. Catapults, trebuchets, fire ballistas, siege towers and rams their tents finished short of
crew are crewed from the idle attack engineers, late arrivals included, while they wait for it;
the crews are decided anew on each turn of the attacking AI. As many engines as possible get their
full crew, the smallest first, with the engineers of engines that can't be crewed yet if needed;
an engine whose crew is complete keeps it. Engineers holding the order to man a waiting engine they
can walk to are not sent to tents. Engineers nearer home than any such engine stay home.
With **Engineers man defensive engines**, every turn the AI's home engineers man all its unmanned
engines at home, mangonels and ballistas on towers included, and it recruits engineers when too few
are free.

**Siege towers dock at more walls.** Where the game finds no docking spot, a tower docks with its
corner against a diagonal wall, or at the same wall up to three tiles along.

**Siege towers wait for their crew.** In the unmodified game a tower without its full engineer crew
still moves when it is ordered to. With this bug fix it waits for its engineers, whoever gave the
order, and an AI tower takes passengers only once its crew is complete.

**AI siege towers find their own wall.** An idle AI tower goes to the nearest enemy wall it can
dock at (within 100 tiles). When there is none, or the way there gets it nowhere, it walks with
the army like a big shield until there is - with
the patrol troops, else the siege defence, else the main army, else a randomly picked ranged
troop of the attacking army, and only when none of those are left the backup troops.

**Foot soldiers ride on siege towers.** Select foot soldiers and point at one of your siege
towers: a click sends them over and up to 9 climb on top, riding along and - archers and the
like - shooting while the tower rolls, as safe up there as on a docked tower. They cannot be
selected while they ride. They die with the tower, or stand on it once it docks. Select the
tower and point at it: the first click puts the passengers down, the next one the engineers.
AI towers take on their own ranged troops standing within 3 tiles of them.

**Shields walk with their own troops.** AI shields go to the moat fillers, the attacking army's
ranged siege engines (never the ones defending the AI's own castle) and its ranged troops,
spread evenly over them. The backup troops only get shields once none of those are left; with
nobody at all a shield stops and waits where it is.

**Oil engineers pour on ground.** Engineers - yours too - only pour oil where it can burn: open
ground, never a wall, stairs or tower, where the unmodified game's oil simply fizzled. On their own
they only pour on an enemy standing on such ground. Sent at a spot that is not, an engineer pours
on the nearest ground no more than 45 degrees off his line to it, or keeps his oil and says
"impossible location".

**Oil spreads by its amount.** One pot's oil runs over a set number of tiles (41, a setting),
starting where the engineer aimed. In open ground that is the unmodified game's pour, flames and
all; down a narrow passage it looks like more pots poured one after another along it. Buildings
the game's fire can set alight (from hovels to the armoury, church and cathedral) lose up to a
third of their health where the oil reaches them; walls, towers, gatehouses and keeps are not hurt.

## Good to know

* Everyone in a multiplayer game needs this module with the same settings.
* Nothing is stored in save games.

## Configure the module

1. Enable Improved Siegeengines and its Map Extensions and AIC Loader dependencies in UCP. Open
   **Customizations** and find its options under **AI**, **Bugfixes** and **Balance Changes**.
2. Choose the individual features, apply the configuration and restart the game. Click a
   setting title for details.
3. **Aim AI catapults and trebuchets at siege targets** enables the targeting used by
   **Stop to fire on the way** and **Also fire at other enemies in range**. Dropping destroyed
   targets and reducing scatter have independent settings. Set scatter to 100% to use the
   original aim. The recommended setting is 50%. For comparison: the game lets a catapult rock land up
   to 12 tiles short (4 long) and 6 to the side, and a trebuchet up to 6 to the side, so at
   long range most shots hit open ground in front of the wall.
4. To carry foot soldiers, enable **Carry troops on siege towers**, select soldiers
   and click one of your siege towers. Select the tower and use its leave command to unload
   passengers first. A second leave command releases the engineers. AI boarding has its own
   switch.

Presets can set these options under `improved-siegeengines`:

| Key | Default | Effect |
| --- | ---: | --- |
| `catapults.scatter` | 100 | AI shot scatter in percent. 0 removes scatter. |
| `tents.variation` | 10 | Maximum distance short of firing range, in tiles. |
| `towers.passenger_lift` | 4 | Passenger drawing height in pixels. |
| `towers.fall_damage` | 100 | Percent of full health passengers lose when their tower is destroyed. 100 kills them. |
| `towers.health_bar_drop` | 0 | How far down a siege tower's health bar is drawn, in percent of the tower. |
| `oil.amount` | 41 | Tiles covered by one pot when oil spreading is enabled. |
| `oil.impact` | 0 | Percent of full health enemy troops lose on and around the tile a poured pot lands on. 0 is off. |
| `diagnostics.log` | false | Log AI catapult and trebuchet targeting decisions. |

An AI file can set `ImprovedSiegeEngines_AILogic` (AIC Loader) to `false`: that AI keeps the
game's own siege logic. Its engineers, tents, catapults and trebuchets, shields and siege
towers (orders, docking, AI passengers) get none of the module's AI parts. `true`, the default,
leaves that AI to the options above. Destroyed targets, freed tent spots, the tower crew rule,
passengers and oil stay as the options set them for everyone; only the test that keeps a freed
tent spot out of enemy reach follows the AI's setting.
`ImprovedSiegeEngines_DefensiveCrews: false` keeps that AI's engines at home on the game's own
crews even with **Engineers man defensive engines** on; without the field the option decides.

Use Smarter Walls 1.0.16 or newer with this module. Smarter Walls used to do the diagonal
docking; older versions change the same piece of the game and the two get in each other's way.

Map Extensions stores boarding and riding state in saved games. A complete record that
passes validation is restored in the existing save format. Invalid records are skipped.

## What is in here

| Path | What |
| --- | --- |
| `module/` | the module itself (`init.lua`, `templates.lua`, options and texts) |
| `tools/publish.py` | copy `module/` into the game's `ucp/modules/improved-siegeengines-<version>` |
| `tools/check_sites.py` | every AOB, expected byte and operand, checked against both exes |
| `tools/check_static.py` | lua syntax, and every asm script assembled with UCP's own fasm.dll |

## Working on it

1. Edit `module/`, bump `module/definition.yml`.
2. `python tools/check_sites.py` and `python tools/check_static.py` - both must say ALL OK.
3. With the game closed: `python tools/publish.py`, then F5 and apply in the UCP3 GUI.

## How it works

* **Catapults**: one hook in `harassBuildingsWithSiegeAI` where the game starts its own
  direction-by-direction search; a ring scan out to the engine's range (from the game's range
  table) for the nearest enemy wall or damageable building, shot through the game's own path.
* **Tents**: wrappers on `placeSiegeTentAtAttackAngle` and
  `placeSiegeTentOrTunnelAtSuitableLocation` set a distance band for siege engine tents; the spot
  test in `algFindAttackAngle` and the layer test in `findAppropriateLocationForSiegeTent`
  check it against a chamfer distance map from the attacked castle's walls and fortifications.
  The spot test also frees spots whose troop is gone and whose 3x3 is clear; for an AI with the
  module's AI logic, only those no enemy troop can reach.
* **Docking**: `findFreeTileNearby` wrapped - the game's spot, then a diagonal corner dock,
  then the same wall up to three tiles along, in a fixed order.
* **Shields and towers**: the game's shield and tower branches in `aiCommandSiegeEngineTribes`
  are skipped; at its end the AI's shields, towers and ranged engines are collected in asm and
  lua gives the orders.
* **Crews**: `updateAIPlayerState` calls `clearOutdatedAITribes` on each turn of an attack; that
  call is wrapped, and after it lua crews the AI's waiting engines.
* **Per AI**: a byte per AI type, written by the AIC Loader from `ImprovedSiegeEngines_AILogic`.
  Each AI-side hook reads it by the owner's AI type; with 0 the game's own branch runs.

Modules can call `isClimbingReady()`, `getFreeSeats(towerIndex)` and `boardUnit(towerIndex, unitIndex)` on the public interface.
`registerTowerCrewPolicy(callback)` lets one module choose the crew before the AI tower update tries proximity boarding. The callback receives the tower index and returns true to skip proximity boarding for that update. It can register before or after passenger support initializes.

## Vanilla and Recommended

Every option of the module is off by default, so the module alone plays like the original
game. Two plugins in this repository form the Improved Siegeengines family in the launcher:
`improved-siegeengines-recommended` (offered first) switches on the recommended settings, `improved-siegeengines-vanilla`
keeps everything off. Plugins that build on the module set the options they need themselves.
