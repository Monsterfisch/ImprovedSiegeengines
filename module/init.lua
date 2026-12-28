--[[
  Improved Siegeengines

  Four changes to how the AI uses siege engines, each switchable on its own:

  1. Catapults and trebuchets pick their own targets. The game's own search only looks one
     direction at a time and only at walls standing tall; when it finds nothing the engine
     rolls on towards the castle until it stands in front of the wall. Now the engine first
     looks all round, as far as it can throw, for the nearest enemy wall, tower, gatehouse or
     building, and shoots that from where it stands.
     The game only ever looks for a target when an engine stands idle: one that walks - to a
     raid's target, with the army, forward in the AI's siege steps - passes everything in range.
     Now a walking AI catapult or trebuchet runs the same search every 16 ticks, and when it
     finds something it stops and goes idle, where the game's own target choice (with the
     search above) shoots it.
     The search is for the engine's siege target player only; once that player's lord is dead
     it takes any enemy, so the engines go on with the next opponent.
     A walking AI fire ballista checks every 16 ticks too, with the game's own target rules of
     an idle AI fire ballista: an enemy unit in range, else a burnable enemy building whose
     centre is in range. With one it stops and aims at it, as the game's idle code would.
     Each engine searches once per check: a stopped engine shoots what its check found.

  2. Siege tents. Every tent spot the AI ever used stayed marked as used for the rest of the
     game, so in a long game the tents went further and further out. A spot is free again
     once its troop is gone, nothing stands on it and no enemy that could hit an engine there
     is in reach. Tents for catapults, trebuchets and fire ballistas go where the engine can
     reach the castle: 0 to `variation` tiles short of its range from the castle's walls and
     towers, picked a bit differently for each tent. Tents for rams, siege towers and shields go
     6 to 6 + `variation` tiles beyond archer and crossbow reach. Every tent keeps a free tile to
     the next siege tent, so no tent stands on another's entrance, unless there is no other site.
     A tent spot is offered only while its 3x3 is free.

  3. Siege towers. A tower docks where the game would, else with its corner against a
     diagonal wall, else at the same wall up to three tiles along. The AI no longer waits for
     its own list of "good walls": an idle tower looks for the nearest enemy wall it can dock at,
     and when there is none it walks with the army's patrol troops (or the main army) like a big
     shield until there is.
     With `crew`, a siege tower without its full crew does not move, whoever ordered it: it waits
     for its engineers, as the game's own idle tower does, gets no orders from the module and
     an AI tower takes no passengers until then.

  4. Portable shields walk with the AI's own troops only: the moat fillers first, then the
     ranged siege engines, then the backup troops - never the main army, never a deer. More
     shields than places are spread evenly; with nobody to walk with they wait.

  Only the AI's siege engines are changed, except the docking and the crew in 3, which every
  tower uses. An AI whose AIC sets ImprovedSiegeEngines_AILogic to false keeps the game's own
  siege logic: the targets, shooting on the way and scatter in 1, the tents by range, the
  engineers, the tower orders and docking in 3, 4 and its passengers in 5 are off for it.

  5. Siege tower passengers (riders.lua): foot soldiers ride on top of a siege tower, up to passenger_seats (1-9),
     shooting from there while it rolls; AI towers take on their own ranged troops close by.
]]

local templates = require("templates")

local MODULE_NAME = "improved-siegeengines"

local DEFAULTS = {
  catapults = { enabled = false, on_the_way = false, other_enemies = false, scatter = 100,
    drop_destroyed = false, stances = false, move_up = false, spare_friendly_walls = false },
  tents = { free = false, range = false, variation = 10, engineers = false, defensive_crews = false,
    end_placement = false },
  towers = { dock = false, orders = false, crew = false, pits = false, pit_damage = 10, passengers = false, ai_passengers = false, passenger_lift = 4, passenger_slow = false,
    fall_damage = 100, health_bar_drop = 0, passenger_seats = 9, deselect_boarding = false, boarding_speech = false },
  shields = { enabled = false },
  oil = { aim = false, spread = false, amount = 41, damage = false, impact = 0 },
  diagnostics = { log = false },
}

---------------------------------------------------------------------------------------
-- What the game's code looks like where this module reads it
---------------------------------------------------------------------------------------

-- harassBuildingsWithSiegeAI(unit): an AI catapult, trebuchet or fire ballista choosing what
-- to throw at. The same layout in both executables.
local AOB_HARASS = "83 EC 10 53 55 56 57 8B 7C 24 24 8B C7 69 C0 90 04 00 00"
local HARASS_HOOK = { 0x1BB, { 0xBB, 0x15, 0x00, 0x00, 0x00 } }   -- mov ebx, 0x15
-- The building-target branch: movsx ecx, [esi + 0x94A] / imul ecx, ecx, 0x32C /
-- mov edx, [ecx + uid] / cmp edx, [esi + 0x9B4] / jne lost.
local HARASS_BUILDING = { 0xCF, { 0x0F, 0xBF, 0x8E, 0x4A, 0x09, 0x00, 0x00, 0x69, 0xC9, 0x2C, 0x03, 0x00, 0x00, 0x8B, 0x91 } }
local HARASS_TARGET_CHECK = { 0xE2, { 0x3B, 0x96, 0xB4, 0x09, 0x00, 0x00, 0x75, 0x4C } }
local HARASS_TARGET_BACK = 0xEA
local HARASS_TARGET_LOST = 0x136
local HARASS_HOOK_SIZE = 5
local HARASS_RESULT = { 0x1C0, { 0xC7, 0x05 } }                     -- mov [ALG_ResultTile2], 0
local HARASS_TARGET_X = { 0x306, { 0x8B, 0x3D } }                   -- mov edi, [ALG_TargetX]
local HARASS_TARGET_Y = { 0x30C, { 0x8B, 0x15 } }                   -- mov edx, [ALG_TargetY]
local HARASS_SHOOT = 0x306
local HARASS_MAP_ORIENTATION = { 0x2EA, { 0x2B, 0x05 } }  -- sub eax, [map orientation]                                          -- ... and on to the shot

-- findBestAttackTargetTileWithHeightAndOwner: the building array and the "can be damaged" table.
local AOB_CONE = "83 EC 24 83 C8 FF 55 56 8B F1 89 44 24 18"
local CONE_TYPE = { 0x24E, { 0x0F, 0xBF, 0x8F } }                   -- movsx ecx, [edi + type]
local CONE_HEALTH = { 0x255, { 0x83, 0x3C, 0x8D } }                 -- cmp [ecx*4 + table], 0
local CONE_OWNER = { 0x263, { 0x0F, 0xBF, 0x97 } }                  -- movsx edx, [edi + owner]

-- The game's range check by ranged unit type: crossbowmen read the crossbow bolt's entry of the
-- range table (tiles by projectile). Rebalancer and Custom Projectiles rewrite the table read in
-- acquireShootTarget, not this one.
local AOB_XBOW_RANGE = "83 FB 17 75 0B 8B 0D ? ? ? ? 0F AF C9 EB 44 83 FB 46"
local XBOW_RANGE = { 0x05, { 0x8B, 0x0D } }  -- mov ecx, [crossbow bolt range]

-- placeSiegeTentsAndAssignEngineers: the two ways a siege tent is placed.
local AOB_TENTS = "83 EC 10 89 4C 24 08 8B 4C 24 14 0F BE 81 ? ? ? ?"
local TENTS_ANGLE_CALL = 0x2DE              -- call placeSiegeTentAtAttackAngle
local TENTS_SUIT_CALL = 0x2FA               -- call placeSiegeTentOrTunnelAtSuitableLocation
local TENT_PROLOGUE = { 0x53, 0x8B, 0x5C, 0x24, 0x08 }   -- push ebx; mov ebx, [esp+8]
local ANGLE_FIND_CALL = 0x37                -- call algFindAttackAngle
local SPOT_HOOK = { 0x1A1, { 0x8B, 0xC8, 0xC1, 0xE1, 0x05, 0x83, 0xB9 } }
local SPOT_HOOK_SIZE = 0x15                 -- up to the je, which stays the game's
local SPOT_THREE = 0x1A8                    -- cmp [ecx + spots.three], 0
local SPOT_TRIBE = { 0x1AF, { 0x83, 0xB9 } } -- cmp [ecx + spots.tribeID], 0
local SPOT_FOUND = { 0x1B6, { 0x0F, 0x84 } } -- je <return the spot>

-- findAppropriateLocationForSiegeTent: the test of the AI's distance layer.
local AOB_LOCATION = "83 EC 0C 55 56 57 8B 7C 24 20"
local LOCATION_HOOK = { 0x15F, { 0x83, 0x7C, 0x24, 0x30, 0x00, 0x8B, 0xC3, 0x74, 0x26 } }
local LOCATION_HOOK_SIZE = 0x2F
local LOCATION_ATTACKED = { 0x172, { 0x8B, 0x9B } }
local LOCATION_LAYER = { 0x17E, { 0x0F, 0xB6, 0x9C, 0x33 } }
-- ... and its jl that takes a tile once the 3x3 is free and level; past it the search goes on.
local LOCATION_ADMIT = { 0x350, { 0x83, 0xFB, 0x08, 0x75, 0x0D, 0x2B, 0x7C, 0x24, 0x24, 0x83, 0xFF, 0x0C, 0x0F, 0x8C } }
local LOCATION_ADMIT_JUMP = 0x35C

-- useAITribe_0x12_toPlaceSiegeTentsAndAssignEngineers: siege engine unit types and the
-- building type of each one's tent.
local AOB_ENGINEERS = "83 EC 18 8B D1 8B 4C 24 1C 69 C9 F4 39 00 00"
local ENGINEERS_UNIT_TYPES = { 0x110, { 0x3B, 0x0C, 0x85 } }
local ENGINEERS_TENT_TYPES = { 0x12E, { 0x8B, 0x1C, 0x85 } }

-- aiCommandSiegeEngineTribes(player): towers, rams and shields, once per AI round.
local AOB_COMMAND = "83 EC 14 53 55 56 8B 74 24 24 8B C6"
local CMD_TRIBE_IDS = { 0x18, { 0x0F, 0xBF, 0x81 } }
local CMD_STRIDE = { 0x36, { 0x69, 0xDB } }
local CMD_UNITS = { 0xB6, { 0xBB } }                 -- mov ebx, units[1].type
local CMD_TOWER = { 0x105, { 0x0F, 0xBF, 0x83, 0x4A, 0x02, 0x00, 0x00 } }
local CMD_WIDE = { 0x11C, { 0x83, 0xBA } }           -- the AI's walls for towers and rams
local CMD_TRIBES = { 0x12F, { 0xB9 } }
local CMD_ASSIGN = { 0x134, { 0xE8 } }               -- call assignAttackTargetsForTribe
local CMD_SHIELD = { 0x19F, { 0x0F, 0x85 } }         -- jne <next unit>
local CMD_FOLLOW = { 0x1C9, { 0x66, 0x89, 0x86 } }
local CMD_FOLLOW_UID = { 0x1DC, { 0x89, 0x96 } }
local CMD_LEADER = { 0x1E2, { 0x0F, 0xBF, 0xB8 } }
local CMD_BACKLINK = { 0x1EF, { 0x66, 0x89, 0x88 } }
local CMD_MOVE = { 0x22A, { 0xE8 } }                 -- call giveTribeMoveInstruction
local CMD_DIRECTIONS = { 0x241, { 0xB9 } }       -- mov ecx, DirectionAlgorithmState
local CMD_ORIENT = { 0x246, { 0xE8 } }           -- call calculatePreferredRelativeOrientation
local CMD_ORIENTATION = { 0x24B, { 0x66, 0x8B, 0x15 } }   -- mov dx, [ALG_Orientation]
local CMD_NEXT = 0x265                               -- add ebx, 0x490: the next unit
local CMD_LAST = { 0x26B, { 0x81, 0xFB } }           -- cmp ebx, units[last].type
local CMD_EPILOGUE = { 0x27B, { 0x5F, 0x5E, 0x5D, 0x5B, 0x83, 0xC4, 0x14, 0xC2, 0x04, 0x00 } }
local CMD_EPILOGUE_SIZE = 7

-- UnitsState::findFreeTileNearby(unit, wallTile): where a siege tower stands to dock. Found
-- past its first nine bytes, which are the ones a module hooking it rewrites.
local AOB_FREE_TILE = "56 69 ED 90 04 00 00 8B 85 ? ? ? ? 0F BF 1C 45"
local FREE_TILE_START = -9
local FREE_TILE_PROLOGUE = { 0x83, 0xEC, 0x10, 0x53, 0x55, 0x8B, 0x6C, 0x24, 0x1C }
local FREE_TILE_SIZE = 9
local FREE_TILE_PF = { 0x5A, { 0xB9 } }
local FREE_TILE_NAVIGATE = { 0x67, { 0xE8 } }


-- giveTribeAnInstruction, sending engineers into a siege building: its entrance test (which moves
-- a blocked entrance), and the two calls that take the engineer out of the selection.
local AOB_INSTRUCTION = "83 EC 1C 8B 44 24 20 69 C0 ? ? 00 00 53 8B 5C 24 30 55 8D 2C 08 33 D2 56 0F BF 75 5C"
local INSTRUCTION_ENTRANCE = 0x1D1F        -- call resolveBuildingEntryAccessibility
local INSTRUCTION_DESELECT = 0x1DC5        -- call deselectUnit
local INSTRUCTION_UNSELECT = 0x1DDA        -- call clearOrDeselectUnitFromSelection

-- Engineers for siege tents and engines. IDLE: the states the game's crew of idle engineers takes
-- (assignRequiredIdleEngineersToNewTribe), and 0. An engineer sent into a tent walks in state
-- TO_TENT. An engineer the order to man an engine (MAN) sent walks in state TO_ENGINE with that
-- engine in U.MAN_ENGINE, to a spot two tiles from it, and keeps that engine when it stands idle. An unmanned engine waits in state WAITING and takes such
-- engineers whose micro x and y are each nearer than BESIDE to its own and whose height
-- (U.HEIGHT + U.BUILDING_HEIGHT) differs from its own by at most BESIDE_HEIGHT (ram 0x545D9B,
-- 0x545DF1; catapult 0x5687B9, 0x568811; trebuchet 0x56994A, 0x5699A4; Extreme 0x5461BB, 0x546211,
-- 0x568BD9, 0x568C31, 0x569D6A, 0x569DC4). That crew code's calls create a troop and add an
-- engineer to it; the order to man an engine asks the engine's free seats.
local CREWING = {
  IDLE = { [0] = true, [1] = true, [2] = true, [0x69] = true },
  TO_ENGINE = 0x65,
  FROM_TENT = 0x6D,
  MAN = 0x10,
  WAITING = 6,
  TO_TENT = 8,
  BESIDE = 30,
  BESIDE_HEIGHT = 16,
  AOB_ENGINEER_CREW = "8B 44 24 04 55 57 50 B9 ? ? ? ? E8 ? ? ? ? BF 01 00 00 00 39 3D ? ? ? ? 8B E8 0F 8E",
  CREW_CREATE = 0x0C,                    -- call createTribeForPlayer
  CREW_ADD = 0xB1,                       -- call addUnitToTribe
  INSTRUCTION_SEATS = 0x1E36,            -- call the engine's free seats
  -- UpdateSiegeTower, an idle tower: it waits (WAITING) unless its crew (U.CREW) is the required
  -- engineer count.
  AOB_TOWER_CREW = "66 8B 86 ? ? ? ? 66 2D ? 00 66 F7 D8 5F 1B C0 83 E0 ? 66 89 86",
  TOWER_CREW = { 0x00, { 0x66, 0x8B, 0x86 } },    -- mov ax, [esi + crew]
  TOWER_CREW_NEEDED = 0x09,                       -- sub ax, the required count
  -- ... and its order state dispatch: the two states of a tower on its way (0x65 to a wall, 1).
  AOB_TOWER_MOVE = "66 3D 65 00 0F 84 ? ? ? ? 66 3D 01 00 0F 84 ? ? ? ? 66 3D 08 00 0F 85",
  TOWER_MOVE_SIZE = 0x14,
  -- updateAIPlayerState(player), each turn of an AI with an attack under way: its call of
  -- clearOutdatedAITribes(player) before the attack state's step. That step gives the siege orders
  -- (aiCommandSiegeEngineTribes) every turn of attack states 3 and 4, every fourth turn of state 5
  -- (a turn in state 6 starts that count again) and none in state 6.
  AOB_ATTACK_TURN = "56 8B CB E8 ? ? ? ? 8B 87 ? ? ? ? B9 01 00 00 00 3B C1 75",
  TURN_CALL = 0x03,
  -- updateAIBehaviour, each turn of an AI: its call of aiCreateSiegeUnits(player). That function
  -- builds the mangonels and ballistas on towers, trebuchets and fire ballistas of the AI's castle
  -- plan, at most three of each (0x4D209B), and mans only those, one engine a turn, with idle home
  -- engineers (assignRequiredIdleEngineersToNewTribe): order state FREE, neither attack (10) nor
  -- harassing (HARASS) engineers, no oil duty (U.DUTY). Short of them it sets the AI's request
  -- (RECRUIT) for aiRecruitEngineers, called next, to recruit one engineer.
  AOB_HOME_TURN = "57 8B CB E8 ? ? ? ? 57 8B CB E8 ? ? ? ? 57 8B CB E8 ? ? ? ? 57 8B CB E8 ? ? ? ? 39 3D ? ? ? ? 0F 85",
  HOME_CALL = 0x03,
  RECRUIT = { 0x305, { 0xC7, 0x81 } },   -- mov dword [ecx + request], 1
  FREE = { [1] = true, [2] = true, [0x69] = true },
  HARASS = 0x16,
}

