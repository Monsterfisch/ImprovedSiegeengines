use32
org 0x30000000
BPOSX = 0xF98AA2
HARASS = 0x53D450
U_TYPE = 0x145D0CA
U_ENEMY = 0x145D2E2
LOGIC = 0x30000000
BUIDS = 0xF98A8C
U_COOLDOWN = 0x145D3F8
ORIGINALS = 0x30000AA0
US = 0x145CA28
PSTRIDE = 0x39F4
AIMING = 0x8
MANNED = 0x145D3F0
CURRENT = 0xEE1448
U_TARGETING = 0x145D3D8
U_TARGETP = 0x145D46E
TICKS = 0x120F71C
U_TARGET = 0x145D372
LAST = 0x28
U_SHOT = 0x145D380
STOP = 0x52F490
D = 0x30000300
FINDBUILDING = 0x419EC0
U_OWNER = 0x145D0D2
BPOSY = 0xF98AA4
RADIUSAT = 0x578222
U_BUID = 0x145D3DC
SEARCHING = 0x3
SEARCH = 0x30000720
LIVE = 0x30000830
BS = 0xF989A0
RANGE = 0x30000060
ACQUIRE = 0x54B4F0
AITYPE = 0x11F0D38
U_Y = 0x145D102
BUILDINGTARGET = 0x9
BSTATE = 0xF98A84
BALLISTA = 0x4D
EVERY = 0xF
MANNEDBY = 0x2
U_ORDER = 0x145D2FC
BSIZE = 0xF98AAC
U_X = 0x145D100
FIRST = 0x27
GATEAT = 0x5781E9
mov dword [D + 0x58], 0
cmp dword [D + 0x00], 0
je L_go
mov eax, [CURRENT]
mov edx, [TICKS]
add edx, eax
test edx, EVERY
jnz L_go
imul ecx, eax, 0x490
movzx edx, word [U_ORDER + ecx]
cmp edx, 1
je L_walking
cmp edx, 0x65
je L_walking
cmp edx, 9
jne L_go
L_walking:
movsx edx, word [U_OWNER + ecx]
cmp edx, 1
jl L_go
cmp edx, 8
jg L_go
imul edx, edx, PSTRIDE
mov edx, [AITYPE + edx]
cmp byte [LOGIC + edx], 0
je L_go
movsx edx, word [U_TYPE + ecx]
pushad
if defined ACQUIRE
cmp edx, BALLISTA
je L_ballista
end if
cmp edx, FIRST
jl L_none
cmp edx, LAST
jg L_none
mov eax, [RANGE + edx*4]
sub eax, 2
jle L_none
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
jz L_none
call L_halt
add eax, US
mov [D + 0x58], eax
mov eax, [TICKS]
mov [D + 0x5C], eax
L_none:
popad
L_go:
mov eax, [CURRENT]
imul eax, eax, 0x490
movsx eax, word [U_TYPE + eax]
jmp dword [ORIGINALS + eax*4]
L_halt:
push dword [CURRENT]
mov ecx, US
call STOP
mov eax, [CURRENT]
imul eax, eax, 0x490
mov word [U_ORDER + eax], 0
mov dword [U_COOLDOWN + eax], 0
ret
if defined ACQUIRE
L_ballista:
mov esi, ecx
cmp word [MANNED + esi], MANNEDBY
jne L_none
movsx eax, word [U_ENEMY + esi]
movsx edx, word [GATEAT]
cmp eax, edx
jg L_building
movzx ebx, word [U_TARGETING + esi]
mov word [U_TARGETING + esi], SEARCHING
push dword [CURRENT]
mov ecx, US
call ACQUIRE
test eax, eax
jnz L_aimUnit
mov [U_TARGETING + esi], bx
L_building:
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
jz L_none
mov edi, eax
imul ebx, eax, 0x32C
cmp word [BSTATE + ebx], 2
jne L_none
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
jg L_none
call L_idleOnce
mov word [U_TARGETING + eax], BUILDINGTARGET
mov [U_TARGET + eax], di
mov ecx, [BUIDS + ebx]
mov [U_BUID + eax], ecx
mov word [U_SHOT + eax], 0xFFFF
push dword [CURRENT]
mov ecx, US
call HARASS
test eax, eax
jz L_done
mov eax, [CURRENT]
imul eax, eax, 0x490
mov word [U_ORDER + eax], AIMING
jmp L_done
L_aimUnit:
call L_idleOnce
mov word [U_ORDER + eax], AIMING
L_done:
popad
ret
L_idleOnce:
call L_halt
mov dword [U_COOLDOWN + eax], 0xFFFFFFFF
movsx eax, word [U_TYPE + eax]
call dword [ORIGINALS + eax*4]
mov eax, [CURRENT]
imul eax, eax, 0x490
ret
end if
