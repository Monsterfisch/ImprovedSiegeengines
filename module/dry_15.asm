use32
org 0x30000000
OIL = 0x30001400
PEND = 0x30051380
PENDMAX = 0x400
push esi
push edi
push ecx
xor ecx, ecx
L_find:
cmp ecx, PENDMAX
jge L_full
mov edi, ecx
shl edi, 5
add edi, PEND
cmp dword [edi], 0
je L_put
inc ecx
jmp L_find
L_put:
lea esi, [OIL + 0x70]
mov ecx, 8
cld
rep movsd
inc dword [OIL + 0x64]
mov eax, 1
jmp L_out
L_full:
xor eax, eax
L_out:
pop ecx
pop edi
pop esi
ret
