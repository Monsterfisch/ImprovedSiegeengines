use32
org 0x30000000
FIRE_AT = 0x40518B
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
