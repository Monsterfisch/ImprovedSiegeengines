use32
org 0x30000000
OIL = 0x30001980
PCT = 0x32
MAXUNITS = 0x2710
UNITMAP = 0x2763EE8
UNITS = 0x145D03C
SPREAD = 0x30059F70
TILEAT = 0x300010D0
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
L_row:
mov dword [OIL + 0xAC], -1
L_col:
mov eax, [OIL + 0xA0]
add eax, [OIL + 0xAC]
mov edx, [OIL + 0xA4]
add edx, [OIL + 0xA8]
call TILEAT
test eax, eax
jl L_nextTile
movzx esi, word [UNITMAP + eax*2]
mov ebp, 64
L_unit:
test esi, esi
jz L_nextTile
cmp esi, MAXUNITS
jae L_nextTile
dec ebp
jz L_nextTile
imul edi, esi, 0x490
movzx esi, word [UNITS + 0x2A2 + edi]
cmp word [UNITS + 0x8C + edi], 2
jne L_unit
cmp word [UNITS + 0x2A0 + edi], 0
jne L_unit
cmp word [UNITS + 0xBC + edi], 0x10
jg L_unit
mov ax, [UNITS + 0x96 + edi]
cmp ax, [esp + 0x14]
je L_unit
mov ecx, [UNITS + 0x3CC + edi]
test ecx, ecx
jle L_unit
mov eax, ecx
imul eax, eax, PCT
cdq
mov ecx, 100
idiv ecx
test eax, eax
jg L_hurt
mov eax, 1
L_hurt:
sub [UNITS + 0x3C8 + edi], eax
jg L_wounded
mov dword [UNITS + 0x3C8 + edi], 0
mov word [UNITS + 0x2A0 + edi], 1
mov dword [UNITS + 0x2B0 + edi], 0
mov word [UNITS + 0x2C0 + edi], 0x73
mov word [UNITS + 0xF6 + edi], 1
mov ax, [esp + 0x14]
mov [UNITS + 0x400 + edi], ax
mov word [UNITS + 0x2D4 + edi], 0
mov word [UNITS + 0x38 + edi], 0
jmp L_unit
L_wounded:
mov eax, [UNITS + 0x3C8 + edi]
imul eax, eax, 100
cdq
idiv dword [UNITS + 0x3CC + edi]
mov [UNITS + 0x2D4 + edi], ax
cdq
mov ecx, 10
idiv ecx
mov [UNITS + 0x38 + edi], ax
jmp L_unit
L_nextTile:
inc dword [OIL + 0xAC]
cmp dword [OIL + 0xAC], 1
jle L_col
inc dword [OIL + 0xA8]
cmp dword [OIL + 0xA8], 1
jle L_row
pop ebp
pop edi
pop esi
pop ebx
jmp SPREAD
