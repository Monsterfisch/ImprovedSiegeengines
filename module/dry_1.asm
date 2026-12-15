use32
org 0x30000000
BSTATE = 0xF98A84
FLAGS = 0x268B868
CIVILIAN = 0x1000000
TEAMS = 0x1210188
BOWNER = 0xF98A8A
BTYPE = 0xF98A86
D = 0x30000300
ROWS = 0x2DCA800
HEALTH = 0x5B9458
OTHER = 0x2000000
BIDS = 0x27290B8
VALID = 0x2C42198
WOWNER = 0x27ED558
FORT = 0x30000510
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
L_row:
cmp ebp, [D + 0x30]
jg L_done
mov eax, [D + 0x24]
add eax, ebp
cmp eax, 400
jae L_nextRow
mov [D + 0x4C], eax
mov eax, ebp
imul eax, eax
cmp eax, [D + 0x38]
jl L_inRow
test ebp, ebp
jg L_done
jmp L_nextRow
L_inRow:
mov edx, [D + 0x34]
sub edx, eax
mov ecx, [D + 0x14]
L_wider:
lea edi, [ecx + 1]
imul edi, edi
cmp edi, edx
jg L_narrower
inc ecx
jmp L_wider
L_narrower:
mov edi, ecx
imul edi, edi
cmp edi, edx
jle L_width
dec ecx
jmp L_narrower
L_width:
mov [D + 0x14], ecx
mov edi, ecx
neg edi
L_col:
cmp edi, [D + 0x14]
jg L_nextRow
mov eax, edi
imul eax, eax
mov edx, ebp
imul edx, edx
add eax, edx
cmp eax, [D + 0x38]
jge L_nextCol
mov [D + 0x50], eax
mov ebx, [D + 0x20]
add ebx, edi
cmp ebx, 400
jae L_nextCol
mov ecx, [D + 0x4C]
imul ecx, ecx, 400
add ecx, ebx
cmp byte [VALID + ecx], 0
je L_nextCol
mov ecx, [D + 0x4C]
lea ecx, [ecx + ecx*2]
mov ecx, [ROWS + ecx*4]
add ecx, ebx
mov edx, [FLAGS + ecx*4]
test edx, 0x100
jz L_building
test edx, 2
jnz L_nextCol
mov dword [D + 0x54], 0
movzx eax, byte [WOWNER + ecx]
and eax, 7
inc eax
jmp L_owner
L_building:
test edx, 0x10000400
jz L_nextCol
movsx eax, word [BIDS + ecx*2]
test eax, eax
jle L_nextCol
imul eax, eax, 0x32C
cmp word [BSTATE + eax], 2
jne L_nextCol
movsx edx, word [BTYPE + eax]
cmp edx, 0
jl L_nextCol
cmp dword [HEALTH + edx*4], 0
je L_nextCol
cmp edx, 71
jb L_notKeepDoor
cmp edx, 73
jbe L_nextCol
L_notKeepDoor:
mov dword [D + 0x54], CIVILIAN
cmp edx, 511
ja L_civilian
cmp byte [FORT + edx], 0
je L_civilian
mov dword [D + 0x54], 0
L_civilian:
movsx eax, word [BOWNER + eax]
L_owner:
cmp eax, 1
jl L_nextCol
cmp eax, 8
jg L_nextCol
mov edx, [D + 0x2C]
test edx, edx
jz L_team
cmp eax, edx
je L_take
cmp dword [D + 0x1F8], 0
je L_nextCol
add dword [D + 0x54], OTHER
L_team:
cmp eax, [D + 0x28]
je L_nextCol
mov edx, [TEAMS + eax*4]
cmp edx, [D + 0x48]
je L_nextCol
L_take:
mov eax, [D + 0x50]
add eax, [D + 0x54]
cmp eax, [D + 0x38]
jge L_nextCol
mov [D + 0x38], eax
mov [D + 0x3C], ecx
mov [D + 0x40], ebx
mov eax, [D + 0x4C]
mov [D + 0x44], eax
L_nextCol:
inc edi
jmp L_col
L_nextRow:
inc ebp
jmp L_row
L_done:
xor eax, eax
cmp dword [D + 0x3C], 0
setne al
pop ebp
pop edi
pop esi
pop ebx
ret
