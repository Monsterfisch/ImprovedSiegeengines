use32
org 0x30000000
SFXSTATE = 0xF22980
POURSOUND = 0x449FF0
IGNITE = 0x300595B0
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
