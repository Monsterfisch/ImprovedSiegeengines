use32
org 0x30000000
ALG_Y = 0x13903E8
FLAGS = 0x268B868
SEARCH = 0x30000720
DIRSTATE = 0xEE283C
LIVE = 0x30000830
ALG_X = 0x13903E4
LOGIC = 0x30000000
RANGE = 0x30000060
ORIENT = 0x46CC00
PSTRIDE = 0x39F4
BIDS = 0x27290B8
PICKS = 0x0
PICKED = 0x30000300
RESUME = 0x53D610
AIM_BUILDING = 0x53D51F
AITYPE = 0x2300
BUIDS = 0xF98A8C
PICKLOG = 0x30000940
ALG_TILE = 0x13903EC
SHOOT = 0x53D756
MAPORIENT = 0x2A7AFA4
US = 0x145CA28
D = 0x30000300
TICKS = 0x120F71C
ALG_ORIENT = 0xEE284C
PLAYERS = 0x11EEA38
cmp dword [D + 0x00], 0
je L_vanilla
cmp ecx, 2
je L_go
cmp ecx, 3
jne L_vanilla
L_go:
pushad
cmp esi, [D + 0x18]
jne L_logic
mov eax, [TICKS]
cmp eax, [D + 0x1C]
jne L_logic
mov dword [D + 0x18], 0
mov dword [D + 0x58], 0
mov [D + 0x28], ebp
mov eax, [RANGE + ecx*4 + 37*4]
sub eax, 2
jle L_none
mov [D + 0x30], eax
movsx eax, word [esi + 0x6D8]
mov [D + 0x20], eax
movsx eax, word [esi + 0x6DA]
mov [D + 0x24], eax
mov dword [D + 0x2C], 0
call SEARCH
test eax, eax
jz L_none
jmp L_found
L_logic:
imul eax, ebp, PSTRIDE
mov eax, [PLAYERS + eax + AITYPE]
cmp byte [LOGIC + eax], 0
je L_none
cmp esi, [D + 0x58]
jne L_search
mov eax, [TICKS]
cmp eax, [D + 0x5C]
jne L_search
mov dword [D + 0x58], 0
jmp L_found
L_search:
mov dword [D + 0x58], 0
mov [D + 0x28], ebp
mov eax, [RANGE + ecx*4 + 37*4]
sub eax, 2
jle L_none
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
jz L_none
L_found:
cmp dword [D + 0x1F0], 0
je L_noLog
mov eax, esi
sub eax, US
xor edx, edx
mov ecx, 0x490
div ecx
cmp eax, PICKS
jae L_log
mov edx, [D + 0x3C]
cmp [PICKED + eax*4], edx
je L_noLog
mov [PICKED + eax*4], edx
L_log:
mov [D + 0x1F4], esi
call PICKLOG
L_noLog:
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
jnz L_tile
movsx eax, word [BIDS + ecx*2]
test eax, eax
jle L_tile
mov [esi + 0x94A], ax
imul eax, eax, 0x32C
mov eax, [BUIDS + eax]
mov [esi + 0x9B4], eax
mov [esi + 0x9D0], ecx
popad
jmp AIM_BUILDING
L_tile:
popad
jmp SHOOT
L_none:
popad
L_vanilla:
mov ebx, 0x15
jmp RESUME
