use32
org 0x30000000
U_UID = 0x145D0D4
PSTRIDE = 0x39F4
U_TYPE = 0x145D0CA
PLORD = 0x11F0C30
PLORDUID = 0x11F0C34
U_STATE = 0x145D0C8
LORDTYPE = 0x37
cmp eax, 1
jl L_none
cmp eax, 8
jg L_none
push edx
push ecx
mov edx, eax
imul edx, edx, PSTRIDE
mov ecx, [PLORD + edx]
test ecx, ecx
jle L_dead
imul ecx, ecx, 0x490
cmp word [U_STATE + ecx], 2
jne L_dead
cmp word [U_TYPE + ecx], LORDTYPE
jne L_dead
mov ecx, [U_UID + ecx]
cmp ecx, [PLORDUID + edx]
jne L_dead
pop ecx
pop edx
ret
L_dead:
pop ecx
pop edx
L_none:
xor eax, eax
ret