-- UpdateEngineer: how many engineers a siege building needs.
local AOB_UPDATE_ENGINEER = "51 8B 0D ? ? ? ? 8B C1 69 C0 90 04 00 00 83 3D ? ? ? ? 00"
local ENGINEER_REQUIRED = 0x10FD           -- call getRequiredEngineerCountForSiegeBuilding

-- The oil engineers' code sites, in one table (the main chunk is near Lua's 200 locals).
local OILAT = {
  -- UpdateEngineer, pouring oil (state 0xA, the frame the pot is emptied) and the end of it.
  ENGINEER_POUR = { 0x19B0, { 0x66, 0x89, 0xB0 } },      -- mov [eax + resourceToDeposit], si
  ENGINEER_POUR_SIZE = 7,
  ENGINEER_EPILOGUE = { 0x1A30, { 0x5F, 0x5E, 0x5D, 0x5B, 0x59, 0xC3 } },

  -- ifNecessaryThrowOilAutomatically: taking an enemy as the target of an automatic pour.
  AOB_AUTO_OIL = "83 EC 0C 56 8B 74 24 14 69 F6 90 04 00 00",
  AUTO_OIL_TAKE = { 0x229, { 0x66, 0xC7, 0x86 } },      -- mov word [esi + targeting], 0x14
  AUTO_OIL_TAKE_SIZE = 9,
  AUTO_OIL_FAIL = { 0xB7, { 0x5B, 0x5F, 0x33, 0xC0 } },  -- pop ebx / pop edi / xor eax, eax

  -- The oil pot's entity: where it lands it calls the fire function (owner, mx, my, z, 5).
  AOB_OIL_POT = "A1 ? ? ? ? ? ? ? ? 00 00 0F B7 88 ? ? ? ? 66 83 F9 0E",
  OIL_POT_FIRE = 0xFC,
  FIRE_AT = { 0x4B, { 0x81, 0xF9, 0x8F, 0x01, 0x00, 0x00 } },   -- past the random nudge
  FIRE_STRENGTH = { 0x1A0, { 0x66, 0x89, 0x91 } },   -- mov [ecx + fire.strength], dx
  -- updateEntities, once a tick: the oil flows on from here. The pattern starts after the
  -- prologue, so it also matches when another module has hooked the prologue.
  AOB_ENTITIES = "8B 0D ? ? ? ? B8 67 66 66 66 F7 E9 C1 FA 02 8B C2 C1 E8 1F 03 C2 8D 04 80 03 C0 2B C8 75 07 C7 46 08 19 00 00 00",
  ENTITIES_PROLOGUE = { 0x00, { 0x51, 0x53, 0x55, 0x56, 0x8B, 0xF1 } },
  ENTITIES_PROLOGUE_SIZE = 6,
  OIL_STEP = 3,            -- ticks the oil takes from one tile to the next
  OIL_EVENTS = 1024,       -- queued fires and damage, all pots together
  OIL_REACH = 5,           -- tiles the game's own oil fire (strength 5) covers by itself
  OIL_SEED_GAP = 5,        -- beyond that, a further pour every this many tiles along the oil
  OIL_SEED = 5,            -- of this strength (the original pour's, it spreads 4 tiles each way)
  OIL_POT_SOUND = { 0x121, { 0xB9 } },    -- mov ecx, SFXState / call playSFXAtLocation(x, y, 0x65)
  OIL_POT_SOUND_CALL = 0x126,
  -- the "can it burn" test, as the siege engines' target search calls it
  CONE_FLAMMABLE = 0x281,

  -- giveMoveCommand: the "impossible location" line (playUnitSpeech(type, 9)) for the local player.
  AOB_MOVE_COMMAND = "83 EC 08 8B 44 24 10 8B 54 24 18",
  MOVE_LOCAL_PLAYER = { 0x16C, { 0x3B, 0x15 } },
  MOVE_SFX = { 0x22B, { 0xB9 } },
  MOVE_SPEECH = 0x230,
  SPEECH_IMPOSSIBLE = 9,

  -- TileMapState::processDamageToBuilding(tile, x, y, damage, 0, player, 0, unit)
  AOB_BUILDING_DAMAGE = "83 EC 0C 53 55 56 8B 74 24 30",
}

-- UpdateCatapult: its call of setDestinationForUnit. Several modules hook that function's own
-- first bytes, so it is found through a call (and called through their hooks). Its call of
-- removeUnitFromTribe (mov ecx, the troops) takes a unit out of its troop.
local AOB_UPDATE_CATAPULT = "83 EC 74 53 8B 1D ? ? ? ? 55 56"
local CATAPULT_SET_DESTINATION = 0x87F
local CATAPULT_LEAVE_TRIBE = { 0x679, { 0xB9 } }
local AOB_PLAYER_AIC = "69 C0 F4 39 00 00 8B 88 ? ? ? ? 69 C9 A4 02 00 00"
-- The defense-row mapper body, after AIV Troop Behaviour's ten-byte hook.
local AOB_UNIT_TYPE = "0F B7 88 ? ? ? ? 66 83 F9 01 0F BF 90 ? ? ? ? 75 09 0F BF 88 ? ? ? ? EB 03 0F BF C9"
local AOB_TEAMS = "8B 0C 85 ? ? ? ? 8B 44 24 30 3B 0C 85 ? ? ? ?"
local TEAMS_OPERAND = 0x03
local AOB_TICKS = "8B 87 50 0A 00 00 8B 8F 98 09 00 00 8B 15"
local TICKS_OPERAND = 0x0E
local AOB_TILE_FLAGS = "F7 04 9D ? ? ? ? 00 01 00 00"
-- updateUnits, where it calls each unit's update function from the table by unit type
-- (smarter-recruits patches the 8 bytes before this), and the current unit before that.
local AOB_UPDATE_CALL = "0F BF 91 A2 06 00 00 8B 04 95 ? ? ? ? FF D0"
local UPDATE_TABLE = { 0x07, { 0x8B, 0x04, 0x95 } }
local UPDATE_CURRENT_AT = -0x19
local UPDATE_CURRENT_BYTE = { 0xA1 }
-- UnitsState::stopWalking(unit): clears a unit's path (what the game's attack orders call).
local AOB_STOP_WALKING = "8B 44 24 04 69 C0 90 04 00 00 03 C1 33 C9 66 89 88 ? ? 00 00 66 89 88 ? ? 00 00 "
  .. "66 89 88 ? ? 00 00 66 89 88 ? ? 00 00 C2 04 00"
local TILE_FLAGS_OPERAND = 0x03
-- UpdateFireBallista, an idle AI fire ballista: the test for its crew, then targetingType 3 and with
-- the closest enemy within the gate acquireShootTarget(unit) for an enemy unit in range, else
-- aiFindBuildingToAttack(owner, x, y, radius) for a burnable enemy building, which becomes its
-- building target for harassBuildingsWithSiegeAI(unit); on success the aim state.
-- Rebalancer rewrites the gate and the radius. acquireShootTarget is found through this call, as
-- other modules rewrite its first bytes.
local FB = {
  AOB_FIRE_BALLISTA = "66 C7 86 ? ? ? ? 03 00 66 81 BE ? ? ? ? ? ? 7F 14 A1 ? ? ? ? 50 B9 ? ? ? ? E8",
  FB_CREW = { -0x51, { 0x66, 0x83, 0xBE } },                      -- cmp word [esi + crew], 2
  FB_TARGETING = { 0x00, { 0x66, 0xC7, 0x86 } },    -- mov word [esi + targetingType], 3
  FB_SEARCH = 0x07,
  FB_ENEMY = { 0x09, { 0x66, 0x81, 0xBE } },        -- cmp word [esi + closest enemy], gate
  FB_GATE = 0x10,
  FB_UNITS_STATE = { 0x1A, { 0xB9 } },
  FB_ACQUIRE = 0x1F,                                -- call acquireShootTarget
  FB_RADIUS = { 0x48, { 0x6A } },                   -- push radius (tiles)
  FB_BUILDINGS_STATE = { 0x4D, { 0xB9 } },
  FB_FIND_BUILDING = 0x52,                          -- call aiFindBuildingToAttack
  FB_BUILDING_TARGET = { 0x69, { 0x66, 0xC7, 0x81 } },   -- mov word [ecx + targetingType], 9
  FB_TARGET = { 0x72, { 0x66, 0x89, 0x81 } },            -- mov [ecx + target], ax
  FB_BUILDING_UID = { 0x7F, { 0x8B, 0x80 } },            -- mov eax, [eax + building uid]
  FB_TARGET_UID = { 0x85, { 0x89, 0x81 } },              -- mov [ecx + target uid], eax
  FB_SHOT = { 0x8B, { 0x66, 0x89, 0xB9 } },              -- mov [ecx + shot unit], di (-1)
  FB_HARASS = 0x98,                                      -- call harassBuildingsWithSiegeAI
  FB_AIMING = { 0xC7, { 0x66, 0xC7, 0x00 } },            -- mov word [eax], 8: the aim state
}

---------------------------------------------------------------------------------------
-- Layouts (the same in both executables unless read from code above)
---------------------------------------------------------------------------------------

local U = { STRIDE = 0x490, STATE = 0x8C, TYPE = 0x8E, OWNER = 0x96, UID = 0x98, TARGET_UID = 0xA0,
  MICRO_X = 0xB6, MICRO_Y = 0xB8, HEIGHT = 0xBA, BUILDING_HEIGHT = 0xBC, X = 0xC4, Y = 0xC6, DEPOSIT = 0x388, CLOSEST_ENEMY = 0x2A6,
  TILE = 0xD4, DYING = 0x2A0, ORDER_STATE = 0x2C0, TRIBE = 0x2D8, TARGET = 0x336,
  TARGETING = 0x39C, WALL_TILE = 0x3A8, DOCK_TILE = 0x3B8, SIEGE_BYTE = 0x3FE, WALL_X = 0x3E8,
  MAN_ENGINE = 0x39E, WALL_Y = 0x3EA, CREW = 0x3B4, COOLDOWN = 0x3BC, SIEGE_TARGET = 0x432, BEHAVIOUR = 0x42A, DUTY = 0x42E, STATE_OFFSET = 0x614 }
local P = { STRIDE = 0x39F4, HAS_KEEP = 0x94, KEEP_TILE = 0x1E0, LORD = 0x21F8, LORD_UID = 0x21FC,
  AI_TYPE = 0x2300, ATTACKED = 0x2BD8,
  TRIBE_IDS = 0x310C, TRIBE_UIDS = 0x329C }
local T = { OWNER = 0x2C, UID = 0x34, STATE = 0x40, LEADER = 0x5A }
local MAP = { HEIGHT = 0x29FA30, FLAGS = 0x165160, WALL_OWNER = 0x2C6E50, AREA = 0x363ED0, Y_OF_TILE = 0x742B90,
  ROWS = 0x8A40F8, VALID = 0x71BA90, BUILDINGS = 0x2029B0, UNITS = 0x23D7E0 }
local B = { STRIDE = 0x32C, STATE = 0xD0, TYPE = 0xD2, OWNER = 0xD6, UID = 0xD8, X = 0xEE, Y = 0xF0,
  MAX_HEALTH = 0x10E, SIZE = 0xF8, RUBBLE = 0xC4,
  ENTRY_X = 0xFE, ENTRY_Y = 0x100, WORKERS = 0x19A, STATE_OFFSET = 0x14 }

local TILES = 0x13A10
local MAX_TRIBES = 1251          -- 1250 troops, in both executables
local MAX_THREATS = 4000
local MELEE_REACH = 10
-- Added to a civilian building's distance in the catapults' search: any fortification in reach
-- comes first.
local CIVILIAN_PENALTY = 0x1000000
-- Added for a wall or building of another enemy than the besieged player: his come first.
local OTHER_PENALTY = 0x2000000
-- A ranged engine's tent stands this many tiles inside its reach, and a tent this many tiles
-- beyond an enemy's: the tent's own 3x3 and the tile or two the engine rolls out beside it.
local TENT_MARGIN = 6
local TOWER_RADIUS = 100
local TOWER_TESTS = 32
local WIDE_STRIDE = 0x177BC

local UT = { LORD = 55, ENGINEER = 30, SHIELD = 60, TOWER = 58, RAM = 59, CATAPULT = 39, TREBUCHET = 40, MANGONEL = 41, FIRE_BALLISTA = 77 }
-- Catapult, trebuchet, mangonel, fire ballista and the tower ballista.
local RANGED_ENGINES = { [39] = true, [40] = true, [41] = true, [77] = true, [61] = true }
local UNIT_TYPES = 80

-- Troop slots in the AI's attack troop list (aiTribeIDs).
local SLOT_DIGGERS = { 0x11 }
local SLOT_ENGINEERS = 0x12
local SLOT_BACKUP = { 0xBA, 0xBB, 0xBC }
local SLOT_PATROL = { 0x0F, 0x10 }
local SLOT_SIEGEDEF = { 0xBE, 0xBF }
local SLOT_MAIN = { 0xC0, 0xC1, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6, 0xC7 }
-- Every attack troop slot but the backup troops: where the attacking army's ranged troops are.
-- The backup troops only get shields and towers once none of those are left.
local SLOT_ATTACK = { 0xC0, 0xC1, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6, 0xC7, 0xBE, 0xBF, 0x0C, 0xBD,
  0x0F, 0x10 }
-- Archers, crossbowmen, Arab archers, slingers, horse archers, fire throwers.
local RANGED_TROOPS = { [22] = true, [23] = true, [70] = true, [72] = true, [74] = true, [76] = true }

-- The projectile of each ranged unit type: its entry in the game's range table.
local PROJECTILE = { [22] = 1, [23] = 7, [70] = 1, [72] = 0x21, [74] = 1, [76] = 0x22,
  [39] = 2, [40] = 3, [41] = 4, [77] = 0x25 }
-- Melee troops that could hit a siege engine.
local MELEE_THREATS = { 24, 25, 26, 27, 28, 37, 55, 71, 73, 75 }

-- The castle a ranged engine's tent is measured from and its engines shoot first: walls plus
-- these fortified buildings (gatehouses, drawbridge, towers). The keep's doors (71-73) are left
-- out - they cannot be destroyed.
local FORTIFICATIONS = { 45, 46, 47, 48, 49, 60, 61, 74, 75, 76, 77, 78 }

local ORDER_WALL, STATE_TO_WALL, STATE_DOCKING = 0x17, 0x65, 8
local ENGINEER_RADIUS = 60       -- idle engineers this close to a tent may be sent into it
local STUCK_ROUNDS = 3           -- AI rounds an engineer may stand still on its way to a tent
local KIND_TOWER_WALLS = 0x414

---------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------

local rd32, wr32 = core.readInteger, core.writeInteger

local function u16(address) return core.readSmallInteger(address) & 0xFFFF end
local function s16(address)
  local value = u16(address)
  if value >= 0x8000 then value = value - 0x10000 end
  return value
end
local function wr16(address, value) core.writeSmallInteger(address, value & 0xFFFF) end
local function byte(address) return core.readByte(address) & 0xFF end

local function scan(pattern, purpose)
  local found, address = pcall(core.AOBScan, pattern)
  if not found then error(purpose .. ": not found", 0) end
  return address
end

local function expectBytes(address, bytes, purpose)
  for index, value in ipairs(bytes) do
    if byte(address + index - 1) ~= value then
      error(string.format("%s at 0x%X is not the code this module knows", purpose, address), 0)
    end
  end
end

