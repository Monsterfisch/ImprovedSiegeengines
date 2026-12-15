use32
org 0x30000000
DAMAGE = 0xA
PIT = 0x43
BS = 0xF989A0
BSTATE = 0xF98A84
BTYPE = 0xF98A86
RESUME = 0x545769
UNITS = 0x145D03C
DELETE = 0x4218A0
BIDS = 0x27290B8
TILEAT = 0x300010D0
BRUBBLE = 0xF98A78
pushad
xor ebp, ebp
push -1
L_row:
push -1
L_column:
movsx eax, word [UNITS + 0xC4 + edi]
add eax, [esp]
movsx edx, word [UNITS + 0xC6 + edi]
add edx, [esp + 4]
call TILEAT
test eax, eax
jl L_next
movsx eax, word [BIDS + eax*2]
test eax, eax
jle L_next
imul ecx, eax, 0x32C
cmp word [BTYPE + ecx], PIT
jne L_next
mov word [BSTATE + ecx], 3
mov word [BRUBBLE + ecx], 0
push eax
mov ecx, BS
call DELETE
inc ebp
L_next:
inc dword [esp]
cmp dword [esp], 1
jle L_column
add esp, 4
inc dword [esp]
cmp dword [esp], 1
jle L_row
add esp, 4
test ebp, ebp
jz L_done
mov eax, [UNITS + 0x3CC + edi]
imul eax, ebp
imul eax, eax, DAMAGE
mov ecx, 100
cdq
idiv ecx
mov edx, [UNITS + 0x3C8 + edi]
sub edx, eax
cmp edx, 1
jge L_store
mov edx, 1
L_store:
mov [UNITS + 0x3C8 + edi], edx
L_done:
popad
movsx ecx, word [UNITS + 0xC6 + edi]
movsx edx, word [UNITS + 0xC4 + edi]
jmp RESUME
