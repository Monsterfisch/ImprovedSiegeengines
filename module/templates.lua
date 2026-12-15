--[[
  Improved Siegeengines - the injected code.

  Every script is FASM. Upper-case names are constants init.lua passes in (only the ones a
  script uses are passed - FASM gets a fixed 64 KB). D is the module's data block:

    config (written by init.lua)
      0x00 catapults on    0x04 tent spots freed    0x08 tents by range
      0x0C variation in tiles    0x10 tower docking on
    catapult search
      0x20 x  0x24 y  0x28 owner  0x2C target player  0x30 reach  0x34 reach^2
      0x38 best score  0x3C best tile  0x40 best x  0x44 best y  0x48 own team  0x4C row
      0x50 distance^2  0x54 civilian penalty  0x14 the row's half width
      0x58 the engine (UnitsState relative) whose walking search left its target here, at tick 0x5C
    tents
      0x60 band on  0x64 band low  0x68 band high  0x6C tribe owner  0x74 distance map player
      0x78 tick its castle was last compared  0x70 castle cells in SEEDS  0x7C threat list tick
      0x80 threat list owner  0x84 threats
      0x88 saved ecx  0x8C/0x90 narrow band  0x94/0x98 wide band  0x9C castle found
      0x144 no free tile between tents  0x148 safe sites only  0x14C a siege engine's tent
    docking
      0xA0 unit  0xA4 best dock  0xA8 best distance  0xAC/0xB0 wall x/y  0xB4/0xB8 unit x/y
      0xBC owner  0xC0 unit's area  0xC8 centre tile  0xCC/0xD0 centre x/y
      0xD4/0xD8 wall x/y (along)  0xDC wall owner  0xE0 neighbour
    tower search
      0x100 unit  0x104/0x108 x/y  0x10C target player  0x110 radius  0x114 tests
      0x118 owner  0x11C team  0x120 wall  0xFC dock found
    player engines (stances)
      0x18 the engine (UnitsState relative) the stance code asks a building search for, at tick 0x1C
      0x13C the engine that found nothing (move up toward its group's target)
      0x150 moving up on
    lua
      0x130 player  0x134 shields or towers to order  0x138 engineers to send
    diagnostics
      0x1F0 log the catapults' targets    0x1F4 the engine that just chose one (UnitsState relative)
      0x1F8 other enemies than the besieged player may be shot (ranked after his)
]]

local templates = {}

---------------------------------------------------------------------------------------
-- Map helpers (eax = x, edx = y). They only touch eax and edx.
---------------------------------------------------------------------------------------

-- tileAt: eax = the tile at (x, y), or -1 off the map. Keeps ecx.
-- wallAt: eax = the tile if it carries a wall (not a stockpile), else -1.
-- clearAt: eax = 1 when a siege tower may stand there (no wall, nothing blocking, no building
--          but a siege tent).
templates.tileAt = [[
  cmp eax, 400
  jae .bad
  cmp edx, 400
  jae .bad
  push ecx
  mov ecx, edx
  imul ecx, ecx, 400
  add ecx, eax
  cmp byte [VALID + ecx], 0
  pop ecx
  je .bad
  lea edx, [edx + edx*2]
  add eax, [ROWS + edx*4]
  ret
.bad:
  or eax, -1
  ret
]]

-- A siege tower about to be placed on the map (edi = its unit offset): every killing pit on its 3x3
-- goes through the game's deleteBuilding, then the tower loses DAMAGE percent of its full health per
-- pit, keeping at least 1. Then the two reads it replaced.
templates.dockPits = [[
  pushad
  xor ebp, ebp
  push -1
.row:
  push -1
.column:
  movsx eax, word [UNITS + 0xC4 + edi]
  add eax, [esp]
  movsx edx, word [UNITS + 0xC6 + edi]
  add edx, [esp + 4]
  call TILEAT
  test eax, eax
  jl .next
  movsx eax, word [BIDS + eax*2]
  test eax, eax
  jle .next
  imul ecx, eax, 0x32C
  cmp word [BTYPE + ecx], PIT
  jne .next
  mov word [BSTATE + ecx], 3
  mov word [BRUBBLE + ecx], 0
  push eax
  mov ecx, BS
  call DELETE
  inc ebp
.next:
  inc dword [esp]
  cmp dword [esp], 1
  jle .column
  add esp, 4
  inc dword [esp]
  cmp dword [esp], 1
  jle .row
  add esp, 4
  test ebp, ebp
  jz .done
  mov eax, [UNITS + 0x3CC + edi]
  imul eax, ebp
  imul eax, eax, DAMAGE
  mov ecx, 100
  cdq
  idiv ecx
  mov edx, [UNITS + 0x3C8 + edi]
  sub edx, eax
  cmp edx, 1
  jge .store
  mov edx, 1
.store:
  mov [UNITS + 0x3C8 + edi], edx
.done:
  popad
  movsx ecx, word [UNITS + 0xC6 + edi]
  movsx edx, word [UNITS + 0xC4 + edi]
  jmp RESUME
]]

templates.wallAt = [[
  call TILEAT
  test eax, eax
  jl .no
  mov edx, [FLAGS + eax*4]
  test edx, 0x100
  jz .no
  test edx, 2
  jnz .no
  ret
.no:
  or eax, -1
  ret
]]

templates.clearAt = [[
  call TILEAT
  test eax, eax
  jl .no
  mov edx, [FLAGS + eax*4]
  test edx, 0x100
  jnz .no
  test edx, 0x4A5014B1
  jnz .no
  movsx edx, word [BIDS + eax*2]
  test edx, edx
  jz .yes
  imul edx, edx, 0x32C
  cmp word [BTYPE + edx], 0x43
  jne .no
.yes:
  mov eax, 1
  ret
.no:
  xor eax, eax
  ret
]]

---------------------------------------------------------------------------------------
-- 1. Catapults and trebuchets
---------------------------------------------------------------------------------------

-- harassBuildingsWithSiegeAI, where the game is about to start its own direction-by-direction
-- search: esi = the unit (UnitsState relative), ebp = its owner, ecx = the projectile kind
-- (2 catapult, 3 trebuchet; the unit type is ecx + 37). A target found here is shot the game's
-- own way, with the engine turned to face it first, as the game's own search does when it finds
-- one: a wall tile through the tile shot (SHOOT), a building through the function's own
-- building-target aim (AIM_BUILDING: the building's centre at its base height, as for an
-- attack-building order), with the building's id and uid at +0x94A/+0x9B4 and the tile kept at
-- +0x9D0 as the tile shot keeps it; the targeting type stays the game's, so the next shot searches
-- again. An engine the walking check stopped this tick takes the target that check found.
-- An AI without this module's AI logic (LOGIC by AI type) keeps the game's search.
-- With the log on, an engine's pick goes to lua (PICKLOG) only when its target tile changed
-- (PICKED: the last tile per unit, PICKS units).
-- A player engine the stance code marked (D + 0x18) uses only this module's search, whether the AI
-- option is on or not; finding nothing returns no target as the game's search does, without its
-- failure count (16 misses put an AI engine into relocation).
templates.catapultHook = [[
  cmp esi, [D + 0x18]
  jne .ai
  pushad
  mov eax, [TICKS]
  cmp eax, [D + 0x1C]
  jne .stale
  mov dword [D + 0x18], 0
  mov dword [D + 0x58], 0
  mov [D + 0x28], ebp
  mov eax, [RANGE + ecx*4 + 37*4]
  sub eax, 2
  jle .miss
  mov [D + 0x30], eax
  movsx eax, word [esi + 0x6D8]
  mov [D + 0x20], eax
  movsx eax, word [esi + 0x6DA]
  mov [D + 0x24], eax
  mov dword [D + 0x2C], 0
  call SEARCH
  test eax, eax
  jz .miss
  jmp .found
.miss:
  popad
  jmp MISS
.stale:
  popad
.ai:
  cmp dword [D + 0x00], 0
  je .vanilla
  cmp ecx, 2
  je .go
  cmp ecx, 3
  jne .vanilla
.go:
  pushad
.logic:
  imul eax, ebp, PSTRIDE
  mov eax, [PLAYERS + eax + AITYPE]
  cmp byte [LOGIC + eax], 0
  je .none
  cmp esi, [D + 0x58]
  jne .search
  mov eax, [TICKS]
  cmp eax, [D + 0x5C]
  jne .search
  mov dword [D + 0x58], 0
  jmp .found
.search:
  mov dword [D + 0x58], 0
  mov [D + 0x28], ebp
  mov eax, [RANGE + ecx*4 + 37*4]
  sub eax, 2
  jle .none
  mov [D + 0x30], eax
  movsx eax, word [esi + 0x6D8]
  mov [D + 0x20], eax
  movsx eax, word [esi + 0x6DA]
  mov [D + 0x24], eax
  movsx eax, word [esi + 0xA46]
  call LIVE
  mov [D + 0x2C], eax
  call SEARCH
  test eax, eax
  jz .none
.found:
  cmp dword [D + 0x1F0], 0
  je .noLog
  mov eax, esi
  sub eax, US
  xor edx, edx
  mov ecx, 0x490
  div ecx
  cmp eax, PICKS
  jae .log
  mov edx, [D + 0x3C]
  cmp [PICKED + eax*4], edx
  je .noLog
  mov [PICKED + eax*4], edx
.log:
  mov [D + 0x1F4], esi
  call PICKLOG
.noLog:
  mov eax, [D + 0x40]
  mov [ALG_X], eax
  mov eax, [D + 0x44]
  mov [ALG_Y], eax
  mov eax, [D + 0x3C]
  mov [ALG_TILE], eax
  push dword [D + 0x44]
  push dword [D + 0x40]
  push dword [D + 0x24]
  push dword [D + 0x20]
  mov ecx, DIRSTATE
  call ORIENT
  movzx eax, word [ALG_ORIENT]
  and eax, 7
  mov [esi + 0x8C8], ax
  sub eax, [MAPORIENT]
  and eax, 7
  mov [esi + 0x668], ax
  mov byte [esi + 0xA23], 0
  mov word [esi + 0x958], 0
  mov ecx, [D + 0x3C]
  test dword [FLAGS + ecx*4], 0x100
  jnz .tile
  movsx eax, word [BIDS + ecx*2]
  test eax, eax
  jle .tile
  mov [esi + 0x94A], ax
  imul eax, eax, 0x32C
  mov eax, [BUIDS + eax]
  mov [esi + 0x9B4], eax
  mov [esi + 0x9D0], ecx
  popad
  jmp AIM_BUILDING
.tile:
  popad
  jmp SHOOT
.none:
  popad
.vanilla:
  mov ebx, 0x15
  jmp RESUME
]]

-- harassBuildingsWithSiegeAI, an engine with a building target (targetingType 9: a fire
-- ballista's burnable building, or an attack-building order): the game only checks that the
-- building's uid still matches, and a destroyed building keeps its uid until the slot is reused,
-- so the engine shoots the empty spot for ever and never moves. Also require the building to be
-- standing (logicalState 2); else the game's own "target lost" (targetingType 3, search again).
-- ecx = building * 0x32C, esi = the unit (UnitsState relative), edx = the building's uid.
templates.standingTarget = [[
  cmp edx, [esi + 0x9B4]
  jne .lost
  cmp word [ecx + BSTATE], 2
  jne .lost
  jmp BACK
.lost:
  jmp LOST
]]

-- setRandomShootLocation, where the random miss is ready (ecx along the engine's facing, esi
-- across it, edi the height) and about to be clamped: for the catapults and trebuchets of an AI
-- with this module's AI logic (LOGIC by AI type, 0 for no AI) it is scaled to SCATTER percent,
-- and a catapult's miss - the game's runs 12 tiles short to 4 long - is first centred on the
-- target. [esp + 0x10] is the unit (UnitsState relative).
templates.scatterHook = [[
  push eax
  push edx
  mov eax, [esp + 0x18]
  movsx edx, word [eax + 0x6AA]
  cmp edx, 1
  jl .done
  cmp edx, 8
  jg .done
  imul edx, edx, PSTRIDE
  mov edx, [PLAYERS + edx + AITYPE]
  cmp byte [LOGIC + edx], 0
  je .done
  movzx eax, word [eax + 0x6A2]
  cmp eax, 0x27
  je .catapult
  cmp eax, 0x28
  jne .done
  jmp .scale
.catapult:
  add ecx, 0x20
.scale:
  mov eax, ecx
  imul eax, eax, SCATTER
  cdq
  idiv dword [HUNDRED]
  mov ecx, eax
  mov eax, esi
  imul eax, eax, SCATTER
  cdq
  idiv dword [HUNDRED]
  mov esi, eax
.done:
  pop edx
  pop eax
  cmp edi, 8
  jge .high
  jmp LOW
.high:
  jmp HIGH
]]

-- The nearest enemy wall, tower or gatehouse within reach of (x, y) (keep doors never, they
-- cannot be destroyed); a civilian
-- building only when none of those is in reach (CIVILIAN is added to its distance). eax = 1 found.
-- eax = the engine's siege target player -> eax = that player while his lord lives, else 0, which
-- makes the target search take any enemy: the next opponent once the first is beaten. Keeps
-- every other register.
templates.livePlayer = [[
  cmp eax, 1
  jl .none
  cmp eax, 8
  jg .none
  push edx
  push ecx
  mov edx, eax
  imul edx, edx, PSTRIDE
  mov ecx, [PLORD + edx]
  test ecx, ecx
  jle .dead
  imul ecx, ecx, 0x490
  cmp word [U_STATE + ecx], 2
  jne .dead
  cmp word [U_TYPE + ecx], LORDTYPE
  jne .dead
  mov ecx, [U_UID + ecx]
  cmp ecx, [PLORDUID + edx]
  jne .dead
  pop ecx
  pop edx
  ret
.dead:
  pop ecx
  pop edx
.none:
  xor eax, eax
  ret
]]

-- In the unit update table for catapults, trebuchets and fire ballistas (cdecl, no arguments; the
-- unit is the current unit). Every 16 ticks an engine of an AI with this module's AI logic
-- (LOGIC by AI type) that walks (state 1 or 0x65) or creeps
-- forward in the AI's siege steps (9) looks for a target from where it stands, once; with one it
-- stops walking and takes the target the way the game's idle code would. Then whatever update
-- function the table held runs.
-- Catapults and trebuchets run the module's target search and go idle (state 0, no wait); in the
-- same unit update the idle code calls harassBuildingsWithSiegeAI, whose hooked start takes the
-- target left in D (0x58/0x5C) instead of searching again. Every call clears that mark first, so
-- it lasts only for the update of the unit that left it.
-- A fire ballista (only when ACQUIRE is passed) with its crew runs the checks of the game's idle
-- AI fire ballista, with the gate (GATEAT) and radius (RADIUSAT) read from that code as it is now:
-- with its closest enemy within the gate, acquireShootTarget for an enemy unit in range
-- (targetingType SEARCHING, put back when it finds none), which aims the ballista; else
-- aiFindBuildingToAttack for a burnable enemy building within the radius, taken only when it
-- stands and its centre is within the firing range, the aim state's own test. With one, the
-- update the table held runs at once with the ballista idle and one tick of wait left, so the idle
-- code does its own resets, ends the wait and returns, as it does on the tick it aims. Then the
-- idle code's next step: the aim state (AIMING) for a unit; for a building the building target
-- (BUILDINGTARGET) and harassBuildingsWithSiegeAI, then the aim state. The aiming begins with the
-- next update, as after the idle code.
templates.walkCheck = [[
  mov dword [D + 0x58], 0
  cmp dword [D + 0x00], 0
  je .go
  mov eax, [CURRENT]
  mov edx, [TICKS]
  add edx, eax
  test edx, EVERY
  jnz .go
  imul ecx, eax, 0x490
  movzx edx, word [U_ORDER + ecx]
  cmp edx, 1
  je .walking
  cmp edx, 0x65
  je .walking
  cmp edx, 9
  jne .go
.walking:
  movsx edx, word [U_OWNER + ecx]
  cmp edx, 1
  jl .go
  cmp edx, 8
  jg .go
  imul edx, edx, PSTRIDE
  mov edx, [AITYPE + edx]
  cmp byte [LOGIC + edx], 0
  je .go
  movsx edx, word [U_TYPE + ecx]
  pushad
if defined ACQUIRE
  cmp edx, BALLISTA
  je .ballista
end if
  cmp edx, FIRST
  jl .none
  cmp edx, LAST
  jg .none
  mov eax, [RANGE + edx*4]
  sub eax, 2
  jle .none
  mov [D + 0x30], eax
  movsx eax, word [U_OWNER + ecx]
  mov [D + 0x28], eax
  movsx eax, word [U_X + ecx]
  mov [D + 0x20], eax
  movsx eax, word [U_Y + ecx]
  mov [D + 0x24], eax
  movsx eax, word [U_TARGETP + ecx]
  call LIVE
  mov [D + 0x2C], eax
  mov dword [D + 0x58], 0
  call SEARCH
  test eax, eax
  jz .none
  call .halt
  add eax, US
  mov [D + 0x58], eax
  mov eax, [TICKS]
  mov [D + 0x5C], eax
.none:
  popad
.go:
  mov eax, [CURRENT]
  imul eax, eax, 0x490
  movsx eax, word [U_TYPE + eax]
  jmp dword [ORIGINALS + eax*4]

; stops the current unit and leaves it idle with no wait: eax = unit * 0x490
.halt:
  push dword [CURRENT]
  mov ecx, US
  call STOP
  mov eax, [CURRENT]
  imul eax, eax, 0x490
  mov word [U_ORDER + eax], 0
  mov dword [U_COOLDOWN + eax], 0
  ret

if defined ACQUIRE
.ballista:
  mov esi, ecx
  cmp word [MANNED + esi], MANNEDBY
  jne .none
  movsx eax, word [U_ENEMY + esi]
  movsx edx, word [GATEAT]
  cmp eax, edx
  jg .building
  movzx ebx, word [U_TARGETING + esi]
  mov word [U_TARGETING + esi], SEARCHING
  push dword [CURRENT]
  mov ecx, US
  call ACQUIRE
  test eax, eax
  jnz .aimUnit
  mov [U_TARGETING + esi], bx
.building:
  movsx eax, byte [RADIUSAT]
  push eax
  movsx eax, word [U_Y + esi]
  push eax
  movsx eax, word [U_X + esi]
  push eax
  movsx eax, word [U_OWNER + esi]
  push eax
  mov ecx, BS
  call FINDBUILDING
  test eax, eax
  jz .none
  mov edi, eax
  imul ebx, eax, 0x32C
  cmp word [BSTATE + ebx], 2
  jne .none
  mov ecx, [BSIZE + ebx]
  sar ecx, 1
  movsx eax, word [BPOSX + ebx]
  add eax, ecx
  movsx edx, word [U_X + esi]
  sub eax, edx
  imul eax, eax
  movsx edx, word [BPOSY + ebx]
  add edx, ecx
  movsx ecx, word [U_Y + esi]
  sub edx, ecx
  imul edx, edx
  add eax, edx
  mov ecx, [RANGE + BALLISTA*4]
  imul ecx, ecx
  cmp eax, ecx
  jg .none
  call .idleOnce
  mov word [U_TARGETING + eax], BUILDINGTARGET
  mov [U_TARGET + eax], di
  mov ecx, [BUIDS + ebx]
  mov [U_BUID + eax], ecx
  mov word [U_SHOT + eax], 0xFFFF
  push dword [CURRENT]
  mov ecx, US
  call HARASS
  test eax, eax
  jz .done
  mov eax, [CURRENT]
  imul eax, eax, 0x490
  mov word [U_ORDER + eax], AIMING
  jmp .done
.aimUnit:
  call .idleOnce
  mov word [U_ORDER + eax], AIMING
.done:
  popad
  ret

; the update the table held, once, with the unit idle and one tick of wait left: eax = unit * 0x490
.idleOnce:
  call .halt
  mov dword [U_COOLDOWN + eax], 0xFFFFFFFF
  movsx eax, word [U_TYPE + eax]
  call dword [ORIGINALS + eax*4]
  mov eax, [CURRENT]
  imul eax, eax, 0x490
  ret
end if
]]

templates.catapultSearch = [[
  push ebx
  push esi
  push edi
  push ebp
  mov eax, [D + 0x28]
  mov eax, [TEAMS + eax*4]
  mov [D + 0x48], eax
  mov eax, [D + 0x30]
  imul eax, eax
  mov [D + 0x34], eax
  mov dword [D + 0x38], 0x7FFFFFFF
  mov dword [D + 0x3C], 0
  mov dword [D + 0x14], 0
  mov ebp, [D + 0x30]
  neg ebp
.row:
  cmp ebp, [D + 0x30]
  jg .done
  mov eax, [D + 0x24]
  add eax, ebp
  cmp eax, 400
  jae .nextRow
  mov [D + 0x4C], eax
  ; a row no nearer than the best target so far has nothing better, nor have the rows after it
  ; once past the engine's own
  mov eax, ebp
  imul eax, eax
  cmp eax, [D + 0x38]
  jl .inRow
  test ebp, ebp
  jg .done
  jmp .nextRow
.inRow:
  ; the row's half width: the largest dx with dx^2 + dy^2 <= reach^2
  mov edx, [D + 0x34]
  sub edx, eax
  mov ecx, [D + 0x14]
.wider:
  lea edi, [ecx + 1]
  imul edi, edi
  cmp edi, edx
  jg .narrower
  inc ecx
  jmp .wider
.narrower:
  mov edi, ecx
  imul edi, edi
  cmp edi, edx
  jle .width
  dec ecx
  jmp .narrower
.width:
  mov [D + 0x14], ecx
  mov edi, ecx
  neg edi
.col:
  cmp edi, [D + 0x14]
  jg .nextRow
  mov eax, edi
  imul eax, eax
  mov edx, ebp
  imul edx, edx
  add eax, edx
  cmp eax, [D + 0x38]
  jge .nextCol
  mov [D + 0x50], eax
  mov ebx, [D + 0x20]
  add ebx, edi
  cmp ebx, 400
  jae .nextCol
  mov ecx, [D + 0x4C]
  imul ecx, ecx, 400
  add ecx, ebx
  cmp byte [VALID + ecx], 0
  je .nextCol
  mov ecx, [D + 0x4C]
  lea ecx, [ecx + ecx*2]
  mov ecx, [ROWS + ecx*4]
  add ecx, ebx
  mov edx, [FLAGS + ecx*4]
  test edx, 0x100
  jz .building
  test edx, 2
  jnz .nextCol
  mov dword [D + 0x54], 0
  movzx eax, byte [WOWNER + ecx]
  and eax, 7
  inc eax
  jmp .owner
.building:
  test edx, 0x10000400
  jz .nextCol
  movsx eax, word [BIDS + ecx*2]
  test eax, eax
  jle .nextCol
  imul eax, eax, 0x32C
  cmp word [BSTATE + eax], 2
  jne .nextCol
  movsx edx, word [BTYPE + eax]
  cmp edx, 0
  jl .nextCol
  cmp dword [HEALTH + edx*4], 0
  je .nextCol
  cmp edx, 71
  jb .notKeepDoor
  cmp edx, 73
  jbe .nextCol
.notKeepDoor:
  mov dword [D + 0x54], CIVILIAN
  cmp edx, 511
  ja .civilian
  cmp byte [FORT + edx], 0
  je .civilian
  mov dword [D + 0x54], 0
.civilian:
  movsx eax, word [BOWNER + eax]
.owner:
  cmp eax, 1
  jl .nextCol
  cmp eax, 8
  jg .nextCol
  mov edx, [D + 0x2C]
  test edx, edx
  jz .team
  cmp eax, edx
  je .take
  cmp dword [D + 0x1F8], 0
  je .nextCol
  add dword [D + 0x54], OTHER
.team:
  cmp eax, [D + 0x28]
  je .nextCol
  mov edx, [TEAMS + eax*4]
  cmp edx, [D + 0x48]
  je .nextCol
.take:
  mov eax, [D + 0x50]
  add eax, [D + 0x54]
  cmp eax, [D + 0x38]
  jge .nextCol
  mov [D + 0x38], eax
  mov [D + 0x3C], ecx
  mov [D + 0x40], ebx
  mov eax, [D + 0x4C]
  mov [D + 0x44], eax
.nextCol:
  inc edi
  jmp .col
.nextRow:
  inc ebp
  jmp .row
.done:
  xor eax, eax
  cmp dword [D + 0x3C], 0
  setne al
  pop ebp
  pop edi
  pop esi
  pop ebx
  ret
]]

---------------------------------------------------------------------------------------
-- 2. Siege tents
---------------------------------------------------------------------------------------

-- Enemy troops that could hit a siege engine, for the tribe owner in [D+0x80]: x, y and the
-- square of the reach plus MARGIN (the tent's 3x3 and the engine and crew beside it), 12 bytes
-- each. TK[type] is the reach in tiles, 0 for no threat.
templates.threats = [[
  push ebx
  push esi
  push edi
  push ebp
  mov eax, [D + 0x80]
  mov ebp, [TEAMS + eax*4]
  xor edi, edi
  mov esi, UNITS + 0x490
  mov ebx, 1
.unit:
  cmp ebx, MAXUNITS
  jge .done
  cmp word [esi + 0x8C], 2
  jne .next
  cmp word [esi + 0x2A0], 0
  jne .next
  movsx eax, word [esi + 0x96]
  cmp eax, 1
  jl .next
  cmp eax, 8
  jg .next
  cmp eax, [D + 0x80]
  je .next
  cmp [TEAMS + eax*4], ebp
  je .next
  movsx eax, word [esi + 0x8E]
  cmp eax, 79
  ja .next
  mov eax, [TK + eax*4]
  test eax, eax
  jz .next
  add eax, MARGIN
  imul eax, eax
  cmp edi, MAXTHREATS
  jge .done
  lea ecx, [edi + edi*2]
  mov [THREATS + ecx*4 + 8], eax
  movsx eax, word [esi + 0xC4]
  mov [THREATS + ecx*4], eax
  movsx eax, word [esi + 0xC6]
  mov [THREATS + ecx*4 + 4], eax
  inc edi
.next:
  add esi, 0x490
  inc ebx
  jmp .unit
.done:
  mov [D + 0x84], edi
  pop ebp
  pop edi
  pop esi
  pop ebx
  ret
]]

-- castleSeeds(player), stdcall: the cells (y * 400 + x) of that player's walls and fortified
-- buildings, the ones distanceMap starts from, in the same order: SEEDS, [D+0x70] of them.
-- eax = 1 when they are exactly the cells already in SEEDS.
templates.castleSeeds = [[
  push ebx
  push esi
  push edi
  push ebp
  sub esp, 8
  xor esi, esi
  xor edi, edi
  xor ebp, ebp
  mov dword [esp], 0
.iy:
  mov eax, [esp]
  cmp eax, 400
  jge .done
  lea edx, [eax + eax*2]
  mov edx, [ROWS + edx*4]
  sub edx, ebp
  mov [esp + 4], edx
  lea ebx, [ebp + 400]
.ix:
  cmp ebp, ebx
  jge .iny
  cmp byte [VALID + ebp], 0
  je .inx
  mov ecx, [esp + 4]
  add ecx, ebp
  mov eax, [FLAGS + ecx*4]
  test eax, 0x100
  jz .ib
  test eax, 2
  jnz .inx
  movzx eax, byte [WOWNER + ecx]
  and eax, 7
  inc eax
  cmp eax, [esp + 0x1C]
  jne .inx
  jmp .seed
.ib:
  test eax, 0x10000400
  jz .inx
  movsx eax, word [BIDS + ecx*2]
  test eax, eax
  jle .inx
  imul eax, eax, 0x32C
  movsx edx, word [BTYPE + eax]
  cmp edx, 511
  ja .inx
  cmp byte [FORT + edx], 0
  je .inx
  movsx eax, word [BOWNER + eax]
  cmp eax, [esp + 0x1C]
  jne .inx
.seed:
  cmp esi, [D + 0x70]
  jae .differ
  cmp [SEEDS + esi*4], ebp
  je .same
.differ:
  mov edi, 1
.same:
  mov [SEEDS + esi*4], ebp
  inc esi
.inx:
  inc ebp
  jmp .ix
.iny:
  inc dword [esp]
  jmp .iy
.done:
  cmp esi, [D + 0x70]
  je .counted
  mov edi, 1
.counted:
  mov [D + 0x70], esi
  xor eax, eax
  test edi, edi
  sete al
  add esp, 8
  pop ebp
  pop edi
  pop esi
  pop ebx
  ret 4
]]

-- How far every cell is from the castle cells in SEEDS (castleSeeds), in fifths of a tile: a
-- two-pass chamfer over the 400x400 grid, y * 400 + x.
templates.distanceMap = [[
  push ebx
  push esi
  push edi
  push ebp
  cld
  mov edi, DIST
  mov ecx, 80000
  mov eax, 30000 * 0x10001
  rep stosd
  xor ecx, ecx
.seed:
  cmp ecx, [D + 0x70]
  jge .seeded
  mov eax, [SEEDS + ecx*4]
  mov word [DIST + eax*2], 0
  inc ecx
  jmp .seed
.seeded:
  xor eax, eax
  cmp dword [D + 0x70], 0
  setne al
  mov [D + 0x9C], eax
.forward:
  cmp dword [D + 0x9C], 0
  je .out
  xor ecx, ecx
  xor ebp, ebp
.fy:
  cmp ebp, 400
  jge .backward
  xor ebx, ebx
.fx:
  cmp ebx, 400
  jge .fny
  movzx eax, word [DIST + ecx*2]
  test ebx, ebx
  jz .f1
  movzx edx, word [DIST + ecx*2 - 2]
  add edx, 5
  cmp edx, eax
  jge .f1
  mov eax, edx
.f1:
  test ebp, ebp
  jz .fs
  movzx edx, word [DIST + ecx*2 - 800]
  add edx, 5
  cmp edx, eax
  jge .f2
  mov eax, edx
.f2:
  test ebx, ebx
  jz .f3
  movzx edx, word [DIST + ecx*2 - 802]
  add edx, 7
  cmp edx, eax
  jge .f3
  mov eax, edx
.f3:
  cmp ebx, 399
  jge .fs
  movzx edx, word [DIST + ecx*2 - 798]
  add edx, 7
  cmp edx, eax
  jge .fs
  mov eax, edx
.fs:
  mov [DIST + ecx*2], ax
  inc ecx
  inc ebx
  jmp .fx
.fny:
  inc ebp
  jmp .fy
.backward:
  mov ecx, 159999
  mov ebp, 399
.by:
  cmp ebp, 0
  jl .out
  mov ebx, 399
.bx:
  cmp ebx, 0
  jl .bny
  movzx eax, word [DIST + ecx*2]
  cmp ebx, 399
  jge .b1
  movzx edx, word [DIST + ecx*2 + 2]
  add edx, 5
  cmp edx, eax
  jge .b1
  mov eax, edx
.b1:
  cmp ebp, 399
  jge .bs
  movzx edx, word [DIST + ecx*2 + 800]
  add edx, 5
  cmp edx, eax
  jge .b2
  mov eax, edx
.b2:
  cmp ebx, 399
  jge .b3
  movzx edx, word [DIST + ecx*2 + 802]
  add edx, 7
  cmp edx, eax
  jge .b3
  mov eax, edx
.b3:
  test ebx, ebx
  jz .bs
  movzx edx, word [DIST + ecx*2 + 798]
  add edx, 7
  cmp edx, eax
  jge .bs
  mov eax, edx
.bs:
  mov [DIST + ecx*2], ax
  dec ecx
  dec ebx
  jmp .bx
.bny:
  dec ebp
  jmp .by
.out:
  pop ebp
  pop edi
  pop esi
  pop ebx
  ret
]]

-- prepareTent(tribe, buildingType), stdcall: builds the threat list when spots are freed or
-- tents go by range, and, for a siege engine's tent, the band of distances from the castle its
-- tent should stand at: up to MARGIN short of a ranged engine's reach, from MARGIN beyond the
-- archers' and crossbowmen's (22, 23) reach for an engine that walks to the wall. With tents by
-- range, [D+0x14C] bit 0 for any siege engine's tent, bit 1 for a ranged one. [D+0x6C] = 1 for an
-- AI with this module's AI logic (LOGIC by AI type), the only one whose freed spots are tested
-- against threats. None of this for an AI without it: its tents go the game's own way.
templates.prepareTent = [[
  push ebx
  push esi
  push edi
  push ebp
  mov dword [D + 0x60], 0
  mov dword [D + 0x6C], 0
  mov dword [D + 0x14C], 0
  mov eax, [esp + 0x14]
  test eax, eax
  jle .out
  cmp eax, MAXTRIBES
  jae .out
  imul eax, eax, TSTRIDE
  mov esi, [TRIBES + eax + 0x2C]
  cmp esi, 1
  jl .out
  cmp esi, 8
  jg .out
  imul eax, esi, PSTRIDE
  mov eax, [PLAYERS + eax + AITYPE]
  cmp byte [LOGIC + eax], 0
  je .out
  mov dword [D + 0x6C], 1
  mov eax, [D + 0x04]
  or eax, [D + 0x08]
  jz .range
  mov eax, [TICKS]
  cmp eax, [D + 0x7C]
  jne .build
  cmp esi, [D + 0x80]
  je .range
.build:
  mov [D + 0x7C], eax
  mov [D + 0x80], esi
  call THREATLIST
.range:
  cmp dword [D + 0x08], 0
  je .out
  mov eax, [esp + 0x18]
  xor ecx, ecx
.find:
  cmp eax, [ENG_BT + ecx*4]
  je .engine
  inc ecx
  cmp ecx, 6
  jl .find
  jmp .out
.engine:
  mov dword [D + 0x14C], 1
  mov eax, [ENG_UT + ecx*4]
  cmp eax, 79
  ja .out
  mov ebx, [RANGE + eax*4]
  test ebx, ebx
  jz .walks
  or dword [D + 0x14C], 2
  jmp .reach
.walks:
  mov ebx, [RANGE + 22*4]
  cmp ebx, [RANGE + 23*4]
  jge .bow
  mov ebx, [RANGE + 23*4]
.bow:
  add ebx, [D + 0x0C]
  add ebx, MARGIN*2
.reach:
  sub ebx, MARGIN
  cmp ebx, 3
  jl .out
  imul eax, esi, PSTRIDE
  mov eax, [PLAYERS + eax + 0x2BD8]
  cmp eax, 1
  jl .out
  cmp eax, 8
  jg .out
  mov ecx, [TICKS]
  cmp ecx, [D + 0x78]
  jne .check
  cmp eax, [D + 0x74]
  je .have
.check:
  mov [D + 0x78], ecx
  push eax
  push eax
  call CASTLESEEDS
  pop ecx
  cmp ecx, [D + 0x74]
  jne .map
  test eax, eax
  jnz .have
.map:
  mov [D + 0x74], ecx
  call DISTMAP
.have:
  cmp dword [D + 0x9C], 0
  je .out
  mov eax, ebx
  sub eax, [D + 0x0C]
  cmp eax, 1
  jge .wide
  mov eax, 1
.wide:
  imul eax, eax, 5
  mov [D + 0x94], eax
  mov eax, ebx
  imul eax, eax, 5
  mov [D + 0x98], eax
  mov eax, [TICKS]
  mov ecx, [esp + 0x14]
  imul ecx, ecx, 7
  add eax, ecx
  and eax, 0x7FFFFFFF
  xor edx, edx
  mov ecx, [D + 0x0C]
  inc ecx
  div ecx
  mov eax, ebx
  sub eax, edx
  cmp eax, 1
  jge .narrow
  mov eax, 1
.narrow:
  lea ecx, [eax - 1]
  imul ecx, ecx, 5
  mov [D + 0x8C], ecx
  mov [D + 0x64], ecx
  lea ecx, [eax + 1]
  cmp ecx, ebx
  jle .top
  mov ecx, ebx
.top:
  imul ecx, ecx, 5
  mov [D + 0x90], ecx
  mov [D + 0x68], ecx
  mov dword [D + 0x60], 1
.out:
  pop ebp
  pop edi
  pop esi
  pop ebx
  ret 8
]]

-- placeSiegeTentAtAttackAngle(tribe, type) and placeSiegeTentOrTunnelAtSuitableLocation(tribe,
-- type, kind, x), thiscall: try the narrow band, then the wide one, only at sites no threat in the
-- list can reach ([D+0x148] = 1, cleared with an empty list); then, with threats, the game's own
-- way at such sites, with the free tile between tents and then without it ([D+0x144] = 1); then,
-- for a ranged engine's tent with a band ([D+0x14C] bit 1), both bands at any site; last the
-- game's own way at any site, with that tile and then without it. A siege engine's tent without a
-- band starts at the game's own way at safe sites, any other tent at any site.
-- ARGS is the argument count, ORIG the game's function with its first five bytes replayed.
templates.tentWrapper = [[
  mov [D + 0x88], ecx
  push dword [esp + 8]
  push dword [esp + 8]
  call PREPARE
  xor eax, eax
  cmp dword [D + 0x84], 0
  setne al
  mov [D + 0x148], eax
  cmp dword [D + 0x60], 0
  jne .bands
  and eax, [D + 0x14C]
  jz .native
  and dword [D + 0x14C], 1
  jmp .safe
.bands:
  call .try
  test eax, eax
  jnz .done
  mov eax, [D + 0x94]
  mov [D + 0x64], eax
  mov eax, [D + 0x98]
  mov [D + 0x68], eax
  call .try
  test eax, eax
  jnz .done
  mov dword [D + 0x60], 0
  cmp dword [D + 0x148], 0
  je .native
.safe:
  call .try
  test eax, eax
  jnz .done
  mov dword [D + 0x144], 1
  call .try
  test eax, eax
  jnz .done
  mov dword [D + 0x144], 0
  btr dword [D + 0x14C], 1
  jnc .native
  mov dword [D + 0x148], 0
  mov dword [D + 0x60], 1
  mov eax, [D + 0x8C]
  mov [D + 0x64], eax
  mov eax, [D + 0x90]
  mov [D + 0x68], eax
  jmp .bands
.native:
  mov dword [D + 0x148], 0
  call .try
  test eax, eax
  jnz .done
  mov dword [D + 0x144], 1
  call .try
.done:
  mov dword [D + 0x60], 0
  mov dword [D + 0x6C], 0
  mov dword [D + 0x144], 0
  mov dword [D + 0x148], 0
  ret ARGS*4
.try:
  mov ecx, [D + 0x88]
  repeat ARGS
  push dword [esp + ARGS*4 + 4]
  end repeat
  call ORIG
  ret
]]

-- The first five bytes of both tent functions (push ebx; mov ebx, [esp+8]), replayed.
templates.tentOrig = [[
  push ebx
  mov ebx, [esp + 8]
  jmp RESUME
]]

-- algFindAttackAngle, a tent spot the search reached: eax = its index. Takes the place of the
-- game's "never used" test (three == 0 and tribeID == 0). Every spot taken has a free 3x3 (the
-- test of the game's other tent search). A freed spot is tested against threats only in a search
-- for an AI with this module's AI logic ([D+0x6C]). FOUND is the game's je after it: ZF set takes
-- the spot through that branch, wherever another module points it.
templates.tentSpot = [[
  push eax
  push ebx
  push edx
  push esi
  mov esi, eax
  shl esi, 5
  mov ebx, [esi + TID]
  cmp dword [esi + THREE], 0
  jne .used
  test ebx, ebx
  jz .fresh
.used:
  cmp dword [D + 0x04], 0
  je .reject
  test ebx, ebx
  jz .vacant
  cmp ebx, MAXTRIBES
  jae .vacant
  imul ebx, ebx, TSTRIDE
  cmp word [TRIBES + ebx + 0x40], 2
  jne .vacant
  mov edx, [TRIBES + ebx + 0x34]
  cmp edx, [esi + TID + 4]
  je .reject
.vacant:
  cmp dword [D + 0x6C], 0
  je .fresh
  mov eax, [esi + TID - 0x10]
  mov edx, [esi + TID - 0x0C]
  call SAFE
  test eax, eax
  jz .reject
.fresh:
  mov eax, [esi + TID - 0x10]
  mov edx, [esi + TID - 0x0C]
  call FOOTPRINT
  test eax, eax
  jz .reject
.band:
  cmp dword [D + 0x60], 0
  je .safe
  mov eax, [esi + TID - 0x10]
  mov edx, [esi + TID - 0x0C]
  cmp eax, 400
  jae .reject
  cmp edx, 400
  jae .reject
  imul edx, edx, 400
  add edx, eax
  movzx eax, word [DIST + edx*2]
  cmp eax, [D + 0x64]
  jl .reject
  cmp eax, [D + 0x68]
  jg .reject
.safe:
  cmp dword [D + 0x148], 0
  je .spaced
  mov eax, [esi + TID - 0x10]
  mov edx, [esi + TID - 0x0C]
  call SAFE
  test eax, eax
  jz .reject
.spaced:
  cmp dword [D + 0x144], 0
  jne .accept
  mov eax, [esi + TID - 0x10]
  mov edx, [esi + TID - 0x0C]
  call SPACING
  test eax, eax
  jz .reject
.accept:
  pop esi
  pop edx
  pop ebx
  pop eax
  mov ecx, eax
  shl ecx, 5
  cmp ecx, ecx
  jmp FOUND
.reject:
  pop esi
  pop edx
  pop ebx
  pop eax
  jmp CONTINUE
]]

-- footprint (eax = x, edx = y): 1 when the tent's 3x3 around it is free to build on.
-- safe (eax = x, edx = y): 1 when no enemy in the threat list can reach it.
templates.footprint = [[
  push ebx
  push ecx
  push esi
  push edi
  mov esi, eax
  mov edi, edx
  mov ebx, -1
.oy:
  cmp ebx, 1
  jg .yes
  mov ecx, -1
.ox:
  cmp ecx, 1
  jg .noy
  lea eax, [esi + ecx]
  lea edx, [edi + ebx]
  call TILEAT
  test eax, eax
  jl .no
  mov edx, [FLAGS + eax*4]
  test edx, 0x4A7014B1
  jnz .no
  test edx, 4
  jnz .no
  cmp word [UNITMAP + eax*2], 0
  jne .no
  cmp word [BIDS + eax*2], 0
  jne .no
  inc ecx
  jmp .ox
.noy:
  inc ebx
  jmp .oy
.yes:
  mov eax, 1
  jmp .out
.no:
  xor eax, eax
.out:
  pop edi
  pop esi
  pop ecx
  pop ebx
  ret
]]

-- spacing (eax = x, edx = y): 1 when no siege tent (building types 54, 80 to 84) stands within two
-- tiles of the tent's centre, so a free tile stays between two tents' 3x3s and no tent placed
-- later covers the tiles another's engineers enter by.
templates.spacing = [[
  push ebx
  push ecx
  push esi
  push edi
  mov esi, eax
  mov edi, edx
  mov ebx, -2
.oy:
  cmp ebx, 2
  jg .yes
  mov ecx, -2
.ox:
  cmp ecx, 2
  jg .noy
  lea eax, [esi + ecx]
  lea edx, [edi + ebx]
  call TILEAT
  test eax, eax
  jl .next
  movzx eax, word [BIDS + eax*2]
  test eax, eax
  jz .next
  imul eax, eax, 0x32C
  movzx eax, word [BTYPE + eax]
  cmp eax, 54
  je .no
  sub eax, 80
  cmp eax, 84 - 80
  jbe .no
.next:
  inc ecx
  jmp .ox
.noy:
  inc ebx
  jmp .oy
.yes:
  mov eax, 1
  jmp .out
.no:
  xor eax, eax
.out:
  pop edi
  pop esi
  pop ecx
  pop ebx
  ret
]]

templates.safe = [[
  push ebx
  push ecx
  push esi
  push edi
  mov ecx, [D + 0x84]
  mov esi, THREATS
.l:
  test ecx, ecx
  jz .safe
  mov ebx, [esi]
  sub ebx, eax
  imul ebx, ebx
  mov edi, [esi + 4]
  sub edi, edx
  imul edi, edi
  add ebx, edi
  cmp ebx, [esi + 8]
  jle .unsafe
  add esi, 12
  dec ecx
  jmp .l
.safe:
  mov eax, 1
  jmp .o
.unsafe:
  xor eax, eax
.o:
  pop edi
  pop esi
  pop ecx
  pop ebx
  ret
]]

-- findAppropriateLocationForSiegeTent, a free 3x3 the search reached: esi = its tile. In a
-- band the tile has to lie in it; otherwise the game's own test (the AI's distance layer equal to
-- `kind`). With [D+0x148] it also has to be safe. eax = 1 takes the tile.
templates.tentLocation = [[
  mov eax, 1
  cmp dword [D + 0x60], 0
  jne .tile
  cmp dword [esp + 0x30], 0
  je .native
  mov ebx, [esp + 0x34]
  imul ebx, ebx, 0x177BC
  mov ebx, [ebx + ATTACKED_PID]
  imul ebx, ebx, 0x13A10
  movzx ebx, byte [ebx + esi + LAYER]
  cmp ebx, [esp + 0x30]
  je .native
  xor eax, eax
  jmp .out
.native:
  cmp dword [D + 0x148], 0
  je .out
.tile:
  push ecx
  push edx
  movzx edx, word [TILEY + esi*2]
  lea ecx, [edx + edx*2]
  mov ecx, [ROWS + ecx*4]
  neg ecx
  add ecx, esi
  cmp dword [D + 0x60], 0
  je .safe
  push edx
  imul edx, edx, 400
  add edx, ecx
  movzx eax, word [DIST + edx*2]
  pop edx
  cmp eax, [D + 0x64]
  jl .outside
  cmp eax, [D + 0x68]
  jg .outside
  mov eax, 1
  cmp dword [D + 0x148], 0
  je .pop
.safe:
  mov eax, ecx
  call SAFE
  jmp .pop
.outside:
  xor eax, eax
.pop:
  pop edx
  pop ecx
.out:
  mov ebx, 1
  jmp RESUME
]]

-- findAppropriateLocationForSiegeTent, a tile that passed every native test (the 3x3 is free and
-- level): esi = its tile. A site next to another siege tent goes back to the search.
templates.tentAdmitted = [[
  cmp dword [D + 0x144], 0
  jne ADMITTED
  movzx edx, word [TILEY + esi*2]
  lea ecx, [edx + edx*2]
  mov eax, esi
  sub eax, [ROWS + ecx*4]
  call SPACING
  test eax, eax
  jz REJECTED
  jmp ADMITTED
]]

---------------------------------------------------------------------------------------
-- 3. Siege towers
---------------------------------------------------------------------------------------

-- diagonalDock(wallTile), stdcall, unit in [D+0xA0]: a 3x3 siege tower docks with its corner
-- against a diagonal wall. For the wall tile (wx, wy) and a diagonal d the wall has to run
-- across d, the tower stands at (wx+2dx, wy+2dy), its 3x3 must be clear and the unit must be
-- able to get there. The nearest such spot to the unit wins. eax = its tile or 0.
templates.diagonalDock = [[
  push ebx
  push esi
  push edi
  push ebp
  mov dword [D + 0xA4], 0
  mov dword [D + 0xA8], 0x7FFFFFFF
  mov edi, [esp + 0x14]
  test edi, edi
  jle .done
  cmp edi, TILES
  jge .done
  movzx ecx, word [TILEY + edi*2]
  cmp ecx, 400
  jae .done
  mov [D + 0xB0], ecx
  lea edx, [ecx + ecx*2]
  mov eax, edi
  sub eax, [ROWS + edx*4]
  cmp eax, 400
  jae .done
  mov [D + 0xAC], eax
  mov esi, [D + 0xA0]
  imul esi, esi, 0x490
  add esi, UNITS
  movsx eax, word [esi + 0x96]
  mov [D + 0xBC], eax
  mov eax, [esi + 0xD4]
  movsx eax, word [AREA + eax*2]
  mov [D + 0xC0], eax
  movsx eax, word [esi + 0xC4]
  mov [D + 0xB4], eax
  movsx eax, word [esi + 0xC6]
  mov [D + 0xB8], eax
  xor ebp, ebp
.dir:
  cmp ebp, 4
  jge .done
  mov ebx, [DIAGS + ebp*8]
  mov esi, [DIAGS + ebp*8 + 4]
  mov eax, [D + 0xAC]
  add eax, ebx
  mov edx, [D + 0xB0]
  sub edx, esi
  call WALLAT
  test eax, eax
  jl .next
  mov eax, [D + 0xAC]
  sub eax, ebx
  mov edx, [D + 0xB0]
  add edx, esi
  call WALLAT
  test eax, eax
  jl .next
  mov eax, [D + 0xAC]
  lea eax, [eax + ebx*2]
  mov [D + 0xCC], eax
  mov edx, [D + 0xB0]
  lea edx, [edx + esi*2]
  mov [D + 0xD0], edx
  mov edi, -1
.oy:
  cmp edi, 1
  jg .clear
  mov ecx, -1
.ox:
  cmp ecx, 1
  jg .noy
  mov eax, [D + 0xCC]
  add eax, ecx
  mov edx, [D + 0xD0]
  add edx, edi
  call CLEARAT
  test eax, eax
  jz .next
  inc ecx
  jmp .ox
.noy:
  inc edi
  jmp .oy
.clear:
  mov eax, [D + 0xCC]
  mov edx, [D + 0xD0]
  call TILEAT
  test eax, eax
  jl .next
  mov [D + 0xC8], eax
  movsx eax, word [AREA + eax*2]
  push 0
  push eax
  push dword [D + 0xC0]
  push dword [D + 0xBC]
  mov ecx, PF
  call NAV
  test eax, eax
  jz .next
  mov eax, [D + 0xCC]
  sub eax, [D + 0xB4]
  imul eax, eax
  mov edx, [D + 0xD0]
  sub edx, [D + 0xB8]
  imul edx, edx
  add eax, edx
  cmp eax, [D + 0xA8]
  jge .next
  mov [D + 0xA8], eax
  mov eax, [D + 0xC8]
  mov [D + 0xA4], eax
.next:
  inc ebp
  jmp .dir
.done:
  mov eax, [D + 0xA4]
  pop ebp
  pop edi
  pop esi
  pop ebx
  ret 4
]]

-- UnitsState::findFreeTileNearby(unit, wallTile), thiscall: where a siege tower stands to dock.
-- The game's own spot first, then the diagonal one, then the same for the wall tiles of the
-- same owner up to three tiles along (nearest ring first, always in the same order, so the
-- answer for a wall tile never changes while nothing on the map does). The towers of an AI
-- without this module's AI logic (LOGIC by AI type) take only the game's own spot.
templates.freeTile = [[
  push dword [esp + 8]
  push dword [esp + 8]
  call GAME
  test eax, eax
  jnz .ret
  cmp dword [D + 0x10], 0
  je .ret
  mov edx, [esp + 4]
  imul edx, edx, 0x490
  movsx edx, word [UNITS + edx + 0x96]
  imul edx, edx, PSTRIDE
  mov edx, [PLAYERS + edx + AITYPE]
  test edx, edx
  jz .dock
  cmp byte [LOGIC + edx], 0
  je .ret
.dock:
  push ebx
  push esi
  push edi
  push ebp
  mov esi, [esp + 0x14]
  mov edi, [esp + 0x18]
  mov [D + 0xA0], esi
  push edi
  call DIAGONAL
  test eax, eax
  jnz .out
  test edi, edi
  jle .none
  cmp edi, TILES
  jge .none
  test dword [FLAGS + edi*4], 0x100
  jz .none
  movzx eax, byte [WOWNER + edi]
  and eax, 7
  mov [D + 0xDC], eax
  movzx ecx, word [TILEY + edi*2]
  cmp ecx, 400
  jae .none
  mov [D + 0xD8], ecx
  lea edx, [ecx + ecx*2]
  mov eax, edi
  sub eax, [ROWS + edx*4]
  cmp eax, 400
  jae .none
  mov [D + 0xD4], eax
  mov ebx, 1
.ring:
  cmp ebx, 3
  jg .none
  mov ebp, ebx
  neg ebp
.dy:
  cmp ebp, ebx
  jg .nextRing
  mov edi, ebx
  neg edi
.dx:
  cmp edi, ebx
  jg .nextDy
  mov eax, edi
  cdq
  xor eax, edx
  sub eax, edx
  cmp eax, ebx
  je .onRing
  mov eax, ebp
  cdq
  xor eax, edx
  sub eax, edx
  cmp eax, ebx
  jne .nextDx
.onRing:
  mov eax, [D + 0xD4]
  add eax, edi
  mov edx, [D + 0xD8]
  add edx, ebp
  call WALLAT
  test eax, eax
  jl .nextDx
  movzx edx, byte [WOWNER + eax]
  and edx, 7
  cmp edx, [D + 0xDC]
  jne .nextDx
  mov [D + 0xE0], eax
  push eax
  push esi
  mov ecx, US
  call GAME
  test eax, eax
  jnz .out
  mov [D + 0xA0], esi
  push dword [D + 0xE0]
  call DIAGONAL
  test eax, eax
  jnz .out
.nextDx:
  inc edi
  jmp .dx
.nextDy:
  inc ebp
  jmp .dy
.nextRing:
  inc ebx
  jmp .ring
.none:
  xor eax, eax
.out:
  pop ebp
  pop edi
  pop esi
  pop ebx
.ret:
  ret 8
]]

-- The game's findFreeTileNearby, its first nine bytes replayed.
templates.freeTileGame = [[
  sub esp, 0x10
  push ebx
  push ebp
  mov ebp, [esp + 0x1C]
  jmp RESUME
]]

-- towerFind(unit, targetPlayer, radius), cdecl, for lua: the nearest wall tile of the target
-- (any enemy when 0) a siege tower can dock at, ring by ring around the tower (only each ring's
-- edge: top, right, bottom, left), at most MAXTESTS docking tests. eax = the wall tile or 0, [D+0xFC] = where the tower stands.
templates.towerFind = [[
  push ebx
  push esi
  push edi
  push ebp
  mov eax, [esp + 0x14]
  mov [D + 0x100], eax
  mov eax, [esp + 0x18]
  mov [D + 0x10C], eax
  mov eax, [esp + 0x1C]
  mov [D + 0x110], eax
  mov esi, [D + 0x100]
  imul esi, esi, 0x490
  add esi, UNITS
  movsx eax, word [esi + 0xC4]
  mov [D + 0x104], eax
  movsx eax, word [esi + 0xC6]
  mov [D + 0x108], eax
  movsx eax, word [esi + 0x96]
  mov [D + 0x118], eax
  and eax, 15
  mov eax, [TEAMS + eax*4]
  mov [D + 0x11C], eax
  mov dword [D + 0x114], 0
  mov dword [D + 0xFC], 0
  mov ebx, 1
.ring:
  cmp ebx, [D + 0x110]
  jg .none
  mov dword [D + 0x124], 0
.edge:
  mov eax, [D + 0x124]
  lea ecx, [ebx*8]
  cmp eax, ecx
  jge .nextRing
  lea ecx, [ebx + ebx]
  xor edx, edx
  div ecx
  mov edi, edx
  sub edi, ebx
  mov ebp, ebx
  neg ebp
  test eax, eax
  jz .onRing
  mov ecx, edi
  mov edi, ebx
  mov ebp, ecx
  cmp eax, 1
  je .onRing
  neg ecx
  mov edi, ecx
  mov ebp, ebx
  cmp eax, 2
  je .onRing
  mov edi, ebx
  neg edi
  mov ebp, ecx
.onRing:
  mov eax, [D + 0x104]
  add eax, edi
  mov edx, [D + 0x108]
  add edx, ebp
  call WALLAT
  test eax, eax
  jl .nextDx
  mov [D + 0x120], eax
  movzx edx, byte [WOWNER + eax]
  and edx, 7
  inc edx
  mov ecx, [D + 0x10C]
  test ecx, ecx
  jz .team
  cmp edx, ecx
  jne .nextDx
  jmp .try
.team:
  cmp edx, [D + 0x118]
  je .nextDx
  mov edx, [TEAMS + edx*4]
  cmp edx, [D + 0x11C]
  je .nextDx
.try:
  push dword [D + 0x120]
  push dword [D + 0x100]
  mov ecx, US
  call FREETILE
  test eax, eax
  jz .miss
  mov [D + 0xFC], eax
  mov eax, [D + 0x120]
  jmp .out
.miss:
  inc dword [D + 0x114]
  cmp dword [D + 0x114], MAXTESTS
  jge .none
.nextDx:
  inc dword [D + 0x124]
  jmp .edge
.nextRing:
  inc ebx
  jmp .ring
.none:
  xor eax, eax
.out:
  pop ebp
  pop edi
  pop esi
  pop ebx
  ret
]]

-- UpdateSiegeTower, its order state in ax: a tower on its way (0x65 or 1) without its full crew
-- goes to the game's crew test of an idle tower, which leaves it waiting.
templates.towerCrew = [[
  cmp ax, 0x65
  je .moving
  cmp ax, 1
  jne NEXT
.moving:
  cmp word [CREW + esi], NEEDED
  jne CREWTEST
  jmp MOVE
]]

---------------------------------------------------------------------------------------
-- 4. Shields and siege towers in the AI's command round
---------------------------------------------------------------------------------------

-- The player's ([D+0x130]) shields, siege towers, rams, ranged engines and engineers, for lua:
-- LIST = count, then that many unit indices (at most 1023). The unit array is too long for lua to
-- walk. [D+0x134] = 1 with a shield (SHIELDS on) or a siege tower (TOWERS on) to order, [D+0x138]
-- bit 0 with an engineer (ENGINEERS on) to send, bit 1 with an unmanned tower, ram or ranged engine
-- of the attacking army (siege byte 3, not in the siege camp, as disbandAIPlayerSiegeUnits takes
-- them), bit 2 with an engine of no siege tent or a harassing one (0x16) waiting for its crew (order
-- state 6). The flags are only ever set during the walk.
templates.collect = [[
  push ebx
  push esi
  push edi
  xor edi, edi
  mov [D + 0x134], edi
  mov [D + 0x138], edi
  mov esi, UNITS + 0x490
  mov ebx, 1
.unit:
  cmp ebx, MAXUNITS
  jge .done
  cmp word [esi + 0x8C], 0
  je .next
  movsx eax, word [esi + 0x96]
  cmp eax, [D + 0x130]
  jne .next
  movzx eax, word [esi + 0x8E]
  cmp eax, 60
  je .order
  cmp eax, 58
  je .tower
  cmp eax, 39
  je .ranged
  cmp eax, 40
  je .ranged
  cmp eax, 41
  je .ranged
  cmp eax, 77
  je .ranged
  cmp eax, 61
  je .ranged
  cmp eax, 59
  je .ranged
  cmp eax, 30
  jne .next
  or dword [D + 0x138], ENGINEERS
  jmp .take
.tower:
  or dword [D + 0x134], TOWERS
.ranged:
  cmp word [esi + 0x2C0], 6
  jne .attack
  cmp byte [esi + 0x3FE], 3
  jne .waits
  cmp word [esi + 0x42A], 0x16
  jne .attack
.waits:
  or dword [D + 0x138], 4
.attack:
  cmp byte [esi + 0x3FE], 3
  jne .take
  cmp word [esi + 0x42A], 0x15
  je .take
  cmp word [esi + 0x3B4], 0
  jne .take
  or dword [D + 0x138], 2
  jmp .take
.order:
  or dword [D + 0x134], SHIELDS
.take:
  cmp edi, 1023
  jge .done
  mov [LIST + 4 + edi*4], ebx
  inc edi
.next:
  add esi, 0x490
  inc ebx
  jmp .unit
.done:
  mov [LIST], edi
  pop edi
  pop esi
  pop ebx
  ret
]]

-- The player's siege tents (building types 54 and 80-84), for lua: TLIST = count, then that many
-- building indices (at most 255).
templates.collectTents = [[
  push ebx
  push esi
  push edi
  xor edi, edi
  mov esi, BUILDINGS + 0x32C
  mov ebx, 1
.building:
  cmp ebx, 2000
  jge .done
  cmp word [esi + 0xD0], 0
  je .next
  movsx eax, word [esi + 0xD6]
  cmp eax, [D + 0x130]
  jne .next
  movzx eax, word [esi + 0xD2]
  cmp eax, 54
  je .take
  cmp eax, 80
  jb .next
  cmp eax, 84
  ja .next
.take:
  cmp edi, 255
  jge .done
  mov [TLIST + 4 + edi*4], ebx
  inc edi
.next:
  add esi, 0x32C
  inc ebx
  jmp .building
.done:
  mov [TLIST], edi
  pop edi
  pop esi
  pop ebx
  ret
]]

-- aiCommandSiegeEngineTribes(player), at its end: lua gives the shields, towers and engineers
-- their orders, then the game's epilogue. Lua runs only for an AI with this module's AI logic
-- (LOGIC by AI type) and when there is something to order: a shield or tower, or an engineer and
-- a siege tent.
templates.commandEnd = [[
  pushad
  mov eax, [esp + 0x48]
  mov [D + 0x130], eax
  imul eax, eax, PSTRIDE
  mov eax, [PLAYERS + eax + AITYPE]
  cmp byte [LOGIC + eax], 0
  je .done
  call COLLECT
  mov dword [TLIST], 0
  test dword [D + 0x138], 1
  jz .tents
  call COLLECT_TENTS
.tents:
  cmp dword [D + 0x134], 0
  jne .lua
  cmp dword [TLIST], 0
  je .done
.lua:
  call LUA
.done:
  popad
  pop edi
  pop esi
  pop ebp
  pop ebx
  add esp, 0x14
  ret 4
]]

-- A call of the AI's turn (ORIGINAL, thiscall, the player its argument), then lua crews the waiting
-- engines of an AI with this module's AI logic (LOGIC by AI type) when COLLECT's flags hold WANT:
-- updateAIPlayerState's clearOutdatedAITribes each turn of an attack, with an engineer and an
-- unmanned engine of the attacking army (3); updateAIBehaviour's aiCreateSiegeUnits each turn of
-- the AI, with an engine at home waiting for its crew (4), for an AI with the module's defensive
-- crews (CREWS by AI type).
templates.aiTurn = [[
  push dword [esp + 4]
  call ORIGINAL
  pushad
  mov eax, [esp + 0x24]
  mov [D + 0x130], eax
  imul eax, eax, PSTRIDE
  mov eax, [PLAYERS + eax + AITYPE]
  cmp byte [LOGIC + eax], 0
  je .done
if defined CREWS
  cmp byte [CREWS + eax], 0
  je .done
end if
  call COLLECT
  mov eax, [D + 0x138]
  and eax, WANT
  cmp eax, WANT
  jne .done
  call LUA
.done:
  popad
  ret 4
]]

-- aiCommandSiegeEngineTribes, its siege tower branch (movsx eax, word [ebx + 0x24A]) or, with
-- SHIELD, its shield branch (jne <next unit>, after cmp ax, 0x3C): an AI with this module's AI
-- logic (LOGIC by AI type) goes on to the next unit, as lua orders its towers and shields; any
-- other AI takes the game's branch (BACK). [esp + 0x28] is the player.
templates.commandBranch = [[
if defined SHIELD
  jne NEXT
end if
  mov eax, [esp + 0x28]
  imul eax, eax, PSTRIDE
  mov eax, [PLAYERS + eax + AITYPE]
  cmp byte [LOGIC + eax], 0
  jne NEXT
if ~ defined SHIELD
  movsx eax, word [ebx + 0x24A]
end if
  jmp BACK
]]

---------------------------------------------------------------------------------------
-- 5. Oil engineers
---------------------------------------------------------------------------------------
--[[
  OIL is the oil block:
    0x00 aim on  0x04 spread on  0x08 amount (tiles)  0x0C building damage on
    0x10 generation  0x14 count  0x18 head  0x1C buildings  0x20/0x24 target x/y
    0x28/0x2C engineer x/y  0x30/0x34 target - engineer  0x38 its length^2
    0x40/0x44 ring dx/dy  0x48 ring index  0x4C owner  0x50/0x54 landing x/y  0x58 depth
    0x94 aims written  0x98/0x9C newest matching aim and its tick
    0x5C entry being expanded  0x64 queued events  0x68 last tick  0x6C its step  0x70.. the event being queued: due tick,
    kind (0 fire, 1 damage), owner, then mx, my, z, strength or tile, x, y, damage
  PEND: 32 bytes per queued event, the same eight dwords (due 0 = a free slot).
  QUEUE: 16 bytes per tile (tile, x, y, depth). BLIST: 16 bytes per building (id, tile, x, y)
  plus BDEPTH: 4 bytes per building (nearest depth). STAMP: a dword per map tile.
]]

-- pourable: eax = tile -> eax = 1 when burning oil can lie there (no wall, stairs, tower or
-- other obstacle, no building but the few the game's fire ignores). Keeps every other register.
templates.pourable = [[
  push edx
  mov edx, [FLAGS + eax*4]
  test edx, 0x10300131
  jnz .no
  movsx edx, word [BIDS + eax*2]
  test edx, edx
  jz .yes
  imul edx, edx, 0x32C
  movzx edx, word [BTYPE + edx]
  cmp edx, 0x32
  je .yes
  cmp edx, 0x43
  je .yes
  cmp edx, 0x55
  je .yes
.no:
  xor eax, eax
  pop edx
  ret
.yes:
  mov eax, 1
  pop edx
  ret
]]

-- ringStep: [OIL+0x48] = index on ring ebx (0 .. 8r-1) -> [OIL+0x40/0x44] = dx, dy (top, right,
-- bottom, left edge). Keeps ebx, esi, edi, ebp.
templates.ringStep = [[
  push ecx
  push edx
  mov eax, [OIL + 0x48]
  lea ecx, [ebx + ebx]
  xor edx, edx
  div ecx
  sub edx, ebx
  test eax, eax
  jnz .right
  mov [OIL + 0x40], edx
  neg ebx
  mov [OIL + 0x44], ebx
  neg ebx
  jmp .done
.right:
  cmp eax, 1
  jne .bottom
  mov [OIL + 0x40], ebx
  mov [OIL + 0x44], edx
  jmp .done
.bottom:
  neg edx
  cmp eax, 2
  jne .left
  mov [OIL + 0x40], edx
  mov [OIL + 0x44], ebx
  jmp .done
.left:
  neg ebx
  mov [OIL + 0x40], ebx
  neg ebx
  mov [OIL + 0x44], edx
.done:
  pop edx
  pop ecx
  ret
]]

-- oilAim(unit), stdcall, the moment an engineer pours: eax = 1 pour, 0 not. Its target tile
-- must be pourable. An automatic pour (targeting 0x19) is simply not made otherwise; a manual
-- one is moved to the nearest pourable tile up to 4 tiles away that lies no more than 45 degrees
-- off the engineer's line to the target, or refused with the "impossible location" line. A
-- refused engineer keeps his pot (state 0xB, holding it).
templates.oilAim = [[
  push ebx
  push esi
  push edi
  push ebp
  mov esi, [esp + 0x14]
  imul esi, esi, 0x490
  add esi, UNITS
  movsx eax, word [esi + 0x3E8]
  mov [OIL + 0x20], eax
  movsx eax, word [esi + 0x3EA]
  mov [OIL + 0x24], eax
  movsx eax, word [esi + 0xC4]
  mov [OIL + 0x28], eax
  movsx eax, word [esi + 0xC6]
  mov [OIL + 0x2C], eax
  mov eax, [OIL + 0x20]
  mov edx, [OIL + 0x24]
  call TILEAT
  test eax, eax
  jl .search
  call POURABLE
  test eax, eax
  jnz .ok
.search:
  cmp word [esi + 0x39C], 0x19
  je .quiet
  mov eax, [OIL + 0x20]
  sub eax, [OIL + 0x28]
  mov [OIL + 0x30], eax
  imul eax, eax
  mov ecx, [OIL + 0x24]
  sub ecx, [OIL + 0x2C]
  mov [OIL + 0x34], ecx
  imul ecx, ecx
  add eax, ecx
  mov [OIL + 0x38], eax
  cmp eax, 1600
  jg .refuse
  mov ebx, 1
.ring:
  cmp ebx, 4
  jg .refuse
  mov dword [OIL + 0x48], 0
.step:
  lea eax, [ebx*8]
  cmp [OIL + 0x48], eax
  jge .nextRing
  call RINGSTEP
  mov edi, [OIL + 0x20]
  add edi, [OIL + 0x40]
  mov ebp, [OIL + 0x24]
  add ebp, [OIL + 0x44]
  mov eax, edi
  mov edx, ebp
  call TILEAT
  test eax, eax
  jl .next
  call POURABLE
  test eax, eax
  jz .next
  mov eax, edi
  sub eax, [OIL + 0x28]
  mov ecx, ebp
  sub ecx, [OIL + 0x2C]
  mov edx, eax
  imul edx, [OIL + 0x30]
  push ecx
  imul ecx, [OIL + 0x34]
  add edx, ecx
  pop ecx
  test edx, edx
  jle .next
  imul eax, eax
  imul ecx, ecx
  add eax, ecx
  imul edx, edx
  add edx, edx
  mov ecx, eax
  imul ecx, [OIL + 0x38]
  cmp edx, ecx
  jl .next
  shl eax, 2
  mov ecx, [OIL + 0x38]
  lea ecx, [ecx + ecx*4 + 64]
  cmp eax, ecx
  jg .next
  mov [esi + 0x3E8], di
  mov [esi + 0x3EA], bp
  jmp .ok
.next:
  inc dword [OIL + 0x48]
  jmp .step
.nextRing:
  inc ebx
  jmp .ring
.refuse:
  movsx eax, word [esi + 0x96]
  cmp eax, [CURPLAYER]
  jne .quiet
  push 9
  push 30
  mov ecx, SFX
  call SPEECH
.quiet:
  mov word [esi + 0x2C0], 0xB
  mov word [esi + 0x39C], 0
  mov dword [esi + 0x2B0], 0
  xor eax, eax
  jmp .out
.ok:
  mov eax, [OIL + 0x94]
  inc dword [OIL + 0x94]
  and eax, 31
  shl eax, 4
  add eax, AIMS
  movsx ecx, word [esi + 0x96]
  mov [eax], ecx
  movsx ecx, word [esi + 0x3E8]
  mov [eax + 4], ecx
  movsx ecx, word [esi + 0x3EA]
  mov [eax + 8], ecx
  mov ecx, [TICKS]
  mov [eax + 12], ecx
  mov eax, 1
.out:
  pop ebp
  pop edi
  pop esi
  pop ebx
  ret 4
]]

-- UpdateEngineer, state 0xA at the pouring frame, where the game marks the pot used: eax =
-- unit * 0x490, edx = the unit, esi = 0. Refused: straight to the function's epilogue.
templates.oilThrow = [[
  cmp dword [OIL + 0x00], 0
  je .pour
  push eax
  push edx
  push edx
  call OILAIM
  test eax, eax
  pop edx
  pop eax
  jz .refused
.pour:
  mov [eax + DEPOSIT], si
  jmp RESUME
.refused:
  jmp EPILOGUE
]]

-- ifNecessaryThrowOilAutomatically, about to take the enemy at edx (* 0x490) as its target:
-- only when it stands on pourable ground.
templates.oilAuto = [[
  cmp dword [OIL + 0x00], 0
  je .take
  mov eax, [edx + UNITTILE]
  call POURABLE
  test eax, eax
  jz FAIL
.take:
  mov word [esi + TARGETING], 0x14
  jmp RESUME
]]

-- ignite(owner, mx, my, height, strength), cdecl: the game's own fire at exactly that spot - its
-- fire function past the random nudge it gives every hit.
templates.ignite = [[
  push ebp
  push esi
  push edi
  mov edi, [esp + 0x14]
  mov ebp, [esp + 0x18]
  mov eax, edi
  cdq
  and edx, 7
  add eax, edx
  mov ecx, eax
  mov eax, ebp
  cdq
  and edx, 7
  add eax, edx
  sar ecx, 3
  sar eax, 3
  jmp FIRE_AT
]]

-- oilFire(owner, mx, my, height, strength), cdecl: the game's own fire, spreading by its rules;
-- at full strength it is a pour of its own and the pot's impact sound plays where it starts.
templates.oilFire = [[
  cmp dword [esp + 0x14], 5
  jl IGNITE
  push 0x65
  mov eax, [esp + 0x10]
  sar eax, 3
  push eax
  mov eax, [esp + 0x10]
  sar eax, 3
  push eax
  mov ecx, SFXSTATE
  call POURSOUND
  jmp IGNITE
]]

-- oilSpread(owner, mx, my, height, strength), cdecl, in place of the fire an oil pot starts where
-- it lands: the same amount of oil spread over the ground - a flood from the landing tile over
-- pourable tiles of about the same height, AMOUNT tiles, starting where the pot was aimed (its
-- engineer's last pour near there) or the ground nearest to it. The landing tile gets the game's
-- own oil fire (strength 5, which spreads REACH tiles by itself - in open ground that is the whole
-- of the oil, exactly the original pour). Where the oil runs further, along a narrow passage,
-- another pour of the same kind (strength SEED, less near the end, with the impact sound) starts
-- every SEEDGAP tiles beyond that as the oil gets there, and spreads the game's way too. Narrow ground carries the oil far, open ground keeps it a pool.
-- With building damage on, a flammable building it touches loses a third of its health at most,
-- less the further from the landing tile the oil that reaches it is.
-- oilImpact(owner, mx, my, height, strength), cdecl, in place of the fire an engineer's pour starts
-- where it lands (entity 8, spawned only by UpdateEngineer's pour): every unit on the ground of that tile and the eight round it - not those of
-- the pouring player's team (TEAMS) - loses PCT % of its full health at once (killed through the game's dying fields
-- when nothing is left), then the oil burns as before (SPREAD).
templates.oilImpact = [[
  push ebx
  push esi
  push edi
  push ebp
  mov eax, [esp + 0x18]
  sar eax, 3
  mov [OIL + 0xA0], eax
  mov eax, [esp + 0x1C]
  sar eax, 3
  mov [OIL + 0xA4], eax
  mov dword [OIL + 0xA8], -1
.row:
  mov dword [OIL + 0xAC], -1
.col:
  mov eax, [OIL + 0xA0]
  add eax, [OIL + 0xAC]
  mov edx, [OIL + 0xA4]
  add edx, [OIL + 0xA8]
  call TILEAT
  test eax, eax
  jl .nextTile
  movzx esi, word [UNITMAP + eax*2]
  mov ebp, 64
.unit:
  test esi, esi
  jz .nextTile
  cmp esi, MAXUNITS
  jae .nextTile
  dec ebp
  jz .nextTile
  imul edi, esi, 0x490
  movzx esi, word [UNITS + 0x2A2 + edi]
  cmp word [UNITS + 0x8C + edi], 2
  jne .unit
  cmp word [UNITS + 0x2A0 + edi], 0
  jne .unit
  cmp word [UNITS + 0xBC + edi], 0x10
  jg .unit
  movsx eax, word [UNITS + 0x96 + edi]
  cmp eax, 1
  jl .enemy
  cmp eax, 8
  jg .enemy
  movsx edx, word [esp + 0x14]
  mov edx, [TEAMS + edx*4]
  cmp [TEAMS + eax*4], edx
  je .unit
.enemy:
  mov ecx, [UNITS + 0x3CC + edi]
  test ecx, ecx
  jle .unit
  mov eax, ecx
  imul eax, eax, PCT
  cdq
  mov ecx, 100
  idiv ecx
  test eax, eax
  jg .hurt
  mov eax, 1
.hurt:
  sub [UNITS + 0x3C8 + edi], eax
  jg .wounded
  mov dword [UNITS + 0x3C8 + edi], 0
  mov word [UNITS + 0x2A0 + edi], 1
  mov dword [UNITS + 0x2B0 + edi], 0
  mov word [UNITS + 0x2C0 + edi], 0x73
  mov word [UNITS + 0xF6 + edi], 1
  mov ax, [esp + 0x14]
  mov [UNITS + 0x400 + edi], ax
  mov word [UNITS + 0x2D4 + edi], 0
  mov word [UNITS + 0x38 + edi], 0
  jmp .unit
.wounded:
  mov eax, [UNITS + 0x3C8 + edi]
  imul eax, eax, 100
  cdq
  idiv dword [UNITS + 0x3CC + edi]
  mov [UNITS + 0x2D4 + edi], ax
  cdq
  mov ecx, 10
  idiv ecx
  mov [UNITS + 0x38 + edi], ax
  jmp .unit
.nextTile:
  inc dword [OIL + 0xAC]
  cmp dword [OIL + 0xAC], 1
  jle .col
  inc dword [OIL + 0xA8]
  cmp dword [OIL + 0xA8], 1
  jle .row
  pop ebp
  pop edi
  pop esi
  pop ebx
  jmp SPREAD
]]

templates.oilSpread = [[
  cmp dword [OIL + 0x04], 0
  je FIRE
  push ebx
  push esi
  push edi
  push ebp
  mov eax, [esp + 0x14]
  mov [OIL + 0x4C], eax
  mov eax, [esp + 0x18]
  sar eax, 3
  mov [OIL + 0x50], eax
  mov eax, [esp + 0x1C]
  sar eax, 3
  mov [OIL + 0x54], eax
  mov dword [OIL + 0x98], -1
  xor ecx, ecx
.aim:
  cmp ecx, 32
  jge .aimed
  mov edx, ecx
  shl edx, 4
  add edx, AIMS
  mov eax, [edx]
  cmp eax, [OIL + 0x4C]
  jne .aimNext
  mov eax, [edx + 4]
  sub eax, [OIL + 0x50]
  add eax, 4
  cmp eax, 8
  ja .aimNext
  mov eax, [edx + 8]
  sub eax, [OIL + 0x54]
  add eax, 4
  cmp eax, 8
  ja .aimNext
  mov eax, [edx + 12]
  cmp dword [OIL + 0x98], -1
  je .aimTake
  cmp eax, [OIL + 0x9C]
  jl .aimNext
.aimTake:
  mov [OIL + 0x98], edx
  mov [OIL + 0x9C], eax
.aimNext:
  inc ecx
  jmp .aim
.aimed:
  mov edx, [OIL + 0x98]
  cmp edx, -1
  je .center
  mov eax, [edx + 4]
  mov [OIL + 0x50], eax
  mov eax, [edx + 8]
  mov [OIL + 0x54], eax
  mov dword [edx], 0
.center:
  mov eax, [OIL + 0x50]
  mov edx, [OIL + 0x54]
  call TILEAT
  test eax, eax
  jl .land
  call POURABLE
  test eax, eax
  jnz .landed
.land:
  mov ebx, 1
.lring:
  cmp ebx, 3
  jg .out
  mov dword [OIL + 0x48], 0
.lstep:
  lea eax, [ebx*8]
  cmp [OIL + 0x48], eax
  jge .lnext
  call RINGSTEP
  mov eax, [OIL + 0x50]
  add eax, [OIL + 0x40]
  mov edx, [OIL + 0x54]
  add edx, [OIL + 0x44]
  call TILEAT
  test eax, eax
  jl .lskip
  call POURABLE
  test eax, eax
  jz .lskip
  mov eax, [OIL + 0x40]
  add [OIL + 0x50], eax
  mov eax, [OIL + 0x44]
  add [OIL + 0x54], eax
  jmp .landed
.lskip:
  inc dword [OIL + 0x48]
  jmp .lstep
.lnext:
  inc ebx
  jmp .lring
.landed:
  inc dword [OIL + 0x10]
  mov dword [OIL + 0x14], 0
  mov dword [OIL + 0x18], 0
  mov dword [OIL + 0x1C], 0
  mov eax, [OIL + 0x50]
  mov edx, [OIL + 0x54]
  call TILEAT
  mov ecx, [OIL + 0x10]
  mov [STAMP + eax*4], ecx
  mov [QUEUE], eax
  mov ecx, [OIL + 0x50]
  mov [QUEUE + 4], ecx
  mov ecx, [OIL + 0x54]
  mov [QUEUE + 8], ecx
  mov dword [QUEUE + 12], 0
  mov dword [OIL + 0x14], 1
.pop:
  mov esi, [OIL + 0x18]
  cmp esi, [OIL + 0x14]
  jge .burn
  mov [OIL + 0x5C], esi
  mov byte [QFLAG + esi], 0
  inc dword [OIL + 0x18]
  shl esi, 4
  add esi, QUEUE
  xor ebx, ebx
.dir:
  cmp ebx, 4
  jge .pop
  mov edi, [esi + 4]
  add edi, [DIRS + ebx*8]
  mov ebp, [esi + 8]
  add ebp, [DIRS + ebx*8 + 4]
  inc ebx
  mov eax, edi
  mov edx, ebp
  call TILEAT
  test eax, eax
  jl .dir
  mov ecx, [OIL + 0x10]
  cmp [STAMP + eax*4], ecx
  je .dir
  mov edx, [esi]
  movzx ecx, byte [HEIGHT + edx]
  movzx edx, byte [HEIGHT + eax]
  sub ecx, edx
  jns .abs
  neg ecx
.abs:
  cmp ecx, 0x19
  jge .dir
  push eax
  call POURABLE
  test eax, eax
  pop eax
  jz .wall
  mov ecx, [OIL + 0x14]
  cmp ecx, [OIL + 0x08]
  jge .dir
  mov edx, [OIL + 0x10]
  mov [STAMP + eax*4], edx
  inc dword [OIL + 0x14]
  shl ecx, 4
  mov [QUEUE + ecx], eax
  mov [QUEUE + ecx + 4], edi
  mov [QUEUE + ecx + 8], ebp
  mov edx, [esi + 12]
  inc edx
  mov [QUEUE + ecx + 12], edx
  jmp .dir
.wall:
  mov edx, [OIL + 0x10]
  mov [STAMP + eax*4], edx
  movsx edx, word [BIDS + eax*2]
  test edx, edx
  jle .dir
  mov ecx, [OIL + 0x5C]
  mov byte [QFLAG + ecx], 1
  mov ecx, [OIL + 0x1C]
.seen:
  dec ecx
  js .new
  push ecx
  shl ecx, 4
  cmp [BLIST + ecx], edx
  pop ecx
  jne .seen
  jmp .dir
.new:
  mov ecx, [OIL + 0x1C]
  cmp ecx, 32
  jge .dir
  inc dword [OIL + 0x1C]
  push ecx
  shl ecx, 4
  mov [BLIST + ecx], edx
  mov [BLIST + ecx + 4], eax
  mov [BLIST + ecx + 8], edi
  mov [BLIST + ecx + 12], ebp
  pop ecx
  mov edx, [esi + 12]
  mov [BDEPTH + ecx*4], edx
  jmp .dir
.burn:
  mov eax, [OIL + 0x14]
  dec eax
  shl eax, 4
  mov eax, [QUEUE + eax + 12]
  mov [OIL + 0x58], eax
  xor esi, esi
.light:
  cmp esi, [OIL + 0x14]
  jge .damage
  mov edi, esi
  shl edi, 4
  mov ebx, 5
  test esi, esi
  jz .strength
  mov eax, [QUEUE + edi + 12]
  sub eax, REACH
  jl .lit
  xor edx, edx
  mov ecx, SEEDGAP
  div ecx
  test edx, edx
  jnz .lit
  mov ebx, [OIL + 0x58]
  sub ebx, [QUEUE + edi + 12]
  inc ebx
  cmp ebx, SEED
  jle .strength
  mov ebx, SEED
.strength:
  mov [OIL + 0x8C], ebx
  mov dword [OIL + 0x74], 0
  mov eax, [OIL + 0x4C]
  mov [OIL + 0x78], eax
  mov eax, [QUEUE + edi + 4]
  shl eax, 3
  add eax, 4
  mov [OIL + 0x7C], eax
  mov eax, [QUEUE + edi + 8]
  shl eax, 3
  add eax, 4
  mov [OIL + 0x80], eax
  mov eax, [QUEUE + edi]
  movzx eax, byte [HEIGHT + eax]
  add eax, 8
  mov [OIL + 0x84], eax
  mov eax, [QUEUE + edi + 12]
  imul eax, eax, STEP
  add eax, [TICKS]
  inc eax
  mov [OIL + 0x70], eax
  test esi, esi
  jz .now
  call ENQUEUE
  test eax, eax
  jnz .lit
.now:
  push dword [OIL + 0x8C]
  push dword [OIL + 0x84]
  push dword [OIL + 0x80]
  push dword [OIL + 0x7C]
  push dword [OIL + 0x78]
  test esi, esi
  jnz .seedNow
  call IGNITE
  jmp .fired
.seedNow:
  call OILFIRE
.fired:
  add esp, 0x14
.lit:
  inc esi
  jmp .light
.damage:
  cmp dword [OIL + 0x0C], 0
  je .out
  inc dword [OIL + 0x58]
  xor esi, esi
.hurt:
  cmp esi, [OIL + 0x1C]
  jge .out
  mov edi, esi
  shl edi, 4
  push dword [BLIST + edi]
  mov ecx, BSTATE
  call FLAMMABLE
  test eax, eax
  jz .skip
  cmp eax, 4
  je .skip
  mov eax, [BLIST + edi]
  imul eax, eax, 0x32C
  movzx eax, word [BMAXHP + eax]
  mov ecx, [OIL + 0x58]
  sub ecx, [BDEPTH + esi*4]
  jle .skip
  imul eax, ecx
  mov ecx, [OIL + 0x58]
  imul ecx, ecx, 3
  xor edx, edx
  div ecx
  test eax, eax
  jnz .hit
  mov eax, 1
.hit:
  mov [OIL + 0x8C], eax
  mov dword [OIL + 0x74], 1
  mov eax, [OIL + 0x4C]
  mov [OIL + 0x78], eax
  mov eax, [BLIST + edi + 4]
  mov [OIL + 0x7C], eax
  mov eax, [BLIST + edi + 8]
  mov [OIL + 0x80], eax
  mov eax, [BLIST + edi + 12]
  mov [OIL + 0x84], eax
  mov eax, [BDEPTH + esi*4]
  inc eax
  imul eax, eax, STEP
  add eax, [TICKS]
  inc eax
  mov [OIL + 0x70], eax
  call ENQUEUE
  test eax, eax
  jnz .skip
  push 0
  push 0
  push dword [OIL + 0x78]
  push 0
  push dword [OIL + 0x8C]
  push dword [OIL + 0x84]
  push dword [OIL + 0x80]
  push dword [OIL + 0x7C]
  mov ecx, TMS
  call DAMAGE
.skip:
  inc esi
  jmp .hurt
.out:
  pop ebp
  pop edi
  pop esi
  pop ebx
  ret
]]

-- enqueue: the event at [OIL+0x70] (8 dwords) into a free PEND slot. eax = 1 queued, 0 full.
templates.oilEnqueue = [[
  push esi
  push edi
  push ecx
  xor ecx, ecx
.find:
  cmp ecx, PENDMAX
  jge .full
  mov edi, ecx
  shl edi, 5
  add edi, PEND
  cmp dword [edi], 0
  je .put
  inc ecx
  jmp .find
.put:
  lea esi, [OIL + 0x70]
  mov ecx, 8
  cld
  rep movsd
  inc dword [OIL + 0x64]
  mov eax, 1
  jmp .out
.full:
  xor eax, eax
.out:
  pop ecx
  pop edi
  pop esi
  ret
]]

-- updateEntities, once a tick, before the game's own: the queued oil fire and building damage
-- that is due, so the oil runs outwards tile by tile (all dropped when the tick counter jumps - a
-- loaded game). Then GAME: the game's first six bytes, or the hook another module put there.
templates.oilTick = [[
  pushfd
  push eax
  push edx
  mov eax, [TICKS]
  mov edx, eax
  sub edx, [OIL + 0x68]
  mov [OIL + 0x68], eax
  mov [OIL + 0x6C], edx
  pop edx
  pop eax
  cmp dword [OIL + 0x64], 0
  je .game
  pushad
  mov ebx, [TICKS]
  cmp dword [OIL + 0x6C], 4000
  jb .run
  mov edi, PEND
  mov ecx, PENDMAX * 8
  xor eax, eax
  cld
  rep stosd
  mov dword [OIL + 0x64], 0
  jmp .done
.run:
  xor esi, esi
.event:
  cmp esi, PENDMAX
  jge .done
  mov edi, esi
  shl edi, 5
  add edi, PEND
  mov eax, [edi]
  test eax, eax
  jz .next
  cmp eax, ebx
  ja .next
  cmp dword [edi + 4], 0
  jne .damage
  push dword [edi + 24]
  push dword [edi + 20]
  push dword [edi + 16]
  push dword [edi + 12]
  push dword [edi + 8]
  call OILFIRE
  add esp, 0x14
  jmp .free
.damage:
  push 0
  push 0
  push dword [edi + 8]
  push 0
  push dword [edi + 24]
  push dword [edi + 20]
  push dword [edi + 16]
  push dword [edi + 12]
  mov ecx, TMS
  call DAMAGE
.free:
  mov dword [edi], 0
  dec dword [OIL + 0x64]
.next:
  inc esi
  jmp .event
.done:
  popad
.game:
  popfd
  jmp GAME
]]

-- updateEntities' first six bytes, then the rest of it.
templates.oilGame = [[
  push ecx
  push ebx
  push ebp
  push esi
  mov esi, ecx
  jmp RESUME
]]

---------------------------------------------------------------------------------------
-- Player catapults and trebuchets by stance (their idle code, where it would look for a unit
-- target; esi = unit * 0x490, ebx = unit). A pending order (5 / 0x16) or an order the player
-- gave (a unit, ground, a building, a wall, an object) keeps the game's code.
-- Stand ground: nothing. Defensive: buildings. Aggressive: units, then buildings.
-- Buildings come from this module's search, run through the AI's building search for the
-- engine marked in D + 0x18 this tick. Nothing found: lua may move it up toward its group.
---------------------------------------------------------------------------------------
templates.humanSiege = [[
  mov al, [esi + PENDING]
  cmp al, 5
  je .back
  cmp al, 0x16
  je .back
  movzx eax, word [esi + TARGETING]
  cmp eax, 4
  je .back
  cmp eax, 5
  je .back
  cmp eax, 9
  je .back
  cmp eax, 0x17
  je .back
  cmp eax, 0x22
  je .back
  movsx eax, word [esi + UTRIBE]
  test eax, eax
  jle .back
  imul eax, eax, TSTRIDE
  movzx eax, word [TRIBES + STANCE + eax]
  cmp eax, 1
  jb .none
  ja .units
.buildings:
  lea eax, [esi + US]
  mov [D + 0x18], eax
  mov eax, [TICKS]
  mov [D + 0x1C], eax
  push ebx
  mov ecx, US
  call HARASS
  mov dword [D + 0x18], 0
  test eax, eax
  jz .moveUp
  mov eax, AIFOUND
  jmp eax
.units:
  push ebx
  mov ecx, US
  call ACQ
  test eax, eax
  jz .buildings
  mov eax, FOUND
  jmp eax
.moveUp:
  cmp dword [D + 0x150], 0
  je .none
  pushad
  mov [D + 0x13C], ebx
  call LUA
  popad
.none:
  mov eax, NOTARGET
  jmp eax
.back:
  mov al, [esi + PENDING]
  mov ecx, BACK
  jmp ecx
]]

-- Player fire ballistas on aggressive without an order (5 / 9) take the AI's branch: units
-- close by, else a building. Otherwise the game's own code (the replaced compare).
templates.humanBallista = [[
  movsx eax, word [esi + UTRIBE]
  test eax, eax
  jle .orig
  imul eax, eax, TSTRIDE
  cmp word [TRIBES + STANCE + eax], 2
  jne .orig
  movzx eax, word [esi + TARGETING]
  cmp eax, 5
  je .orig
  cmp eax, 9
  je .orig
  mov eax, AIBRANCH
  jmp eax
.orig:
  ORIGINAL
  push BACK
  ret
]]

---------------------------------------------------------------------------------------
-- Player mangonels on stand ground: no shot of their own (esi = unit * 0x490). An order the
-- player gave (a unit, ground, a building, a wall, an object) keeps the game's code, which is
-- the replaced compare (Rebalancer sets its distance, so it is copied as it is).
---------------------------------------------------------------------------------------
templates.mangonelStance = [[
  movzx eax, word [esi + TARGETING]
  cmp eax, 4
  je .orig
  cmp eax, 5
  je .orig
  cmp eax, 9
  je .orig
  cmp eax, 0x17
  je .orig
  cmp eax, 0x22
  je .orig
  movsx eax, word [esi + UTRIBE]
  test eax, eax
  jle .orig
  imul eax, eax, TSTRIDE
  cmp word [TRIBES + STANCE + eax], 0
  jne .orig
  jmp NONE
.orig:
  ORIGINAL
  jle .acquire
  jmp CONT
.acquire:
  jmp ACQ
]]

-- The first hit on an undamaged wall knocks it down a step only when the hit does damage
-- (esi = damage). Replaces jne <no knock> / test [wall flags], 0x10000.
templates.spareWalls = [[
  jne .skip
  test esi, esi
  jle .skip
  ORIGINAL
  jmp RESUME
.skip:
  jmp SKIP
]]

-- In place of playWorkCommandSpeech (thiscall, one argument) after a "man the engine" click: at
-- a siege tower with no engineer selected, the soldiers answer with their move line.
templates.manSpeech = [[
  mov eax, [ENGINE]
  cmp eax, 1
  jl .work
  cmp eax, MAXUNITS
  jge .work
  imul eax, eax, 0x490
  cmp word [UNITS + 0x8E + eax], TOWER
  jne .work
  push edx
  mov edx, 1
.loop:
  cmp edx, MAXUNITS
  jge .move
  imul eax, edx, 0x490
  cmp word [UNITS + 0x34 + eax], 0
  je .next
  cmp word [UNITS + 0x8E + eax], ENGINEER
  jne .next
  cmp word [UNITS + 0x8C + eax], 2
  je .engineer
.next:
  inc edx
  jmp .loop
.engineer:
  pop edx
  jmp WORK
.move:
  pop edx
  jmp MOVE
.work:
  jmp WORK
]]

-- After engineers were sent to a siege tent (ebp = tent * 0x32C): if the tent is the local
-- player's and none of their engineers is still selected, the placement cursor ends.
templates.tentCheck = [[
  pushad
  movsx eax, word [ebp + OWNER]
  cmp eax, [CURPLAYER]
  jne .out
  cmp dword [SUBTYPE], 0
  je .out
  mov ecx, 1
.loop:
  cmp ecx, MAXUNITS
  jge .clear
  imul edx, ecx, 0x490
  cmp word [UNITS + 0x34 + edx], 0
  je .next
  cmp word [UNITS + 0x8E + edx], ENGINEER
  jne .next
  cmp word [UNITS + 0x8C + edx], 2
  je .out
.next:
  inc ecx
  jmp .loop
.clear:
  mov dword [SUBTYPE], 0
  mov dword [MODE2], 0
.out:
  popad
  ret
]]

templates.tentAll = [[
  call CHECK
  jmp BACK
]]

templates.tentLeft = [[
  call CHECK
  pop edi
  pop esi
  pop ebp
  mov eax, 1
  jmp BACK
]]

return templates