local function operand(base, site, purpose)
  expectBytes(base + site[1], site[2], purpose)
  return rd32(base + site[1] + #site[2])
end

local function callTarget(at, purpose)
  expectBytes(at, { 0xE8 }, purpose)
  return (at + 5 + rd32(at + 1)) & 0xFFFFFFFF
end

-- FASM gets a fixed 64 KB for source, symbols and output: strip the script, pass only what it
-- uses. Local labels (".name") become plain ones; every script is assembled on its own.
local function assemble(script, values)
  local lines = {}
  for line in script:gmatch("[^\n]+") do
    line = line:gsub(";.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if line ~= "" then lines[#lines + 1] = line end
  end
  local text = table.concat(lines, "\n"):gsub("%.(%a[%w_]*)", "L_%1") .. "\n"
  local used = {}
  for name, value in pairs(values) do
    if text:find("%f[%w_]" .. name .. "%f[^%w_]") then
      used[name] = value
    end
  end
  return core.allocateAssembly(text, used)
end

local function jumpCode(address, target, size)
  local code = { 0xE9, core.itob(core.getRelativeAddress(address, target, -5)) }
  for _ = 6, size do code[#code + 1] = 0x90 end
  return code
end

local function setting(config, group, name)
  local section = type(config) == "table" and config[group] or nil
  if type(section) == "table" and section[name] ~= nil then
    local value = section[name]
    if type(DEFAULTS[group][name]) ~= "boolean" or type(value) == "boolean" then return value end
    log(ERROR, "Improved Siegeengines: " .. name .. " must be on or off. Using the default.")
  end
  return DEFAULTS[group][name]
end

local function number(config, group, name, low, high)
  local value = setting(config, group, name)
  if type(value) ~= "number" then
    log(ERROR, "Improved Siegeengines: " .. name .. " must be a number. Using the default.")
  elseif value >= low and value <= high and value % 1 == 0 then
    return value
  else
    log(WARNING, "Improved Siegeengines: " .. name .. " is outside the allowed values. Using the default.")
  end
  return DEFAULTS[group][name]
end

local function try(purpose, fn)
  local ok, message = pcall(fn)
  if not ok then
    log(ERROR, purpose .. " is off. " .. tostring(message))
  end
  return ok
end

-- A cdecl function with no arguments that runs `callback` in lua.
local function luaFunction(purpose, callback)
  local pad = core.allocateCode({ 0x90, 0x90, 0x90, 0x90, 0x90, 0xC3 })
  local reported = false
  core.detourCode(function(registers)
    local ok, message = pcall(callback)
    if not ok and not reported then
      reported = true
      log(WARNING, string.format("%s: %s failed: %s", MODULE_NAME, purpose, tostring(message)))
    end
    return registers
  end, pad, 5)
  return pad
end

---------------------------------------------------------------------------------------
-- The module's state
---------------------------------------------------------------------------------------

local G = {}           -- addresses
local F = {}           -- game functions callable from lua
local O = {}           -- options
local patched = {}     -- { address, original bytes }, in the order written

local function patch(address, code, size)
  patched[#patched + 1] = { address = address, bytes = core.readBytes(address, size) }
  core.writeCode(address, code)
end

local function diag(format, ...)
  if O.log then log(INFO, MODULE_NAME .. ": " .. string.format(format, ...)) end
end

---------------------------------------------------------------------------------------
-- Troops, units and tribes
---------------------------------------------------------------------------------------

local function unitAt(index) return G.units + index * U.STRIDE end

local function unitAlive(index)
  if index <= 0 or index >= G.maxUnits then return false end
  local a = unitAt(index)
  return u16(a + U.STATE) == 2 and u16(a + U.DYING) == 0
end

local function tribeAt(tribe) return G.tribes + tribe * G.tribeStride end

local function tribeAlive(tribe)
  return tribe > 0 and tribe < MAX_TRIBES and u16(tribeAt(tribe) + T.STATE) == 2
end

local function friendly(owner, player)
  if owner == player then return true end
  if owner < 1 or owner > 8 then return false end
  return rd32(G.teams + 4 * owner) == rd32(G.teams + 4 * player)
end

-- The troop the AI keeps in `slot`, if it is still that troop and alive.
local function slotTribe(player, slot)
  local base = G.players + player * P.STRIDE
  local tribe = s16(base + P.TRIBE_IDS + 2 * slot)
  if tribe <= 0 or not tribeAlive(tribe) then return nil end
  if rd32(base + P.TRIBE_UIDS + 4 * slot) ~= rd32(tribeAt(tribe) + T.UID) then return nil end
  return tribe
end

-- A troop's leader, if it is alive, on the player's side and really in that troop.
local function leaderOf(tribe, player)
  local leader = s16(tribeAt(tribe) + G.leaderOffset)
  if not unitAlive(leader) then return nil end
  local a = unitAt(leader)
  if not friendly(s16(a + U.OWNER), player) then return nil end
  if s16(a + U.TRIBE) ~= tribe then return nil end
  return leader
end

local function troopsIn(player, slots, into)
  for _, slot in ipairs(slots) do
    local tribe = slotTribe(player, slot)
    local leader = tribe and leaderOf(tribe, player)
    if leader then
      into[#into + 1] = { tribe = tribe, unit = leader, uid = rd32(tribeAt(tribe) + T.UID) }
    end
  end
  return into
end

-- The attacking army's ranged troops (by their leader), in an order that looks random but is the
-- same on every machine of a multiplayer game: shuffled by troop uid.
local function rangedTroops(player)
  local all, ranged = troopsIn(player, SLOT_ATTACK, {}), {}
  for _, troop in ipairs(all) do
    if RANGED_TROOPS[u16(unitAt(troop.unit) + U.TYPE)] then
      troop.key = (troop.uid * 2654435761) & 0xFFFFFFFF
      ranged[#ranged + 1] = troop
    end
  end
  table.sort(ranged, function(p, q) return p.key < q.key end)
  return ranged
end

local function moveTribe(tribe, unit)
  local a = unitAt(unit)
  F.move(G.tribes, tribe, s16(a + U.X), s16(a + U.Y), 0, 0, 0)
end

-- The player's shields, towers and ranged engines (collected in asm), as the game's own loop
-- picks shields and towers: from a siege tent (byte 3), not the siege camp's own (behaviour
-- 0x15) and in a troop.
-- Where a player's keep stands, or nil.
local function keepAt(player)
  local base = G.players + player * P.STRIDE
  if rd32(base + P.HAS_KEEP) == 0 then return nil end
  local tile = rd32(base + P.KEEP_TILE)
  if tile <= 0 or tile >= TILES then return nil end
  local y = u16(G.tileY + 2 * tile)
  return tile - rd32(G.rows + 12 * y), y
end

-- A ranged engine of the attacking army, not one the AI keeps at home: built in a siege tent
-- (or sent on a raid), and nearer the attacked castle's keep than its own.
local function attackEngine(index, player)
  local a = unitAt(index)
  if byte(a + U.SIEGE_BYTE) ~= 3 and u16(a + U.BEHAVIOUR) ~= 0x16 then return false end
  local attacked = rd32(G.players + player * P.STRIDE + P.ATTACKED)
  if attacked < 1 or attacked > 8 then return false end
  local ex, ey = keepAt(attacked)
  local ox, oy = keepAt(player)
  if ex == nil or ox == nil then return true end
  local x, y = s16(a + U.X), s16(a + U.Y)
  return (x - ex) ^ 2 + (y - ey) ^ 2 < (x - ox) ^ 2 + (y - oy) ^ 2
end

local function siegeUnits(player)
  local found = { shields = {}, towers = {}, engines = {}, assault = {}, engineers = {}, home = {},
    skipped = { notTent = 0, camp = 0, noTroop = 0, homeEngines = 0 } }
  for i = 1, math.min(rd32(G.list), 1023) do
    local index = rd32(G.list + 4 * i)
    local a = unitAt(index)
    local kind = u16(a + U.TYPE)
    if kind == UT.ENGINEER then
      if unitAlive(index) then found.engineers[#found.engineers + 1] = index end
    elseif RANGED_ENGINES[kind] then
      if unitAlive(index) then
        local tent = byte(a + U.SIEGE_BYTE) == 3
        if tent and u16(a + U.BEHAVIOUR) ~= 0x15 then
          found.assault[#found.assault + 1] = index
        end
        if attackEngine(index, player) then
          found.engines[#found.engines + 1] = index
        else
          found.skipped.homeEngines = found.skipped.homeEngines + 1
          if not tent or u16(a + U.BEHAVIOUR) == CREWING.HARASS then found.home[#found.home + 1] = index end
        end
      end
    elseif byte(a + U.SIEGE_BYTE) ~= 3 then
      found.skipped.notTent = found.skipped.notTent + 1
    elseif u16(a + U.BEHAVIOUR) == 0x15 then
      found.skipped.camp = found.skipped.camp + 1
    elseif s16(a + U.TRIBE) <= 0 then
      found.skipped.noTroop = found.skipped.noTroop + 1
    else
      local list = kind == UT.SHIELD and found.shields
        or kind == UT.TOWER and found.towers or found.assault
      list[#list + 1] = index
      if kind == UT.TOWER then found.assault[#found.assault + 1] = index end
    end
  end
  return found
end

---------------------------------------------------------------------------------------
-- 4. Shields
---------------------------------------------------------------------------------------

local shieldTargets = {}    -- shield tribe -> the engine it walks with (lua only)

local function commandShields(player, units)
  if #units.shields == 0 then return end
  -- Where a shield may go: the moat fillers, the attacking army's ranged siege engines and its
  -- ranged troops; the backup troops only once none of those are left.
  local places = troopsIn(player, SLOT_DIGGERS, {})
  for _, engine in ipairs(units.engines) do
    local tribe = s16(unitAt(engine) + U.TRIBE)
    places[#places + 1] = { tribe = (tribe > 0 and tribeAlive(tribe)) and tribe or 0,
      unit = engine, uid = rd32(unitAt(engine) + U.UID), engine = true }
  end
  for _, troop in ipairs(rangedTroops(player)) do places[#places + 1] = troop end
  units.placesFound = #places

  local seen, shields = {}, {}
  for _, unit in ipairs(units.shields) do
    local tribe = s16(unitAt(unit) + U.TRIBE)
    if not seen[tribe] then
      seen[tribe] = { unit = unit }
      shields[#shields + 1] = tribe
    end
  end

  -- Nowhere to go: a shield that was walking with someone stops where it is and waits.
  -- None of those left: the backup troops.
  if #places == 0 then places = troopsIn(player, SLOT_BACKUP, {}); units.rangedFound = #places end
  if #places == 0 then
    for _, shield in ipairs(shields) do
      local base = tribeAt(shield)
      if s16(base + G.followOffset) ~= 0 or shieldTargets[shield] ~= nil then
        moveTribe(shield, seen[shield].unit)
        wr16(base + G.followOffset, 0)
        shieldTargets[shield] = nil
        diag("player %d: shield troop %d has nobody to walk with and waits", player, shield)
      end
    end
    return
  end

  -- Keep each shield where it already is while that place is still on the list and has no
  -- more than its share, so the shields stay spread evenly over the places there are.
  local share = math.max(1, #shields // #places)
  local counts, assigned = {}, {}
  for _, shield in ipairs(shields) do
    local base = tribeAt(shield)
    local link, linkUid = s16(base + G.followOffset), rd32(base + G.followUidOffset)
    local remembered = shieldTargets[shield]
    for i, place in ipairs(places) do
      local same
      if place.engine then
        same = remembered ~= nil and remembered.unit == place.unit and remembered.uid == place.uid
      else
        same = link == place.tribe and linkUid == place.uid
      end
      if same and (counts[i] or 0) < share then
        assigned[shield] = i
        counts[i] = (counts[i] or 0) + 1
        break
      end
    end
  end
  -- The others go to the place with the fewest shields, the better one on a tie.
  for _, shield in ipairs(shields) do
    if assigned[shield] == nil then
      local best
      for i = 1, #places do
        if best == nil or (counts[i] or 0) < (counts[best] or 0) then best = i end
      end
      assigned[shield] = best
      counts[best] = (counts[best] or 0) + 1
      diag("player %d: shield troop %d now walks with %s %d", player, shield,
        places[best].engine and "siege engine" or "troop",
        places[best].engine and places[best].unit or places[best].tribe)
    end
    local place = places[assigned[shield]]
    local base = tribeAt(shield)
    moveTribe(shield, place.unit)
    if place.tribe > 0 then
      wr16(base + G.followOffset, place.tribe)
      wr32(base + G.followUidOffset, rd32(tribeAt(place.tribe) + T.UID))
      wr16(tribeAt(place.tribe) + G.backlinkOffset, shield)
    else
      wr16(base + G.followOffset, 0)
    end
    shieldTargets[shield] = place.engine and { unit = place.unit, uid = place.uid } or nil
  end
end

---------------------------------------------------------------------------------------
-- 3. Siege towers
---------------------------------------------------------------------------------------

local function tileXY(tile)
  local y = u16(G.tileY + 2 * tile)
  return tile - rd32(G.rows + 12 * y), y
end

-- Send the tower at a wall the way its own update does when it finds one.
local function sendToWall(unit, wall, dock)
  local a = unitAt(unit)
  local dx, dy = tileXY(dock)
  local wx, wy = tileXY(wall)
  F.setDestination(G.unitsState, unit, dx, dy, 0)
  wr16(a + U.TARGETING, ORDER_WALL)
  wr16(a + U.ORDER_STATE, STATE_TO_WALL)
  wr16(a + U.TARGET, wall)
  wr32(a + U.WALL_TILE, wall)
  wr32(a + U.DOCK_TILE, dock)
  wr16(a + U.WALL_X, wx)
  wr16(a + U.WALL_Y, wy)
end

local towerMode = {}     -- tower unit -> "wall" / "list" / "follow", for the log
local towerStill = {}    -- tower unit -> { x, y, rounds } while it is on its way to a wall
local listFailed = {}    -- tower unit -> true once a wall from the AI's own list got it nowhere

local function commandTowers(player, units)
  if #units.towers == 0 then return end
  local attacked = rd32(G.players + player * P.STRIDE + P.ATTACKED)
  local wide = rd32(G.wide + player * WIDE_STRIDE)
  local escorts
  local followers = 0
  for _, tower in ipairs(units.towers) do
    local a = unitAt(tower)
    -- (a docked tower has left its troop and is not in the list at all)
    local busy = u16(a + U.TARGETING) == ORDER_WALL
      and (u16(a + U.ORDER_STATE) == STATE_TO_WALL or u16(a + U.ORDER_STATE) == STATE_DOCKING)
    -- on its way, but standing still for a while: that wall is not working out
    local x, y = s16(a + U.X), s16(a + U.Y)
    if busy then
      local seen = towerStill[tower]
      if seen and seen.x == x and seen.y == y then
        seen.rounds = seen.rounds + 1
      else
        seen = { x = x, y = y, rounds = 0 }
        towerStill[tower] = seen
      end
      if seen.rounds >= STUCK_ROUNDS then
        busy = false
        towerStill[tower] = nil
        if towerMode[tower] == "list" then listFailed[tower] = true end
      end
    else
      towerStill[tower] = nil
    end
    -- an unmanned tower waiting for its crew is neither stuck nor refused by its wall
    if u16(a + U.CREW) == 0 and u16(a + U.ORDER_STATE) == CREWING.WAITING then
      busy, towerMode[tower] = true, nil
    end
    if not busy and unitAlive(tower) and (not O.towerCrew or u16(a + U.CREW) == G.towerCrewNeeded) then
      -- given a wall from the AI's list last round and still not on its way: the list fails it
      if towerMode[tower] == "list" then listFailed[tower] = true end
      local tribe = s16(a + U.TRIBE)
      local wall = F.towerFind(tower, (attacked >= 1 and attacked <= 8) and attacked or 0, TOWER_RADIUS)
      local mode
      if wall ~= 0 then
        sendToWall(tower, wall, rd32(G.data + 0xFC))
        mode = "wall"
        listFailed[tower] = nil
      elseif wide ~= 0 and not listFailed[tower] then
        F.assign(G.tribes, tribe, KIND_TOWER_WALLS)
        if u16(a + U.TARGETING) == ORDER_WALL then
          mode = "list"
        else
          listFailed[tower] = true      -- the AI's own wall gave it no order
        end
      end
      if mode == nil then
        -- patrol troops first, then siege defence, the main army, any ranged troop of the attack,
        -- and the backup troops only when none of those are left
        if escorts == nil then
          escorts = {}
          for _, slots in ipairs({ SLOT_PATROL, SLOT_SIEGEDEF, SLOT_MAIN }) do
            troopsIn(player, slots, escorts)
          end
          if #escorts == 0 then escorts = rangedTroops(player) end
          if #escorts == 0 then escorts = troopsIn(player, SLOT_BACKUP, {}) end
        end
        if #escorts > 0 then
          followers = followers + 1
          moveTribe(tribe, escorts[(followers - 1) % #escorts + 1].unit)
          mode = "follow"
        end
      end
      if mode ~= nil and towerMode[tower] ~= mode then
        diag("player %d: siege tower %d %s", player, tower, mode == "wall" and
          string.format("goes to dock at wall tile %d", wall) or mode == "list" and
          "takes a wall from the AI's own list" or "walks with the army, no wall to dock at")
      end
      towerMode[tower] = mode
    end
  end
end

---------------------------------------------------------------------------------------
-- 2b. Engineers into their siege tents
---------------------------------------------------------------------------------------

local function buildingAt(index) return G.buildings + index * B.STRIDE end

-- The unit at `a` can walk to `tile`: the game's area test, as its tower docking search calls it.
local function reaches(player, a, tile)
  local to, from = s16(G.area + 2 * tile), s16(G.area + 2 * rd32(a + U.TILE))
  return F.navigate(G.pathFinder, player, to, from, 0) ~= 0
end

-- Send an engineer into a siege building the way the game's own order does: the entrance test
-- first (it moves a blocked entrance to a free side), then the way there, then the walk. The
-- tent order is written only once the game accepted the walk. An engineer of the attack engineer
-- troop then leaves it: the game's assault batch counts that troop's members as free engineers.
local function sendEngineer(unit, building, player)
  local a, ba = unitAt(unit), buildingAt(building)
  if F.entrance(G.buildingsState, building, 1, s16(a + U.X), s16(a + U.Y)) == 0 then return false end
  local ex, ey = s16(ba + B.ENTRY_X), s16(ba + B.ENTRY_Y)
  if ex < 0 or ey < 0 or ex >= 400 or ey >= 400 or byte(G.valid + ey * 400 + ex) == 0 then
    return false
  end
  if not reaches(player, a, rd32(G.rows + 12 * ey) + ex) then return false end
  if F.setDestination(G.unitsState, unit, ex, ey, 0) == 0 then return false end
  local tribe = s16(a + U.TRIBE)
  if tribe > 0 and tribe == slotTribe(player, SLOT_ENGINEERS) then F.leaveTribe(G.tribes, unit, tribe) end
  wr16(a + U.TARGET, building)
  wr32(a + U.TARGET_UID, rd32(ba + B.UID))
  wr16(a + U.ORDER_STATE, CREWING.TO_TENT)
  wr16(a + U.DEPOSIT, 0)
  F.deselect(G.unitsState, unit)
  F.unselect(G.unitsState, player, unit, 0)
  return true
end

local onTheWay = {}      -- engineer -> { x, y, rounds } while it walks to a tent

-- The engineer at `a` holds the order to man an engine that waits for its crew (state WAITING)
-- and can walk to it.
local function holdsWaiting(a, player)
  local engine = s16(a + U.MAN_ENGINE)
  if u16(a + U.TARGETING) ~= CREWING.MAN or not unitAlive(engine) then return false end
  local e = unitAt(engine)
  return u16(e + U.ORDER_STATE) == CREWING.WAITING and reaches(player, a, rd32(e + U.TILE))
end

-- The attack engineer troop stays with the game's assault batch: the batch crews its tents from
-- that troop and counts its members as free engineers. Engineers holding the order to man a
-- waiting engine they can walk to stay with it.
local function commandEngineers(player, units)
  local count = math.min(rd32(G.tlist), 255)
  if count == 0 or #units.engineers == 0 then return end
  local reserved = slotTribe(player, SLOT_ENGINEERS)
  local taken = {}
  for i = 1, count do
    local building = rd32(G.tlist + 4 * i)
    local ba = buildingAt(building)
    local need = 0
    if u16(ba + B.STATE) == 2 then
      need = F.required(G.buildingsState, building) - s16(ba + B.WORKERS)
    end
    if need > 0 then
      local uid = rd32(ba + B.UID)
      local bx, by = s16(ba + B.X), s16(ba + B.Y)
      local mine, idle = {}, {}
      for _, engineer in ipairs(units.engineers) do
        local a = unitAt(engineer)
        if not taken[engineer] and not holdsWaiting(a, player) then
          local state = u16(a + U.ORDER_STATE)
          local ours = s16(a + U.TARGET) == building and rd32(a + U.TARGET_UID) == uid
          local x, y = s16(a + U.X), s16(a + U.Y)
          if state == CREWING.TO_TENT and ours then
            -- on its way: it counts, unless it has stood still for a while (a way that closed)
            local seen = onTheWay[engineer]
            if seen and seen.x == x and seen.y == y then
              seen.rounds = seen.rounds + 1
            else
              seen = { x = x, y = y, rounds = 0 }
              onTheWay[engineer] = seen
            end
            if seen.rounds >= STUCK_ROUNDS then mine[#mine + 1] = engineer else need = need - 1 end
          elseif CREWING.IDLE[state] and (ours or state == 0) then
            if ours then
              mine[#mine + 1] = engineer
            elseif s16(a + U.TRIBE) ~= reserved then
              local d = (x - bx) * (x - bx) + (y - by) * (y - by)
              if d <= ENGINEER_RADIUS * ENGINEER_RADIUS then idle[#idle + 1] = { engineer, d } end
            end
          end
        end
      end
      table.sort(idle, function(p, q) return p[2] < q[2] end)
      for _, entry in ipairs(idle) do mine[#mine + 1] = entry[1] end
      for _, engineer in ipairs(mine) do
        if need <= 0 then break end
        if sendEngineer(engineer, building, player) then
          taken[engineer] = true
          onTheWay[engineer] = nil
          need = need - 1
          diag("player %d: engineer %d sent into siege tent %d", player, engineer, building)
        end
      end
    end
  end
end

-- A tent finished short of its crew spawns its engine unmanned and its workers come out with the
-- order to man it (state FROM_TENT, 0x420323); the engineers still on their way find no tent
-- (0x41F524). A waiting engine takes its engineers only all at once, when its whole crew with that
-- order stands beside it (ram 0x545E33, catapult 0x56884E, trebuchet 0x5699F1), in any order state.
-- The order to man an engine sends no more than the engine's free seats and takes each engineer it
-- sends out of the troop (0x529C1F).
-- Each turn of an attacking AI its waiting engines with free seats are crewed with that order. An
-- engine keeps the engineers on their way to it or beside it by its boarding test. The pool is
-- every other idle attack engineer, in any troop, but the ones holding the order for another
-- waiting engine they can walk to and the ones nearer their own keep than any waiting engine (the
-- AI's reserve for its next attack). Engines with their whole crew keep it; then the most engines
-- are completed: the fewest seats first, then the fewest missing, then by unit, while the pool and
-- all their engineers make up their crews. The engines left over give theirs to them, the nearest
-- that can walk there first. The first engine left over gathers the rest of the pool.
-- With `atHome`, each turn of the AI, the same rule crews its engines at home (not on the attack,
-- from no siege tent or a harassing one) from the engineers the game itself takes for them
-- (CREWING.FREE). With fewer engineers than seats it sets the game's request for one more.
local function crewEngines(player, units, atHome)
  local function manEngine(s, sent)
    local troop = F.createTribe(G.tribes, player)
    if troop <= 0 then return end
    for _, f in ipairs(sent) do
      if tribeAlive(f[2]) then F.leaveTribe(G.tribes, f[1], f[2]) end
      F.addToTribe(G.tribes, f[1], troop)
    end
    F.instruct(G.tribes, troop, CREWING.MAN, s.engine, rd32(unitAt(s.engine) + U.UID), 0)
    for _, f in ipairs(sent) do
      if s16(unitAt(f[1]) + U.TRIBE) == troop then F.leaveTribe(G.tribes, f[1], troop) end
    end
    diag("player %d: %d engineers sent to man engine %d", player, #sent, s.engine)
  end

  local waiting, short = {}, {}
  for _, engine in ipairs(atHome and units.home or units.assault) do
    local seats = F.seats(G.unitsState, engine)
    if seats > 0 and u16(unitAt(engine) + U.ORDER_STATE) == CREWING.WAITING then
      local e = unitAt(engine)
      waiting[#waiting + 1] = engine
      short[engine] = { engine = engine, seats = seats, x = s16(e + U.X), y = s16(e + U.Y),
        tile = rd32(e + U.TILE), crew = {} }
    end
  end
  if #waiting == 0 then return end
  local function beside(a, e)
    local height = s16(a + U.HEIGHT) + s16(a + U.BUILDING_HEIGHT) - s16(e + U.HEIGHT) - s16(e + U.BUILDING_HEIGHT)
    return math.abs(s16(a + U.MICRO_X) - s16(e + U.MICRO_X)) < CREWING.BESIDE
      and math.abs(s16(a + U.MICRO_Y) - s16(e + U.MICRO_Y)) < CREWING.BESIDE
      and math.abs(height) <= CREWING.BESIDE_HEIGHT
  end
  local kx, ky = keepAt(player)
  local function attacking(x, y)
    if not kx then return true end
    local home = (x - kx) * (x - kx) + (y - ky) * (y - ky)
    for _, engine in ipairs(waiting) do
      local s = short[engine]
      if (x - s.x) * (x - s.x) + (y - s.y) * (y - s.y) <= home then return true end
    end
    return false
  end
  local pool = {}
  for _, engineer in ipairs(units.engineers) do
    local a = unitAt(engineer)
    local state, tribe = u16(a + U.ORDER_STATE), s16(a + U.TRIBE)
    local x, y = s16(a + U.X), s16(a + U.Y)
    local s = u16(a + U.TARGETING) == CREWING.MAN and short[s16(a + U.MAN_ENGINE)]
    local behaviour = s16(a + U.BEHAVIOUR)
    local idle = CREWING.IDLE[state] and (atHome or behaviour == 10)
    if s and #s.crew < s.seats and (state == CREWING.TO_ENGINE or state == CREWING.FROM_TENT
        or idle and beside(a, unitAt(s.engine))) then
      s.crew[#s.crew + 1] = { engineer, tribe, x, y }
    elseif idle and (s or not holdsWaiting(a, player)) and (atHome and CREWING.FREE[state]
        and behaviour ~= 10 and behaviour ~= CREWING.HARASS and u16(a + U.DUTY) == 0
        or not atHome and attacking(x, y)) then
      pool[#pool + 1] = { engineer, tribe, x, y }
    end
  end
  local function missing(engine) return short[engine].seats - #short[engine].crew end
  table.sort(waiting, function(p, q)
    if (missing(p) == 0) ~= (missing(q) == 0) then return missing(p) == 0 end
    if short[p].seats ~= short[q].seats then return short[p].seats < short[q].seats end
    if missing(p) ~= missing(q) then return missing(p) < missing(q) end
    return p < q
  end)
  if atHome then
    local lacking = #pool
    for _, engine in ipairs(waiting) do lacking = lacking - missing(engine) end
    if lacking < 0 then wr32(G.players + player * P.STRIDE + G.recruit, 1) end
  end
  local budget = #pool
  for _, engine in ipairs(waiting) do budget = budget + #short[engine].crew end
  local crewed, rest = {}, {}
  for _, engine in ipairs(waiting) do
    local s = short[engine]
    if s.seats <= budget then
      budget = budget - s.seats
      crewed[#crewed + 1] = s
    else
      rest[#rest + 1] = s
    end
  end
  local donors = {}
  for _, f in ipairs(pool) do donors[#donors + 1] = f end
  for _, s in ipairs(rest) do
    for _, f in ipairs(s.crew) do donors[#donors + 1] = f end
  end
  local given = {}
  for _, s in ipairs(crewed) do
    local need = s.seats - #s.crew
    if need > 0 then
      local near = {}
      for i, f in ipairs(donors) do
        if not given[f[1]] then
          local dx, dy = f[3] - s.x, f[4] - s.y
          near[#near + 1] = { f, dx * dx + dy * dy, i }
        end
      end
      table.sort(near, function(p, q)
        if p[2] ~= q[2] then return p[2] < q[2] end
        return p[3] < q[3]
      end)
      local sent = {}
      for _, p in ipairs(near) do
        if #sent == need then break end
        if reaches(player, unitAt(p[1][1]), s.tile) then
          sent[#sent + 1] = p[1]
          given[p[1][1]] = true
        end
      end
      if #sent > 0 then manEngine(s, sent) end
    end
  end
  local s = rest[1]
  if s then
    local free, sent = s.seats, {}
    for _, f in ipairs(s.crew) do
      if not given[f[1]] then free = free - 1 end
    end
    for _, f in ipairs(pool) do
      if not given[f[1]] and #sent < free and reaches(player, unitAt(f[1]), s.tile) then sent[#sent + 1] = f end
    end
    if #sent > 0 then manEngine(s, sent) end
  end
end

local lastSummary = {}    -- player -> the round summary last written to the log

local function onSiegeCommand()
  local player = rd32(G.data + 0x130)
  if player < 1 or player > 8 then return end
  local units = siegeUnits(player)
  if O.engineers then
    commandEngineers(player, units)
  end
  if O.shields then commandShields(player, units) end
  if O.towerOrders then commandTowers(player, units) end
  if O.log then
    local k = units.skipped
    local summary = string.format("player %d, AI state %d: %d shields, %d towers, %d attack engines, "
      .. "%d engineers in the round; left out: %d not from a tent, %d of the siege camp, %d in no troop, "
      .. "%d engines at home; shield places %s, backup troops %s", player,
      rd32(G.players + player * P.STRIDE + 0x2BA4), #units.shields, #units.towers, #units.engines,
      #units.engineers, k.notTent, k.camp, k.noTroop, k.homeEngines,
      tostring(units.placesFound or "-"), tostring(units.rangedFound or "-"))
    if summary ~= lastSummary[player] then
      lastSummary[player] = summary
      diag("%s", summary)
    end
  end
end

---------------------------------------------------------------------------------------
-- Enable
---------------------------------------------------------------------------------------

local bind = {}

function bind.readMap()
  if G.flags then return end
  local flags = rd32(scan(AOB_TILE_FLAGS, "the tile flags") + TILE_FLAGS_OPERAND)
  local tms = flags - MAP.FLAGS
  G.flags = flags
  G.wallOwner = tms + MAP.WALL_OWNER
  G.area = tms + MAP.AREA
  G.tileY = tms + MAP.Y_OF_TILE
  G.rows = tms + MAP.ROWS
  G.valid = tms + MAP.VALID
  G.buildingIds = tms + MAP.BUILDINGS
  G.unitIds = tms + MAP.UNITS
end

function bind.readTick()
  G.ticks = G.ticks or rd32(scan(AOB_TICKS, "the tick counter") + TICKS_OPERAND)
end

function bind.readCone()
  G.cone = G.cone or scan(AOB_CONE, "the siege engines' target search")
  return G.cone
end

function bind.readBuildings()
  if G.buildings then return end
  local cone = bind.readCone()
  G.buildingType = operand(cone, CONE_TYPE, "the building types")
  G.buildings = G.buildingType - B.TYPE
  G.buildingsState = G.buildings - B.STATE_OFFSET
end

function bind.readBuildingOwners()
  if G.buildingOwner then return end
  local owner = operand(G.cone, CONE_OWNER, "the building owners")
  if owner - G.buildingType ~= B.OWNER - B.TYPE then
    error("the building layout is not the one this module knows", 0)
  end
  G.buildingOwner = owner
end

function bind.readPlayers()
  if G.players then return end
  local site = scan(AOB_PLAYER_AIC, "the player AI identities")
  G.players = rd32(site + 8) - P.AI_TYPE
end

function bind.readUnits()
  if G.units then return end
  local mapper = scan(AOB_UNIT_TYPE, "the unit type array")
  local unitType = rd32(mapper + 3)
  if rd32(mapper + 14) - unitType ~= U.OWNER - U.TYPE then
    error("the unit layout could not be verified", 0)
  end
  G.units = unitType - U.TYPE
  G.unitsState = G.units - U.STATE_OFFSET
end

function bind.readCommand()
  G.command = G.command or scan(AOB_COMMAND, "the AI's siege engine orders")
  return G.command
end

function bind.readTroops()
  if G.maxUnits then return end
  local command = bind.readCommand()
  local players = operand(command, CMD_TRIBE_IDS, "the AI's troop list") - P.TRIBE_IDS
  if G.players and G.players ~= players then error("the player layout could not be verified", 0) end
  local first = operand(command, CMD_UNITS, "the unit array")
  local units = first - U.STRIDE - U.TYPE
  if G.units and G.units ~= units then error("the unit layout could not be verified", 0) end
  local maxUnits = (operand(command, CMD_LAST, "the unit array") - first) // U.STRIDE + 1
  G.tribeStride = operand(command, CMD_STRIDE, "the troop size")
  G.tribes = operand(command, CMD_TRIBES, "the troops")
  G.players, G.units, G.maxUnits = players, units, maxUnits
  G.unitsState = units - U.STATE_OFFSET
end

function bind.readTroopOrders(command)
  if G.leaderOffset then return end
  local leader = operand(command, CMD_LEADER, "the troop leader") - G.tribes
  if leader ~= T.LEADER then
    error("the troop layout is not the one this module knows", 0)
  end
  F.move = core.exposeCode(callTarget(command + CMD_MOVE[1], "the troop move order"), 7, 1)
  G.leaderOffset = leader
end

function bind.readDestination()
  if F.setDestination then return end
  G.catapultUpdate = scan(AOB_UPDATE_CATAPULT, "the catapult update")
  F.setDestination = core.exposeCode(callTarget(G.catapultUpdate + CATAPULT_SET_DESTINATION,
    "setDestinationForUnit"), 5, 1)
end

function bind.readData()
  if G.data then return end
  G.data = core.allocate(0x200, true)
  wr32(G.data + 0x78, 0x7FFFFFFF)
  wr32(G.data + 0x7C, 0x7FFFFFFF)
end

function bind.readFortifications()
  if G.fort then return end
  G.fort = core.allocate(512, true)
  for _, kind in ipairs(FORTIFICATIONS) do core.writeByte(G.fort + kind, 1) end
end

function bind.readTileAt()
  G.tileAt = G.tileAt or assemble(templates.tileAt, { VALID = G.valid, ROWS = G.rows })
end

function bind.readWalls()
  bind.readTileAt()
  local helpers = { TILEAT = G.tileAt, FLAGS = G.flags, BIDS = G.buildingIds, BTYPE = G.buildingType }
  G.wallAt = G.wallAt or assemble(templates.wallAt, helpers)
  G.clearAt = G.clearAt or assemble(templates.clearAt, helpers)
end

function bind.readTeams()
  G.teams = G.teams or rd32(scan(AOB_TEAMS, "the team table") + TEAMS_OPERAND)
end

-- Reach in tiles by unit type: G.range for every ranged unit, G.threatReach for the troops that
-- could hit a siege engine (0 for the others). Filled once every module is enabled, from
-- Rebalancer's applied ranges or else the game's range table.
function bind.readRanges()
  if G.range then return end
  local purpose = "the unit ranges"
  local ranges = operand(scan(AOB_XBOW_RANGE, purpose), XBOW_RANGE, purpose) - PROJECTILE[23] * 4
  G.range = core.allocate(UNIT_TYPES * 4, true)
  G.threatReach = core.allocate(UNIT_TYPES * 4, true)
  hooks.registerHookCallback("afterInit", function()
    local rebalancer = modules.rebalancer
    local applied = rebalancer and rebalancer.getUnitRanges and rebalancer:getUnitRanges()
    -- Custom Projectiles fires only within the range its projectile file sets, so keep within it
    local projectiles = modules["custom-projectiles"]
    local capped = projectiles and projectiles.getUnitRanges and projectiles:getUnitRanges() or {}
    for kind, projectile in pairs(PROJECTILE) do
      local reach = applied and applied[kind] or rd32(ranges + projectile * 4)
      local cap = tonumber(capped[kind])
      if cap and cap > 0 and cap < reach then reach = cap end
      wr32(G.range + kind * 4, reach)
    end
    for kind in pairs(RANGED_TROOPS) do wr32(G.threatReach + kind * 4, rd32(G.range + kind * 4)) end
    for _, kind in ipairs(MELEE_THREATS) do wr32(G.threatReach + kind * 4, MELEE_REACH) end
  end)
end

-- The values every script may use; assemble() passes each script only its own.
local function values(extra)
  local v = {
    D = G.data, FLAGS = G.flags, WOWNER = G.wallOwner, TILEY = G.tileY, ROWS = G.rows,
    VALID = G.valid, BIDS = G.buildingIds, UNITMAP = G.unitIds, AREA = G.area,
    BTYPE = G.buildingType, BOWNER = G.buildingOwner, HEALTH = G.health, TEAMS = G.teams,
    RANGE = G.range, TICKS = G.ticks, UNITS = G.units, US = G.unitsState, TRIBES = G.tribes,
    TSTRIDE = G.tribeStride, PLAYERS = G.players, MAXUNITS = G.maxUnits, LOGIC = G.logic,
    MAXTRIBES = MAX_TRIBES, TILES = TILES, TILEAT = G.tileAt, WALLAT = G.wallAt,
    CLEARAT = G.clearAt, FORT = G.fort, CIVILIAN = CIVILIAN_PENALTY, OTHER = OTHER_PENALTY,
    BSTATE = G.buildings and G.buildings + B.STATE,
  }
  for name, value in pairs(extra or {}) do v[name] = value end
  return v
end

-- Diagnostics: every target a catapult or trebuchet picks in the module's search, once per
-- engine and target tile (the asm checks that), with what stands on that tile.
local function logPick()
  local esi = rd32(G.data + 0x1F4)
  local index = (esi - G.unitsState) // U.STRIDE
  local unit = G.units + index * U.STRIDE
  local tile = rd32(G.data + 0x3C)
  local ex, ey = rd32(G.data + 0x20), rd32(G.data + 0x24)
  local tx, ty = rd32(G.data + 0x40), rd32(G.data + 0x44)
  local flags = rd32(G.flags + tile * 4)
  local what
  if flags & 0x100 ~= 0 then
    what = string.format("wall of player %d", (core.readByte(G.wallOwner + tile) & 7) + 1)
  else
    local id = core.readSmallInteger(G.buildingIds + tile * 2)
    if id > 0 then
      local b = G.buildings + id * B.STRIDE
      what = string.format("building %d (type %d) of player %d", id, core.readSmallInteger(b + B.TYPE),
        core.readSmallInteger(b + B.OWNER))
    else
      what = "no wall or building"
    end
  end
  local kind = core.readSmallInteger(unit + U.TYPE) == UT.TREBUCHET and "trebuchet" or "catapult"
  diag("%s %d of player %d at (%d,%d) aims at (%d,%d), %d tiles away: %s, tile flags 0x%X, "
    .. "target player %d", kind, index, rd32(G.data + 0x28), ex, ey, tx, ty,
    math.floor(math.sqrt((tx - ex) ^ 2 + (ty - ey) ^ 2) + 0.5), what, flags, rd32(G.data + 0x2C))
end

local function enableCatapults()
  bind.readMap()
  bind.readBuildings()
  bind.readBuildingOwners()
  G.health = operand(G.cone, CONE_HEALTH, "the damageable buildings")
  bind.readPlayers()
  bind.readUnits()
  bind.readCommand()
  if O.log then bind.readTroops() end
  bind.readTick()
  bind.readTeams()
  bind.readRanges()
  bind.readData()
  bind.readFortifications()
  local harass = scan(AOB_HARASS, "the siege engines' target choice")
  expectBytes(harass + HARASS_HOOK[1], HARASS_HOOK[2], "the siege engines' target choice")
  expectBytes(harass + HARASS_BUILDING[1], HARASS_BUILDING[2], "the siege engines' building target")
  -- the search found nothing: pop edi / mov [esi + 0x9D0], -50 / ... / ret 4 (no target)
  local miss = harass + 0x341
  expectBytes(miss, { 0x5F, 0xC7, 0x86, 0xD0, 0x09, 0x00, 0x00, 0xCE, 0xFF, 0xFF, 0xFF }, "the siege engines' target choice")
  local search = assemble(templates.catapultSearch, values())
  G.search = search
  G.live = assemble(templates.livePlayer, values({ PSTRIDE = P.STRIDE, PLORD = G.players + P.LORD,
    PLORDUID = G.players + P.LORD_UID, U_STATE = G.units + U.STATE, U_TYPE = G.units + U.TYPE,
    U_UID = G.units + U.UID, LORDTYPE = UT.LORD }))
  local hook = assemble(templates.catapultHook, values({
    SEARCH = search, LIVE = G.live, PICKLOG = luaFunction("the catapult target log", logPick),
    PSTRIDE = P.STRIDE, AITYPE = P.AI_TYPE,
    PICKS = O.log and G.maxUnits or 0, PICKED = O.log and core.allocate(G.maxUnits * 4, true) or G.data,
    ALG_TILE = operand(harass, HARASS_RESULT, "the search result"),
    ALG_X = operand(harass, HARASS_TARGET_X, "the search result"),
    ALG_Y = operand(harass, HARASS_TARGET_Y, "the search result"),
    SHOOT = harass + HARASS_SHOOT, AIM_BUILDING = harass + HARASS_BUILDING[1], MISS = miss,
    BUIDS = G.buildings + B.UID,
    MAPORIENT = operand(harass, HARASS_MAP_ORIENTATION, "the map orientation"),
    DIRSTATE = operand(G.command, CMD_DIRECTIONS, "the direction finder"),
    ORIENT = callTarget(G.command + CMD_ORIENT[1], "the direction finder"),
    ALG_ORIENT = operand(G.command, CMD_ORIENTATION, "the direction finder"),
    RESUME = harass + HARASS_HOOK[1] + HARASS_HOOK_SIZE,
  }))
  patch(harass + HARASS_HOOK[1], jumpCode(harass + HARASS_HOOK[1], hook, HARASS_HOOK_SIZE),
    HARASS_HOOK_SIZE)
end

-- Player siege engines by their troop's stance (see templates.humanSiege). The stance is the
-- word the game's stance setter writes into the troop (found through that setter).
bind.STANCE_SETTER = "8B 44 24 04 66 8B 54 24 08 69 C0 ? ? ? ? 66 89 94 08 ? ? ? ? C7 05"
bind.HUMAN_SIEGE = "8A 86 ? ? ? ? 3C 05 74 04 3C 16 75 ? 66 0F BE"   -- catapult, trebuchet
bind.HUMAN_BALLISTA = "66 81 BE ? ? ? ? ? ? 7E ? 0F B7 86 ? ? ? ? 66 3D 05 00 74 ? 66 3D 09 00"
bind.PENDING_ORDER = 0x3C5

-- The engines of each troop that are shooting, rebuilt at most every 10 ticks: troop -> list
-- of { x, y } target tiles.
bind.shooting, bind.shootingTick = {}, -1000

-- An idle player catapult or trebuchet that found nothing: if another engine of its troop is
-- shooting at something out of its reach, walk up until it is in reach.
function bind.moveUp()
  local unit = rd32(G.data + 0x13C)
  if unit <= 0 or unit >= G.maxUnits then return end
  local a = unitAt(unit)
  local tribe = s16(a + U.TRIBE)
  if tribe <= 0 then return end
  local now = rd32(G.ticks)
  if now - bind.shootingTick >= 10 or now < bind.shootingTick then
    bind.shooting, bind.shootingTick = {}, now
    for other = 1, G.maxUnits - 1 do
      local b = unitAt(other)
      local kind = u16(b + U.TYPE)
      if (kind == UT.CATAPULT or kind == UT.TREBUCHET) and u16(b + U.STATE) == 2 then
        local state = u16(b + U.ORDER_STATE)
        local tx, ty = s16(b + 0xBE) // 8, s16(b + 0xC0) // 8
        if (state == 2 or state == 8) and tx > 0 and ty > 0 then
          local troop = s16(b + U.TRIBE)
          local list = bind.shooting[troop] or {}
          list[#list + 1] = { tx, ty }
          bind.shooting[troop] = list
        end
      end
    end
  end
  local targets = bind.shooting[tribe]
  if not targets then return end
  local reach = rd32(G.range + u16(a + U.TYPE) * 4) - 2
  if reach <= 2 then return end
  local x, y = s16(a + U.X), s16(a + U.Y)
  local best, bx, by
  for _, t in ipairs(targets) do
    local d = (t[1] - x) ^ 2 + (t[2] - y) ^ 2
    if not best or d < best then best, bx, by = d, t[1], t[2] end
  end
  local distance = math.sqrt(best)
  if distance <= reach then return end
  local keep = (reach - 1) / distance
  local dx = math.floor(bx + (x - bx) * keep + 0.5)
  local dy = math.floor(by + (y - by) * keep + 0.5)
  if dx < 0 or dy < 0 or dx >= 400 or dy >= 400 then return end
  if F.setDestination(G.unitsState, unit, dx, dy, 0) ~= 0 then wr16(a + U.ORDER_STATE, 1) end
end

-- The building each player engine chose by itself (UID per unit), 0 = none.
function bind.autoTargets()
  bind.auto = bind.auto or core.allocate(4 * 10000, true)
  return bind.auto
end

function bind.enableStances(moveUp)
  bind.readUnits()
  bind.readTroops()
  bind.readTick()
  bind.readRanges()
  bind.readData()
  bind.readDestination()
  local setter = scan(bind.STANCE_SETTER, "the troop stance")
  if rd32(setter + 11) ~= G.tribeStride then error("the troop layout could not be verified", 0) end
  local stance = rd32(setter + 19)
  local harass = scan(AOB_HARASS, "the siege engines' target choice")
  -- a loaded map or save starts without the previous one's shooting engines
  local function forget() bind.shooting, bind.shootingTick = {}, -1000 end
  modules["map-extensions"]:registerSection("improved-siegeengines-stances", {
    initialize = forget,
    deserialize = forget,
    serialize = function() end,
  })
  local base = {
    UTRIBE = G.units + U.TRIBE, STANCE = stance, D = G.data, TICKS = G.ticks, US = G.unitsState,
    TRIBES = G.tribes, TSTRIDE = G.tribeStride,
  }
  local function with(extra)
    local v = {}
    for k, x in pairs(base) do v[k] = x end
    for k, x in pairs(extra) do v[k] = x end
    return v
  end
  -- both player branches first, so nothing is written unless both check out
  local sites, at = {}
  for _ = 1, 2 do
    local ok, found = pcall(core.scanForAOB, bind.HUMAN_SIEGE, at and at + 1)
    if not ok or not found then error("the catapult and trebuchet idle code: not found", 0) end
    at = found
    if rd32(at + 2) ~= G.units + bind.PENDING_ORDER then error("the unit layout could not be verified", 0) end
    -- the AI branch right before: jne <this site> / push ebx / mov ecx, US / call harass / test / je
    local ai
    for back = 0x30, 0x60 do
      local j = at - back
      if byte(j) == 0x75 and j + 2 + byte(j + 1) == at then ai = j + 2 break end
    end
    if not ai then error("the catapult and trebuchet AI branch: not found", 0) end
    expectBytes(ai, { 0x53, 0xB9 }, "the siege engines' AI branch")
    if rd32(ai + 2) ~= G.unitsState or callTarget(ai + 6, "the siege engines' AI branch") ~= harass then
      error("the siege engines' AI branch is not the code this module knows", 0)
    end
    expectBytes(ai + 11, { 0x85, 0xC0, 0x0F, 0x84 }, "the siege engines' AI branch")
    local push = at + 0xE + byte(at + 0xD)
    expectBytes(push, { 0x53, 0xB9 }, "the siege engines' unit search")
    local acquire = callTarget(push + 6, "the siege engines' unit search")
    local test = push + 11
    expectBytes(test, { 0x85, 0xC0 }, "the siege engines' unit search")
    local found, none
    if byte(test + 2) == 0x74 then
      found, none = test + 4, test + 4 + byte(test + 3)
    else
      expectBytes(test + 2, { 0x0F, 0x84 }, "the siege engines' unit search")
      found, none = test + 8, (test + 8 + rd32(test + 4)) & 0xFFFFFFFF
    end
    sites[#sites + 1] = { at = at, values = with({
      PENDING = G.units + bind.PENDING_ORDER, BACK = at + 6, HARASS = harass, ACQ = acquire,
      TARGETING = G.units + U.TARGETING, AUTO = bind.autoTargets(),
      FOUND = found, NOTARGET = none, AIFOUND = ai + 0x13,
      LUA = luaFunction("moving siege engines up to their troop's target", bind.moveUp),
    }) }
  end
  for _, site in ipairs(sites) do
    local stub = assemble(templates.humanSiege, site.values)
    patch(site.at, jumpCode(site.at, stub, 6), 6)
  end
  -- fire ballistas on aggressive: on their own, so a problem there leaves the catapults working
  -- (Rebalancer rewrites the compare's distance, so the instruction is copied as it is)
  local ok, problem = pcall(function()
    -- the same compare is in other units' code: the fire ballista's is the one 0xD7 bytes after a
    -- jne to it whose fall-through is `mov word [esi + targetingType], 3`
    local ballista, jne
    local from
    while not ballista do
      local found, at = pcall(core.scanForAOB, bind.HUMAN_BALLISTA, from)
      if not found or not at then error("the fire ballista's idle code: not found", 0) end
      local j = at - 0xD7
      if byte(j) == 0x0F and byte(j + 1) == 0x85 and (j + 6 + rd32(j + 2)) & 0xFFFFFFFF == at
        and byte(j + 6) == 0x66 and byte(j + 7) == 0xC7 and byte(j + 8) == 0x86
        and rd32(j + 9) == G.units + U.TARGETING and u16(j + 13) == 3 then
        ballista, jne = at, j
      end
      from = at + 1
    end
    if rd32(ballista + 3) ~= G.units + U.CLOSEST_ENEMY or rd32(ballista + 14) ~= G.units + U.TARGETING then
      error("the unit layout could not be verified", 0)
    end
    -- the AI's "enemy near enough to look" distance and the player's are made equal (Rebalancer
    -- sets the player's from fbal_range but the AI's from towerbal_range), so both search alike;
    -- both take the larger one, so AI fire ballistas still look for enemies they can reach
    local aiGate = jne + 6 + FB.FB_GATE
    expectBytes(aiGate - 7, FB.FB_ENEMY[2], "the AI fire ballista's enemy distance")
    if rd32(aiGate - 4) ~= G.units + U.CLOSEST_ENEMY then
      error("the AI fire ballista's enemy distance is not the code this module knows", 0)
    end
    local playerGate, gate = u16(ballista + 7), u16(aiGate)
    if playerGate == 0 or playerGate >= 0x8000 or gate == 0 or gate >= 0x8000 then
      error("the fire ballista's enemy distance is not the code this module knows", 0)
    end
    local original = {}
    for k = 0, 8 do original[#original + 1] = byte(ballista + k) end
    if gate > playerGate then
      original[8], original[9] = gate & 0xFF, (gate >> 8) & 0xFF   -- the player's compare, as copied
    elseif playerGate > gate then
      patch(aiGate, { playerGate & 0xFF, (playerGate >> 8) & 0xFF }, 2)
    end
    for k = 1, 9 do original[k] = string.format("0x%02X", original[k]) end
    local stub = assemble(templates.humanBallista:gsub("ORIGINAL", "db " .. table.concat(original, ",")),
      with({ AIBRANCH = jne + 6, BACK = ballista + 9, TARGETING = G.units + U.TARGETING }))
    patch(ballista, jumpCode(ballista, stub, 9), 9)
  end)
  if not ok then
    log(ERROR, "Fire ballistas on aggressive shooting buildings is off. " .. tostring(problem))
  end
  local mok, mproblem = pcall(bind.mangonelStance, with)
  if not mok then
    log(ERROR, MODULE_NAME .. ": mangonels keep shooting by themselves on stand ground: " .. tostring(mproblem))
  end
  G.mangonelStance = mok
  wr32(G.data + 0x150, moveUp and 1 or 0)
end

-- UpdateMangonel's player idle code: cmp word [esi + closestEnemyMicroDistance], <distance> (set by
-- Rebalancer) / jle <acquire> / movzx eax, word [esi + targetingType] / cmp ax, 5 / je / cmp ax, 9 /
-- je / pop edi (no target). The same code follows in another unit's update, so it is looked for
-- only within 0x400 bytes of UpdateMangonel, taken from the unit update table. The table is read
-- while the extensions load: other modules (Outpost Control) replace its siege entries on enable.
bind.MANGONEL_IDLE = "5B 83 C4 10 C3 66 81 BE ? ? ? ? ? ? 7E ? 0F B7 86 ? ? ? ? 66 3D 05 00 74 ? 66 3D 09 00 74 ? 5F C7 86"
bind.mangonelFound, bind.mangonelUpdate = pcall(function()
  return rd32(operand(scan(AOB_UPDATE_CALL, "where every unit's update function is called"),
    UPDATE_TABLE, "the unit update table") + UT.MANGONEL * 4)
end)

function bind.mangonelStance(with)
  if not bind.mangonelFound then error(bind.mangonelUpdate, 0) end
  local update = bind.mangonelUpdate
  local ok, found = pcall(core.scanForAOB, bind.MANGONEL_IDLE, update, update + 0x400)
  if not ok or not found or found == 0 then error("the mangonel's idle code: not found", 0) end
  local at = found + 5
  if rd32(at + 3) ~= G.units + U.CLOSEST_ENEMY or rd32(at + 0xE) ~= G.units + U.TARGETING then
    error("the unit layout could not be verified", 0)
  end
  local original = {}
  for k = 0, 8 do original[#original + 1] = string.format("0x%02X", byte(at + k)) end
  local stub = assemble(templates.mangonelStance:gsub("ORIGINAL", "db " .. table.concat(original, ",")),
    with({ TARGETING = G.units + U.TARGETING, ACQ = at + 0xB + byte(at + 0xA), CONT = at + 0xB,
      NONE = at + 0x1E }))
  patch(at, jumpCode(at, stub, 11), 11)
end

-- processDamageToBuilding(attacker, ...): a negative attacker (a thrown stone's owner) is checked
-- against the wall's team only when it is an AI (jne at +0x2F skips the check for humans), and
-- the first hit knocks 20 off an undamaged wall even when the hit does no damage (+0x142).
bind.BUILDING_DAMAGE = "83 EC 0C 53 55 56 8B 74 24 30 33 ED 33 D2 3B F5 57 8B F9"

function bind.enableSpareWalls()
  local f = scan(bind.BUILDING_DAMAGE, "the building damage")
  expectBytes(f + 0x21, { 0xF7, 0xDE, 0x83, 0x3C, 0xB5 }, "the attacker's team check")
  expectBytes(f + 0x2A, { 0xFF, 0x89, 0x74, 0x24, 0x34, 0x75, 0x09, 0xBA, 0x01, 0x00, 0x00, 0x00 },
    "the attacker's team check")
  expectBytes(f + 0x142, { 0x75, 0x39, 0xF7, 0x84, 0x9F }, "the first hit on a wall")
  expectBytes(f + 0x14C, { 0x00, 0x01, 0x00, 0x75, 0x2C }, "the first hit on a wall")
  expectBytes(f + 0x17D, { 0x3B, 0xF5, 0x0F, 0x8E }, "the wall damage")
  local original = {}
  for k = 0, 10 do original[#original + 1] = string.format("0x%02X", byte(f + 0x144 + k)) end
  local stub = assemble(templates.spareWalls:gsub("ORIGINAL", "db " .. table.concat(original, ",")),
    { RESUME = f + 0x14F, SKIP = f + 0x17D })
  patch(f + 0x2F, { 0x90, 0x90 }, 2)
  patch(f + 0x142, jumpCode(f + 0x142, stub, 13), 13)
end

-- The "man the engine" click (cursor mode 5): queue command 0x18 for the hovered engine, then
-- playWorkCommandSpeech. playUnitMoveSpeech takes the same arguments.
bind.MAN_CLICK = "8B 0D ? ? ? ? 8B 15 ? ? ? ? 51 6A 18 52 B9 ? ? ? ? E8 ? ? ? ? A1 ? ? ? ? 50 B9 ? ? ? ? E8 ? ? ? ? 8B 4C 24 2C"
bind.MOVE_SPEECH = "56 57 8B F9 6A 01 B9 ? ? ? ? E8 ? ? ? ? 8B 4C 24 0C 8B F0 8D 44 24 0C 50 51 8B CF E8 ? ? ? ? 8D 48 EA"

function bind.enableManSpeech()
  bind.readUnits()
  local click = scan(bind.MAN_CLICK, "the man-the-engine click")
  local at = click + 0x25
  local work = callTarget(at, "the work speech")
  local move = scan(bind.MOVE_SPEECH, "the move speech")
  if byte(click + 0x1A) ~= 0xA1 or rd32(click + 0x21) ~= rd32(click + 0x1B) then
    error("the man-the-engine click is not the code this module knows", 0)
  end
  local stub = assemble(templates.manSpeech, { ENGINE = rd32(click + 2), UNITS = G.units,
    MAXUNITS = G.maxUnits, TOWER = UT.TOWER, ENGINEER = UT.ENGINEER, WORK = work, MOVE = move })
  patch(at, { 0xE8, core.itob(core.getRelativeAddress(at, stub, -5)) }, 5)
end

-- giveTribeAnInstruction, engineers to a siege tent: the case (building type field at +3) and
-- where it ends: all engineers the tent needs sent (je at +5), or no troop member left (+0x1D).
bind.TENT_CASE = "66 83 BD ? ? ? ? 1C 75 12 66 C7 86 ? ? ? ? 09 00 66 89 BE ? ? ? ? EB 42 83 6C 24 10 01"
bind.TENT_END = "83 6C 24 3C 01 0F 84 ? ? ? ? 8B 54 24 18 0F BF 42 5C 39 44 24 10 0F 8C ? ? ? ? 5F 5E 5D B8 01 00 00 00 5B 83 C4 1C C2 14 00"
-- What is being placed (read by the build cursor), and the right click that clears it.
bind.PLACING = "8B 15 ? ? ? ? 81 C2 B4 FE FF FF 89 15"
bind.PLACING_CLEAR = "83 3D ? ? ? ? 6A 74 06 89 2D ? ? ? ? 89 2D ? ? ? ? 5E 5B 5F 5D C3"

function bind.enableTentEnd()
  bind.readUnits()
  local case = scan(bind.TENT_CASE, "the engineers' siege tent order")
  local done = scan(bind.TENT_END, "the engineers' siege tent order")
  if done - case ~= 0x53 then error("the engineers' siege tent order is not the code this module knows", 0) end
  local placing = rd32(scan(bind.PLACING, "the placement cursor") + 2)
  local clear = scan(bind.PLACING_CLEAR, "the right click")
  if rd32(clear + 2) ~= placing or rd32(clear + 11) ~= placing then
    error("the placement cursor could not be verified", 0)
  end
  local move = scan(OILAT.AOB_MOVE_COMMAND, "the move order")
  local check = assemble(templates.tentCheck, { OWNER = rd32(case + 3) + 4,
    CURPLAYER = operand(move, OILAT.MOVE_LOCAL_PLAYER, "the local player"), SUBTYPE = placing,
    MODE2 = rd32(clear + 17), UNITS = G.units, MAXUNITS = G.maxUnits, ENGINEER = UT.ENGINEER })
  local finished = (done + 11 + rd32(done + 7)) & 0xFFFFFFFF
  expectBytes(finished, { 0x5F, 0x5E, 0x5D, 0xB8, 0x01, 0x00, 0x00, 0x00, 0x5B }, "the siege tent order's end")
  local all = assemble(templates.tentAll, { CHECK = check, BACK = finished })
  local left = assemble(templates.tentLeft, { CHECK = check, BACK = done + 0x25 })
  patch(done + 5, { 0x0F, 0x84, core.itob(core.getRelativeAddress(done + 5, all, -6)) }, 6)
  patch(done + 0x1D, jumpCode(done + 0x1D, left, 8), 8)
end

local function enableStandingTargets()
  bind.readBuildings()
  local harass = scan(AOB_HARASS, "the siege engines' target choice")
  expectBytes(harass + HARASS_TARGET_CHECK[1], HARASS_TARGET_CHECK[2], "the siege engines' building target")
  if operand(harass, HARASS_BUILDING, "the building uid") - B.UID + B.STATE ~= G.buildings + B.STATE then
    error("the building layout is not the one this module knows", 0)
  end
  local site = harass + HARASS_TARGET_CHECK[1]
  local stub = assemble(templates.standingTarget, values({
    BACK = harass + HARASS_TARGET_BACK, LOST = harass + HARASS_TARGET_LOST,
  }))
  patch(site, jumpCode(site, stub, 8), 8)
end

-- setRandomShootLocation(unit, x, y, z): the random miss of a shot, ready at +0x286 just before
-- the height is clamped (cmp edi, 8 / jge +7). Found past its first five bytes, which Custom
-- Projectiles rewrites.
local AOB_SCATTER = "8B 54 24 0C 69 C0 90 04 00 00 53 55 56 8D 34 08"
local SCATTER_START = -5
local SCATTER_HOOK = { 0x286, { 0x83, 0xFF, 0x08, 0x7D, 0x07 } }
local SCATTER_TYPE = { 0x63, { 0x0F, 0xB7, 0x86, 0xA2, 0x06, 0x00, 0x00 } }

local function enableScatter()
  bind.readPlayers()
  local scatter = scan(AOB_SCATTER, "the siege engines' aim") + SCATTER_START
  expectBytes(scatter + SCATTER_HOOK[1], SCATTER_HOOK[2], "the siege engines' aim")
  expectBytes(scatter + SCATTER_TYPE[1], SCATTER_TYPE[2], "the siege engines' aim")
  local site = scatter + SCATTER_HOOK[1]
  local hundred = core.allocate(4, true)
  wr32(hundred, 100)
  local hook = assemble(templates.scatterHook, values({
    PSTRIDE = P.STRIDE, AITYPE = P.AI_TYPE, SCATTER = O.scatter, HUNDRED = hundred,
    LOW = site + 5, HIGH = site + 5 + 7,
  }))
  patch(site, jumpCode(site, hook, 5), 5)
end

local function enableTents()
  bind.readMap()
  bind.readTick()
  bind.readBuildings()
  bind.readBuildingOwners()
  bind.readTroops()
  bind.readTeams()
  bind.readRanges()
  bind.readData()
  bind.readFortifications()
  bind.readTileAt()
  local tents = scan(AOB_TENTS, "the AI's siege tent placement")
  local angle = callTarget(tents + TENTS_ANGLE_CALL, "the siege tent placement")
  local suitable = callTarget(tents + TENTS_SUIT_CALL, "the siege tent placement")
  expectBytes(angle, TENT_PROLOGUE, "the siege tent placement")
  expectBytes(suitable, TENT_PROLOGUE, "the siege tent placement")
  local find = callTarget(angle + ANGLE_FIND_CALL, "the tent spot search")
  expectBytes(find + SPOT_HOOK[1], SPOT_HOOK[2], "the tent spot search")
  local three = rd32(find + SPOT_THREE)
  local tribeId = operand(find, SPOT_TRIBE, "the tent spots")
  if three - tribeId ~= 8 then error("the tent spots are not laid out as this module knows", 0) end
  expectBytes(find + SPOT_FOUND[1], SPOT_FOUND[2], "the tent spot search")
  local location = scan(AOB_LOCATION, "the siege tent location search")
  expectBytes(location + LOCATION_HOOK[1], LOCATION_HOOK[2], "the siege tent location search")
  expectBytes(location + LOCATION_ADMIT[1], LOCATION_ADMIT[2], "the siege tent location search")
  local engineers = scan(AOB_ENGINEERS, "the siege engine types")

  local dist = core.allocate(400 * 400 * 2, true)
  local threats = core.allocate(12 * MAX_THREATS, true)

  local v = values({ TK = G.threatReach, DIST = dist, THREATS = threats,
    SEEDS = core.allocate(4 * 400 * 400, true), MAXTHREATS = MAX_THREATS, MARGIN = TENT_MARGIN,
    PSTRIDE = P.STRIDE, AITYPE = P.AI_TYPE,
    ENG_UT = operand(engineers, ENGINEERS_UNIT_TYPES, "the siege engine types"),
    ENG_BT = operand(engineers, ENGINEERS_TENT_TYPES, "the siege tent types"),
    THREE = three, TID = tribeId, FOUND = find + SPOT_FOUND[1], CONTINUE = find + SPOT_FOUND[1] + 6,
    ATTACKED_PID = operand(location, LOCATION_ATTACKED, "the AI's distance layer"),
    LAYER = operand(location, LOCATION_LAYER, "the AI's distance layer"),
    RESUME = location + LOCATION_HOOK[1] + LOCATION_HOOK_SIZE })
  v.THREATLIST = assemble(templates.threats, v)
  v.DISTMAP = assemble(templates.distanceMap, v)
  v.CASTLESEEDS = assemble(templates.castleSeeds, v)
  v.PREPARE = assemble(templates.prepareTent, v)
  v.FOOTPRINT = assemble(templates.footprint, v)
  v.SAFE = assemble(templates.safe, v)
  v.SPACING = assemble(templates.spacing, v)

  local spot = assemble(templates.tentSpot, v)
  local inLocation = assemble(templates.tentLocation, v)
  local admitJump = location + LOCATION_ADMIT_JUMP
  local admitted = assemble(templates.tentAdmitted, values({ SPACING = v.SPACING,
    ADMITTED = admitJump + 6 + rd32(admitJump + 2), REJECTED = admitJump + 6 }))
  local function wrapper(at, args)
    local orig = assemble(templates.tentOrig, { RESUME = at + #TENT_PROLOGUE })
    return assemble(templates.tentWrapper, values({ PREPARE = v.PREPARE, ORIG = orig, ARGS = args }))
  end
  local angleWrapper = wrapper(angle, 2)
  local suitableWrapper = wrapper(suitable, 4)

  patch(find + SPOT_HOOK[1], jumpCode(find + SPOT_HOOK[1], spot, SPOT_HOOK_SIZE), SPOT_HOOK_SIZE)
  patch(location + LOCATION_HOOK[1],
    jumpCode(location + LOCATION_HOOK[1], inLocation, LOCATION_HOOK_SIZE), LOCATION_HOOK_SIZE)
  patch(admitJump, { 0x0F, 0x8C, core.itob(core.getRelativeAddress(admitJump, admitted, -6)) }, 6)
  patch(angle, jumpCode(angle, angleWrapper, 5), 5)
  patch(suitable, jumpCode(suitable, suitableWrapper, 5), 5)

  -- A loaded map or save is a new timeline: the threat list and the castle are read again at
  -- its first tent search, as in a fresh process.
  local function forget()
    wr32(G.data + 0x78, 0x7FFFFFFF)
    wr32(G.data + 0x7C, 0x7FFFFFFF)
  end
  modules["map-extensions"]:registerSection("improved-siegeengines-tents", {
    initialize = forget,
    deserialize = forget,
    serialize = function() end,
  })
end

-- Killing pits under a docking siege tower: removed before the tower is placed, and the tower loses
-- pit_damage percent of its full health for each (it keeps at least 1).
function bind.enablePits(damage)
  -- UpdateSiegeTower, a tower that has stopped at its wall: it leaves its troop, then
  -- placeBuilding(x - 1, y - 1, docked tower). The game's dock rule lets killing pits stay on that
  -- 3x3, and the docked tower overwrites their tiles: the pits and the tower turn into broken ground.
  -- The module removes them first, at the two reads of the tower's x and y.
  local AOB_DOCK_PLACE = "66 89 99 ? ? ? ? EB 19 0F BF 86 ? ? ? ? 50 52 B9 ? ? ? ? E8 ? ? ? ? 8B 3D ? ? ? ? "
    .. "69 FF 90 04 00 00 0F BF 8F ? ? ? ? 0F BF 97 ? ? ? ? 6A 0F 6A 03 6A 5E"
  local DOCK_PLACE_Y = { 0x28, { 0x0F, 0xBF, 0x8F } }   -- movsx ecx, word [edi + unit y]
  local DOCK_PLACE_X = { 0x2F, { 0x0F, 0xBF, 0x97 } }   -- movsx edx, word [edi + unit x]
  local DOCK_PLACE_SIZE = 14
  -- Placing a keep: every building left on its footprint is destroyed, then deleteBuilding(id) takes
  -- it off the map at once (its tiles, links and the path layer). The module calls that for each pit.
  local AOB_DELETE_BUILDING = "66 83 3E 03 75 ? 57 B9 ? ? ? ? E8 ? ? ? ? 81 C6 2C 03 00 00"
  local DELETE_STATE = { 0x06, { 0x57, 0xB9 } }          -- mov ecx, BuildingsState
  local DELETE_CALL = 0x0C                              -- call deleteBuilding
  local KILLING_PIT = 0x43
  bind.readMap()
  bind.readBuildings()
  bind.readUnits()
  bind.readTileAt()
  local site = scan(AOB_DOCK_PLACE, "where a siege tower docks on the map")
  if operand(site, DOCK_PLACE_X, "the siege tower's position") ~= G.units + U.X
    or operand(site, DOCK_PLACE_Y, "the siege tower's position") ~= G.units + U.Y then
    error("the unit layout could not be verified", 0)
  end
  local keep = scan(AOB_DELETE_BUILDING, "the game's building removal")
  if operand(keep, DELETE_STATE, "the game's building removal") ~= G.buildingsState then
    error("the building layout could not be verified", 0)
  end
  local delete = callTarget(keep + DELETE_CALL, "the game's building removal")
  local at = site + DOCK_PLACE_Y[1]
  local code = assemble(templates.dockPits, { UNITS = G.units, TILEAT = G.tileAt, BIDS = G.buildingIds,
    BTYPE = G.buildingType, BSTATE = G.buildingType - B.TYPE + B.STATE,
    BRUBBLE = G.buildingType - B.TYPE + B.RUBBLE, BS = G.buildingsState, DELETE = delete,
    PIT = KILLING_PIT, DAMAGE = damage, RESUME = at + DOCK_PLACE_SIZE })
  patch(at, jumpCode(at, code, DOCK_PLACE_SIZE), DOCK_PLACE_SIZE)
end

local function freeTileSearch()
  return scan(AOB_FREE_TILE, "where a siege tower docks") + FREE_TILE_START
end

local function enableDocking()
  bind.readMap()
  bind.readBuildings()
  bind.readUnits()
  bind.readPlayers()
  bind.readData()
  bind.readWalls()
  local search = freeTileSearch()
  local ok = pcall(expectBytes, search, FREE_TILE_PROLOGUE, "where a siege tower docks")
  if not ok then
    error("another module already changes where siege towers dock (Smarter Walls before "
      .. "1.0.16 did; update it)", 0)
  end
  local pf = operand(search, FREE_TILE_PF, "the path finder")
  local navigate = callTarget(search + FREE_TILE_NAVIGATE[1], "the area test")
  local diagonals = core.allocate(32, true)
  for i, d in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }) do
    wr32(diagonals + 8 * (i - 1), d[1])
    wr32(diagonals + 8 * (i - 1) + 4, d[2])
  end
  local game = assemble(templates.freeTileGame, { RESUME = search + FREE_TILE_SIZE })
  local diagonal = assemble(templates.diagonalDock, values({ DIAGS = diagonals, PF = pf, NAV = navigate }))
  local free = assemble(templates.freeTile, values({ GAME = game, DIAGONAL = diagonal,
    PSTRIDE = P.STRIDE, AITYPE = P.AI_TYPE }))
  patch(search, jumpCode(search, free, FREE_TILE_SIZE), FREE_TILE_SIZE)
  G.freeTile = free
end

-- Walking AI catapults, trebuchets and fire ballistas: the module's stub goes into the unit update
-- table for these types and chains on to whatever the table held.
local WALK_EVERY = 15                        -- every 16 ticks, staggered by unit

-- The idle AI fire ballista's own target rules and next steps, as the walking check takes them. The
-- gate and the radius stay addresses in the game's code, read when used.
local function fireBallistaRules()
  local purpose = "the fire ballista's target choice"
  local at = scan(FB.AOB_FIRE_BALLISTA, purpose)
  local function field(site)
    local address = operand(at, site, purpose)
    if address < G.units or address >= G.units + U.STRIDE then
      error("the unit layout could not be verified", 0)
    end
    return address
  end
  local targeting = field(FB.FB_TARGETING)
  if targeting ~= G.units + U.TARGETING or field(FB.FB_ENEMY) ~= G.units + U.CLOSEST_ENEMY
    or field(FB.FB_BUILDING_TARGET) ~= targeting or field(FB.FB_TARGET) ~= G.units + U.TARGET
    or operand(at, FB.FB_BUILDING_UID, purpose) ~= G.buildings + B.UID
    or operand(at, FB.FB_UNITS_STATE, purpose) ~= G.unitsState
    or operand(at, FB.FB_BUILDINGS_STATE, purpose) ~= G.buildingsState then
    error("the unit layout could not be verified", 0)
  end
  expectBytes(at + FB.FB_RADIUS[1], FB.FB_RADIUS[2], purpose)
  expectBytes(at + FB.FB_AIMING[1], FB.FB_AIMING[2], purpose)
  return { BALLISTA = UT.FIRE_BALLISTA, U_TARGETING = targeting,
    U_ENEMY = G.units + U.CLOSEST_ENEMY, U_TARGET = G.units + U.TARGET,
    U_BUID = field(FB.FB_TARGET_UID), U_SHOT = field(FB.FB_SHOT),
    MANNED = field(FB.FB_CREW), MANNEDBY = byte(at + FB.FB_CREW[1] + 7),
    SEARCHING = u16(at + FB.FB_SEARCH), GATEAT = at + FB.FB_GATE,
    RADIUSAT = at + FB.FB_RADIUS[1] + 1, BUILDINGTARGET = u16(at + FB.FB_BUILDING_TARGET[1] + 7),
    AIMING = u16(at + FB.FB_AIMING[1] + 3), BS = G.buildingsState,
    BPOSX = G.buildings + B.X, BPOSY = G.buildings + B.Y, BSIZE = G.buildings + B.SIZE,
    BUIDS = G.buildings + B.UID,
    ACQUIRE = callTarget(at + FB.FB_ACQUIRE, "acquireShootTarget"),
    FINDBUILDING = callTarget(at + FB.FB_FIND_BUILDING, "aiFindBuildingToAttack"),
    HARASS = callTarget(at + FB.FB_HARASS, "harassBuildingsWithSiegeAI") }
end

-- Returns whether fire ballistas are checked as well.
local function enableWalking()
  bind.readTick()
  local call = scan(AOB_UPDATE_CALL, "where every unit's update function is called")
  local tableAt = operand(call, UPDATE_TABLE, "the unit update table")
  expectBytes(call + UPDATE_CURRENT_AT, UPDATE_CURRENT_BYTE, "the current unit")
  local current = rd32(call + UPDATE_CURRENT_AT + 1)
  local stop = scan(AOB_STOP_WALKING, "the game's stop walking")
  local originals = core.allocate(UNIT_TYPES * 4, true)
  for kind = 0, UNIT_TYPES - 1 do wr32(originals + kind * 4, rd32(tableAt + kind * 4)) end
  local walk = {
    CURRENT = current, EVERY = WALK_EVERY, ORIGINALS = originals, STOP = stop, SEARCH = G.search, LIVE = G.live,
    U_OWNER = G.units + U.OWNER, U_ORDER = G.units + U.ORDER_STATE, U_TYPE = G.units + U.TYPE,
    U_X = G.units + U.X, U_Y = G.units + U.Y, U_TARGETP = G.units + U.SIEGE_TARGET,
    U_COOLDOWN = G.units + U.COOLDOWN, AITYPE = G.players + P.AI_TYPE, PSTRIDE = P.STRIDE,
    FIRST = UT.CATAPULT, LAST = UT.TREBUCHET }
  local ballistas = try("fire ballistas shooting on the way", function()
    for name, value in pairs(fireBallistaRules()) do walk[name] = value end
  end)
  local check = assemble(templates.walkCheck, values(walk))
  for _, kind in ipairs({ UT.CATAPULT, UT.TREBUCHET, ballistas and UT.FIRE_BALLISTA or nil }) do
    patch(tableAt + kind * 4, core.itob(check), 4)
  end
  return ballistas
end

local function enableOil()
  bind.readMap()
  bind.readTick()
  bind.readBuildings()
  bind.readUnits()
  bind.readTileAt()
  if O.oilImpact > 0 then
    bind.readTroops()
    bind.readTeams()
  end
  local engineer = scan(AOB_UPDATE_ENGINEER, "the engineer update")
  local pour = engineer + OILAT.ENGINEER_POUR[1]
  local deposit = operand(engineer, OILAT.ENGINEER_POUR, "the engineers' oil pots")
  if deposit ~= G.units + U.DEPOSIT then error("the engineers' oil pots are not where expected", 0) end
  expectBytes(engineer + OILAT.ENGINEER_EPILOGUE[1], OILAT.ENGINEER_EPILOGUE[2], "the end of the engineer update")
  local auto = scan(OILAT.AOB_AUTO_OIL, "the engineers' automatic oil")
  local targeting = operand(auto, OILAT.AUTO_OIL_TAKE, "the engineers' automatic oil")
  if targeting ~= G.units + U.TARGETING then error("the automatic oil target is not where expected", 0) end
  expectBytes(auto + OILAT.AUTO_OIL_FAIL[1], OILAT.AUTO_OIL_FAIL[2], "the engineers' automatic oil")
  local pot = scan(OILAT.AOB_OIL_POT, "the oil pot")
  local fire = callTarget(pot + OILAT.OIL_POT_FIRE, "the oil pot's fire")
  expectBytes(fire + OILAT.FIRE_AT[1], OILAT.FIRE_AT[2], "the fire function")
  local move = scan(OILAT.AOB_MOVE_COMMAND, "the move order")
  local flammable = callTarget(G.cone + OILAT.CONE_FLAMMABLE,
    "the flammability test")
  local damage = scan(OILAT.AOB_BUILDING_DAMAGE, "the building damage")

  -- Custom Projectiles owns the entity update entry and chains this module's code there.
  local projectiles = modules["custom-projectiles"]
  local owner = projectiles and projectiles.hookEntityUpdate
  local entities, game
  if not owner then
    entities = scan(OILAT.AOB_ENTITIES, "the entity update") - OILAT.ENTITIES_PROLOGUE_SIZE
    expectBytes(entities, OILAT.ENTITIES_PROLOGUE[2], "the entity update entry (already changed or unsupported)")
    game = assemble(templates.oilGame, { RESUME = entities + OILAT.ENTITIES_PROLOGUE_SIZE })
  end
  G.oil = core.allocate(0x100, true)
  wr32(G.oil + 0x00, O.oilAim and 1 or 0)
  wr32(G.oil + 0x04, O.oilSpread and 1 or 0)
  wr32(G.oil + 0x08, O.oilAmount)
  wr32(G.oil + 0x0C, O.oilDamage and 1 or 0)
  local dirs = core.allocate(32, true)
  for i, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
    wr32(dirs + 8 * (i - 1), d[1])
    wr32(dirs + 8 * (i - 1) + 4, d[2])
  end
  local tms = G.flags - MAP.FLAGS
  -- how strong each oil fire burns, picked at random: mostly 3 (the tall pitch flame)
  local mix = core.allocate(8, true)
  for i, strength in ipairs({ 2, 3, 3, 3, 3, 4, 4, 5 }) do core.writeByte(mix + i - 1, strength) end
  local v = values({ OIL = G.oil, DIRS = dirs, HEIGHT = tms + MAP.HEIGHT, TMS = tms,
    QUEUE = core.allocate(16 * 256, true), BLIST = core.allocate(16 * 32, true),
    BDEPTH = core.allocate(4 * 32, true), STAMP = core.allocate(4 * TILES, true),
    QFLAG = core.allocate(256, true), AIMS = core.allocate(16 * 32, true), MIX = mix, PEND = core.allocate(32 * OILAT.OIL_EVENTS, true),
    PENDMAX = OILAT.OIL_EVENTS, STEP = OILAT.OIL_STEP, TICKS = G.ticks,
    REACH = OILAT.OIL_REACH, SEEDGAP = OILAT.OIL_SEED_GAP, SEED = OILAT.OIL_SEED,
    SFXSTATE = operand(pot, OILAT.OIL_POT_SOUND, "the pot's sound"),
    POURSOUND = callTarget(pot + OILAT.OIL_POT_SOUND_CALL, "the pot's sound"), FIREPARAM = operand(fire, OILAT.FIRE_STRENGTH, "the fire strength"),
    FLAMMABLE = flammable, BSTATE = G.buildingsState,
    BMAXHP = G.buildings + B.MAX_HEALTH, DAMAGE = damage, FIRE = fire, FIRE_AT = fire + OILAT.FIRE_AT[1],
    CURPLAYER = operand(move, OILAT.MOVE_LOCAL_PLAYER, "the local player"),
    SFX = operand(move, OILAT.MOVE_SFX, "the sound system"),
    SPEECH = callTarget(move + OILAT.MOVE_SPEECH, "the unit speech"),
    DEPOSIT = deposit, TARGETING = targeting, UNITTILE = G.units + U.TILE,
    EPILOGUE = engineer + OILAT.ENGINEER_EPILOGUE[1], FAIL = auto + OILAT.AUTO_OIL_FAIL[1] })
  v.POURABLE = assemble(templates.pourable, v)
  v.RINGSTEP = assemble(templates.ringStep, v)
  v.IGNITE = assemble(templates.ignite, v)
  v.OILFIRE = assemble(templates.oilFire, v)
  v.ENQUEUE = assemble(templates.oilEnqueue, v)
  v.OILAIM = assemble(templates.oilAim, v)
  local spread = assemble(templates.oilSpread, v)
  v.RESUME = pour + OILAT.ENGINEER_POUR_SIZE
  local throw = assemble(templates.oilThrow, v)
  v.RESUME = auto + OILAT.AUTO_OIL_TAKE[1] + OILAT.AUTO_OIL_TAKE_SIZE
  local take = assemble(templates.oilAuto, v)

  local function tick(original)
    v.GAME = original
    return assemble(templates.oilTick, v)
  end
  if owner then
    projectiles:hookEntityUpdate(tick)
  else
    patch(entities, jumpCode(entities, tick(game), OILAT.ENTITIES_PROLOGUE_SIZE), OILAT.ENTITIES_PROLOGUE_SIZE)
  end
  patch(pour, jumpCode(pour, throw, OILAT.ENGINEER_POUR_SIZE), OILAT.ENGINEER_POUR_SIZE)
  patch(auto + OILAT.AUTO_OIL_TAKE[1], jumpCode(auto + OILAT.AUTO_OIL_TAKE[1], take, OILAT.AUTO_OIL_TAKE_SIZE),
    OILAT.AUTO_OIL_TAKE_SIZE)
  -- the units where the pot breaks are burnt for oil.impact % of their health first
  if O.oilImpact > 0 then
    v.SPREAD, v.PCT = spread, O.oilImpact
    spread = assemble(templates.oilImpact, v)
  end
  patch(pot + OILAT.OIL_POT_FIRE, { 0xE8, core.itob(core.getRelativeAddress(pot + OILAT.OIL_POT_FIRE, spread, -5)) }, 5)
end

local function enableCommands()
  bind.readTroops()
  bind.readBuildings()
  bind.readMap()
  bind.readData()
  local command = G.command
  expectBytes(command + CMD_EPILOGUE[1], CMD_EPILOGUE[2], "the end of the AI's siege orders")
  local turn, clear
  if O.engineers then
    O.engineers = try("engineers into their siege tents", function()
      turn = scan(CREWING.AOB_ATTACK_TURN, "the AI's attack turn") + CREWING.TURN_CALL
      clear = callTarget(turn, "the AI's attack turn")
      bind.readDestination()
      if operand(G.catapultUpdate, CATAPULT_LEAVE_TRIBE, "removeUnitFromTribe") ~= G.tribes then
        error("removeUnitFromTribe is not the code this module knows", 0)
      end
      F.leaveTribe = core.exposeCode(callTarget(G.catapultUpdate + CATAPULT_LEAVE_TRIBE[1] + 5,
        "removeUnitFromTribe"), 3, 1)
      local order = scan(AOB_INSTRUCTION, "the troop order code")
      F.entrance = core.exposeCode(callTarget(order + INSTRUCTION_ENTRANCE, "the entrance test"), 5, 1)
      F.deselect = core.exposeCode(callTarget(order + INSTRUCTION_DESELECT, "deselectUnit"), 2, 1)
      F.unselect = core.exposeCode(callTarget(order + INSTRUCTION_UNSELECT, "the selection"), 4, 1)
      F.instruct = core.exposeCode(order, 6, 1)
      F.seats = core.exposeCode(callTarget(order + CREWING.INSTRUCTION_SEATS, "the free engine seats"), 2, 1)
      local crew = scan(CREWING.AOB_ENGINEER_CREW, "the idle engineer crew")
      F.createTribe = core.exposeCode(callTarget(crew + CREWING.CREW_CREATE, "createTribeForPlayer"), 2, 1)
      F.addToTribe = core.exposeCode(callTarget(crew + CREWING.CREW_ADD, "addUnitToTribe"), 3, 1)
      local engineer = scan(AOB_UPDATE_ENGINEER, "the engineer update")
      F.required = core.exposeCode(callTarget(engineer + ENGINEER_REQUIRED, "the engineer count"), 2, 1)
      local search = freeTileSearch()
      G.pathFinder = operand(search, FREE_TILE_PF, "the path finder")
      F.navigate = core.exposeCode(callTarget(search + FREE_TILE_NAVIGATE[1], "the area test"), 5, 1)
    end)
  end
  local turns = { { turn, clear, 3 } }
  if O.engineers and O.homeCrews then
    O.homeCrews = try("defensive engine crews", function()
      local home = scan(CREWING.AOB_HOME_TURN, "the AI's turn") + CREWING.HOME_CALL
      local create = callTarget(home, "the AI's turn")
      G.recruit = operand(create, CREWING.RECRUIT, "the AI's request for an engineer") - G.players
      if G.recruit <= 0 or G.recruit >= P.STRIDE then
        error("the AI's request for an engineer is not where this module knows it", 0)
      end
      turns[2] = { home, create, 4 }
    end)
  end

  if O.towerOrders then
    O.towerOrders = try("siege tower orders", function()
      expectBytes(command + CMD_TOWER[1], CMD_TOWER[2], "the AI's siege tower orders")
      bind.readTroopOrders(command)
      bind.readDestination()
      F.assign = core.exposeCode(callTarget(command + CMD_ASSIGN[1], "the troop target order"), 3, 1)
      G.wide = operand(command, CMD_WIDE, "the AI's tower walls")
      bind.readWalls()
      bind.readTeams()
      -- the tower's free-spot search: the module's own when docking is on
      local free = G.freeTile or freeTileSearch()
      local find = assemble(templates.towerFind, values({ FREETILE = free, MAXTESTS = TOWER_TESTS }))
      F.towerFind = core.exposeCode(find, 3, 0)
    end)
  end
  if O.shields then
    O.shields = try("siege shield orders", function()
      expectBytes(command + CMD_SHIELD[1], CMD_SHIELD[2], "the AI's shield orders")
      bind.readTroopOrders(command)
      G.followOffset = operand(command, CMD_FOLLOW, "the shield link") - G.tribes
      G.followUidOffset = operand(command, CMD_FOLLOW_UID, "the shield link") - G.tribes
      G.backlinkOffset = operand(command, CMD_BACKLINK, "the shield link") - G.tribes
      bind.readTeams()
    end)
  end
  if not (O.engineers or O.towerOrders or O.shields) then return end
  G.list = core.allocate(4 * 1024, true)
  G.tlist = core.allocate(4 * 256, true)
  local collect = assemble(templates.collect, values({ LIST = G.list, SHIELDS = O.shields and 1 or 0,
    TOWERS = O.towerOrders and 1 or 0, ENGINEERS = O.engineers and 1 or 0 }))
  local collectTents = assemble(templates.collectTents, values({ TLIST = G.tlist,
    BUILDINGS = G.buildings }))
  if O.engineers then
    for _, at in ipairs(turns) do
      local home = at[3] == 4
      local crew = assemble(templates.aiTurn, { D = G.data, ORIGINAL = at[2], WANT = at[3], COLLECT = collect,
        LUA = luaFunction(home and "the defensive engine crews" or "the siege engine crews", function()
          local player = rd32(G.data + 0x130)
          if player >= 1 and player <= 8 then crewEngines(player, siegeUnits(player), home) end
        end), PLAYERS = G.players,
        PSTRIDE = P.STRIDE, AITYPE = P.AI_TYPE, LOGIC = G.logic, CREWS = home and G.homeCrews or nil })
      patch(at[1], { 0xE8, core.itob(core.getRelativeAddress(at[1], crew, -5)) }, 5)
    end
  end
  local lua = luaFunction("the shield, siege tower and engineer orders", onSiegeCommand)
  local logic = { PLAYERS = G.players, PSTRIDE = P.STRIDE, AITYPE = P.AI_TYPE, LOGIC = G.logic,
    NEXT = command + CMD_NEXT }
  local tail = assemble(templates.commandEnd, { D = G.data, LUA = lua, COLLECT = collect,
    COLLECT_TENTS = collectTents, TLIST = G.tlist, PLAYERS = G.players, PSTRIDE = P.STRIDE,
    AITYPE = P.AI_TYPE, LOGIC = G.logic })
  if O.towerOrders then
    logic.BACK = command + CMD_TOWER[1] + 7
    local branch = assemble(templates.commandBranch, logic)
    patch(command + CMD_TOWER[1], jumpCode(command + CMD_TOWER[1], branch, 7), 7)
  end
  if O.shields then
    logic.BACK, logic.SHIELD = command + CMD_SHIELD[1] + 6, 1
    local branch = assemble(templates.commandBranch, logic)
    patch(command + CMD_SHIELD[1], jumpCode(command + CMD_SHIELD[1], branch, 6), 6)
  end
  patch(command + CMD_EPILOGUE[1], jumpCode(command + CMD_EPILOGUE[1], tail, CMD_EPILOGUE_SIZE),
    CMD_EPILOGUE_SIZE)
end

local crewPolicy

-- The AIC fields: ImprovedSiegeEngines_AILogic false keeps that AI on the game's own siege logic,
-- ImprovedSiegeEngines_DefensiveCrews false on the game's own crews for its engines at home; true
-- (the default) gives it this module's AI parts as the options set them. Each field has a byte
-- per AI type in G (1 = this module's, 0 for no AI), which the hooks read by the owner's AI type;
-- the AIC Loader writes it when AI files are applied or reset.
function bind.readAIFields()
  local AIC_FIELDS = { { "ImprovedSiegeEngines_AILogic", "logic" },
    { "ImprovedSiegeEngines_DefensiveCrews", "homeCrews" } }
  for _, f in ipairs(AIC_FIELDS) do
    G[f[2]] = core.allocate(17, true)
    for ai = 1, 16 do core.writeByte(G[f[2]] + ai, 1) end
  end
  local loader = modules.aicloader
  if not loader then return end
  try("the AIC field support", function()
    for _, f in ipairs(AIC_FIELDS) do
      loader:registerAdditionalAICValue(MODULE_NAME, f[1], function(ai, value)
        assert(value == nil, f[1] .. " is set through an AIC update")
        return byte(G[f[2]] + ai) ~= 0
      end, function(ai) core.writeByte(G[f[2]] + ai, 1) end)
    end
    local ok, message = pcall(loader.registerAICUpdateProvider, loader, MODULE_NAME, {
      handles = function(_, spec, resetting)
        if resetting then return false end
        for _, f in ipairs(AIC_FIELDS) do
          if spec[f[1]] ~= nil then return true end
        end
        return false
      end,
      prepare = function(ai, spec)
        local writes = {}
        for _, f in ipairs(AIC_FIELDS) do
          local value = spec[f[1]]
          if value ~= nil then
            if type(value) ~= "boolean" then error(f[1] .. " must be true or false.", 0) end
            writes[#writes + 1] = { G[f[2]] + ai, byte(G[f[2]] + ai), value and 1 or 0 }
          end
        end
        return { commit = function() for _, w in ipairs(writes) do core.writeByte(w[1], w[3]) end end,
          rollback = function() for _, w in ipairs(writes) do core.writeByte(w[1], w[2]) end end }
      end,
    })
    if not ok then
      for _, f in ipairs(AIC_FIELDS) do loader:unregisterAdditionalAICValue(MODULE_NAME, f[1]) end
      error(message, 0)
    end
  end)
end

local function riderInterface(name, fallback)
  return function(_, ...)
    local riders = package.loaded["riders"]
    if riders and riders[name] then return riders[name](...) end
    return fallback
  end
end

return {
  registerTowerCrewPolicy = function(_, policy)
    assert(type(policy) == "function" and crewPolicy == nil, "Expected one tower crew policy")
    crewPolicy = policy
    local riders = package.loaded["riders"]
    if riders and riders.enableCrewPolicy then riders.enableCrewPolicy() end
  end,
  isClimbingReady = riderInterface("isClimbingReady", false),
  getFreeSeats = riderInterface("getFreeSeats", 0),
  boardUnit = riderInterface("boardUnit", false),

  enable = function(self, config)
    if config ~= nil and type(config) ~= "table" then
      log(ERROR, "Improved Siegeengines settings must be a table.")
    end
    config = type(config) == "table" and config or {}
    for group in pairs(DEFAULTS) do
      if config[group] ~= nil and type(config[group]) ~= "table" then
        log(ERROR, "Improved Siegeengines: " .. group .. " settings must be a table.")
      end
    end
    bind.readAIFields()
    local lift = number(config, "towers", "passenger_lift", -40, 80)
    local slow = setting(config, "towers", "passenger_slow")
    O.catapults = setting(config, "catapults", "enabled")
    O.onTheWay = O.catapults and setting(config, "catapults", "on_the_way")
    O.otherEnemies = O.catapults and setting(config, "catapults", "other_enemies")
    O.standing = setting(config, "catapults", "drop_destroyed")
    O.stances = setting(config, "catapults", "stances")
    O.moveUp = O.stances and setting(config, "catapults", "move_up")
    O.scatter = number(config, "catapults", "scatter", 0, 100)
    O.freeSpots = setting(config, "tents", "free")
    O.tentRange = setting(config, "tents", "range")
    O.variation = number(config, "tents", "variation", 0, 30)
    O.dock = setting(config, "towers", "dock")
    O.towerOrders = setting(config, "towers", "orders")
    O.towerCrew = setting(config, "towers", "crew")
    O.pits = setting(config, "towers", "pits")
    O.pitDamage = number(config, "towers", "pit_damage", 0, 100)
    O.passengers = setting(config, "towers", "passengers")
    O.aiPassengers = setting(config, "towers", "ai_passengers")
    O.shields = setting(config, "shields", "enabled")
    O.engineers = setting(config, "tents", "engineers")
    O.homeCrews = O.engineers and setting(config, "tents", "defensive_crews")
    O.log = setting(config, "diagnostics", "log")
    O.oilAim = setting(config, "oil", "aim")
    O.oilSpread = setting(config, "oil", "spread")
    O.oilAmount = number(config, "oil", "amount", 5, 200)
    O.oilDamage = setting(config, "oil", "damage")
    O.oilImpact = number(config, "oil", "impact", 0, 100)
    O.spareWalls = setting(config, "catapults", "spare_friendly_walls")
    O.tentEnd = setting(config, "tents", "end_placement")
    O.seats = number(config, "towers", "passenger_seats", 1, 9)
    O.deselectBoarding = setting(config, "towers", "deselect_boarding")
    O.boardingSpeech = setting(config, "towers", "boarding_speech")
    local siege = O.catapults or O.freeSpots or O.tentRange or O.dock or O.towerCrew or O.towerOrders or O.shields
      or O.pits or O.engineers or O.standing or O.scatter < 100 or O.oilAim or O.oilSpread
      or O.oilImpact > 0 or O.stances or O.spareWalls or O.tentEnd
    if not (siege or O.passengers or O.aiPassengers) then
      return
    end

    local state = {}
    -- the target search serves the AI option and the player engines' stances
    local search = (O.catapults or O.stances) and try("catapults and trebuchets choosing targets", enableCatapults)
    state.catapults = O.catapults and search
    state.walking = O.onTheWay and state.catapults and try("catapults and trebuchets shooting on the way",
      function() state.ballistas = enableWalking() end)
    state.scatter = O.scatter < 100 and try("catapult and trebuchet scatter", enableScatter)
    state.standing = O.standing and try("siege engines dropping destroyed targets", enableStandingTargets)
    state.stances = O.stances and try("player siege engines following their stance", function()
      if not search then error("the siege engines' target search is off", 0) end
      bind.enableStances(O.moveUp)
    end)
    state.spareWalls = O.spareWalls and try("friendly walls spared by thrown stones", bind.enableSpareWalls)
    state.tentEnd = O.tentEnd and try("siege engine placement ending with the engineers", bind.enableTentEnd)
    state.tents = (O.freeSpots or O.tentRange) and try("siege tent placement", enableTents)
    state.dock = O.dock and try("siege tower docking", enableDocking)
    state.pits = O.pits and try("killing pits under docking siege towers",
      function() bind.enablePits(O.pitDamage) end)
    O.towerCrew = O.towerCrew and try("siege towers waiting for their crew", function()
      bind.readUnits()
      local crew = scan(CREWING.AOB_TOWER_CREW, "the siege tower's crew")
      if operand(crew, CREWING.TOWER_CREW, "the siege tower's crew") ~= G.units + U.CREW then
        error("the unit layout could not be verified", 0)
      end
      G.towerCrewNeeded = u16(crew + CREWING.TOWER_CREW_NEEDED)
      local dispatch = scan(CREWING.AOB_TOWER_MOVE, "the siege tower's move")
      local size = CREWING.TOWER_MOVE_SIZE
      local move = (dispatch + 10 + rd32(dispatch + 6)) & 0xFFFFFFFF
      if (dispatch + size + rd32(dispatch + size - 4)) & 0xFFFFFFFF ~= move then
        error("the siege tower's move is not the code this module knows", 0)
      end
      local gate = assemble(templates.towerCrew, { CREW = G.units + U.CREW, NEEDED = G.towerCrewNeeded,
        CREWTEST = crew, MOVE = move, NEXT = dispatch + size })
      patch(dispatch, jumpCode(dispatch, gate, size), size)
    end)
    state.oil = (O.oilAim or O.oilSpread or O.oilImpact > 0) and try("Oil engineer customization", enableOil)
    state.commands = (O.towerOrders or O.shields or O.engineers)
      and try("shield, siege tower and engineer orders", enableCommands)
    if G.data then
      wr32(G.data + 0x00, state.catapults and 1 or 0)
      wr32(G.data + 0x04, (state.tents and O.freeSpots) and 1 or 0)
      wr32(G.data + 0x08, (state.tents and O.tentRange) and 1 or 0)
      wr32(G.data + 0x0C, O.variation)
      wr32(G.data + 0x10, state.dock and 1 or 0)
      wr32(G.data + 0x1F0, (O.log and state.catapults) and 1 or 0)
      wr32(G.data + 0x1F8, O.otherEnemies and 1 or 0)
    end
    state.riders = (O.passengers or O.aiPassengers) and try("siege tower passengers", function()
      bind.readMap()
      bind.readTick()
      bind.readBuildings()
      bind.readTroops()
      bind.readTileAt()
      require("riders").enable({ G = G, rd32 = rd32, wr32 = wr32, scan = scan, expectBytes = expectBytes,
        operand = operand, callTarget = callTarget, assemble = assemble, patch = patch,
        jumpCode = jumpCode, luaFunction = luaFunction,
        crewPolicy = function(tower)
          return crewPolicy and crewPolicy(tower)
        end, hasCrewPolicy = crewPolicy ~= nil,
        player = O.passengers, ai = O.aiPassengers, maxTribes = MAX_TRIBES,
        seats = O.seats, deselectSent = O.deselectBoarding,
        lift = lift, slow = slow, fallDamage = number(config, "towers", "fall_damage", 0, 100),
        barDrop = number(config, "towers", "health_bar_drop", 0, 100), crewNeeded = O.towerCrew and G.towerCrewNeeded or 0,
        playerStride = P.STRIDE, aiType = G.players + P.AI_TYPE,
        aob = { updateCall = AOB_UPDATE_CALL, updateTable = UPDATE_TABLE, currentAt = UPDATE_CURRENT_AT,
          instruction = AOB_INSTRUCTION, moveCommand = OILAT.AOB_MOVE_COMMAND,
          localPlayer = OILAT.MOVE_LOCAL_PLAYER } })
    end)

    state.speech = state.riders and O.passengers and O.boardingSpeech
      and try("soldiers' own answer when sent onto a siege tower", bind.enableManSpeech)
    if not state.commands then O.shields, O.towerOrders, O.engineers = false, false, false end
    state.towers = state.commands and O.towerOrders
    state.engineers = state.commands and O.engineers

    local function word(on, ready) return not on and "off" or ready and "on" or "unavailable" end
    log(INFO, string.format("%s: killing pits under docking siege towers removed %s (%d%% tower health each)",
      MODULE_NAME, word(O.pits, state.pits), O.pitDamage))
    log(INFO, string.format("%s: siege tower passengers: player %s, AI %s, %d seats, deselected when sent %s, "
      .. "own answer %s", MODULE_NAME, word(O.passengers, state.riders), word(O.aiPassengers, state.riders), O.seats,
      word(O.passengers and O.deselectBoarding, state.riders), word(O.passengers and O.boardingSpeech, state.speech)))
    log(INFO, string.format("%s: friendly walls spared %s, mangonels hold on stand ground %s, "
      .. "placement ends with the engineers %s", MODULE_NAME, word(O.spareWalls, state.spareWalls),
      word(O.stances, state.stances and G.mangonelStance), word(O.tentEnd, state.tentEnd)))
    log(INFO, string.format("%s: player siege engines by stance %s, moving up to the troop's target %s",
      MODULE_NAME, word(O.stances, state.stances), word(O.moveUp, state.stances)))
    log(INFO, string.format("%s: oil aim %s, oil spread %s (%d tiles, building damage %s)", MODULE_NAME,
      word(O.oilAim, state.oil), word(O.oilSpread, state.oil), O.oilAmount, O.oilDamage and "on" or "off"))
    log(INFO, string.format("%s: catapults %s, shooting on the way %s (fire ballistas %s), other enemies %s, "
      .. "scatter %s, destroyed targets dropped %s, "
      .. "tent spots %s, tents by range %s "
      .. "(up to %d tiles short), engineers into tents %s, defensive crews %s, tower docking %s, tower crew %s, "
      .. "tower orders %s, shields %s",
      MODULE_NAME, word(O.catapults, state.catapults), word(O.onTheWay, state.walking),
      word(O.onTheWay, state.ballistas),
      O.otherEnemies and "on" or "off",
      O.scatter >= 100 and "the game's own" or (state.scatter and (O.scatter .. "%") or "unavailable"),
      word(O.standing, state.standing),
      word(O.freeSpots, state.tents),
      word(O.tentRange, state.tents), O.variation,
      word(setting(config, "tents", "engineers"), state.engineers),
      word(setting(config, "tents", "engineers") and setting(config, "tents", "defensive_crews"),
        state.engineers and O.homeCrews), word(O.dock, state.dock),
      word(setting(config, "towers", "crew"), O.towerCrew),
      word(setting(config, "towers", "orders"), state.towers), word(setting(config, "shields", "enabled"),
        O.shields and state.commands)))
  end,

  disable = function(self, config)
    if G.data ~= nil then
      for offset = 0x00, 0x10, 4 do wr32(G.data + offset, 0) end
      wr32(G.data + 0x1F0, 0)
    end
    O.shields, O.towerOrders, O.engineers = false, false, false
    if package.loaded["riders"] then require("riders").disable() end
    if G.oil ~= nil then
      for offset = 0x00, 0x0C, 4 do wr32(G.oil + offset, 0) end
    end
    for index = #patched, 1, -1 do
      core.writeCodeBytes(patched[index].address, patched[index].bytes)
    end
    patched = {}
  end,

  -- address of a dword per unit: the UID of the building a player engine chose by itself
  getAutoTargets = function(self) return bind.autoTargets() end,

}, { public = { "getAutoTargets", "isClimbingReady", "getFreeSeats", "boardUnit", "registerTowerCrewPolicy" } }
