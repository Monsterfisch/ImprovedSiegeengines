use32
org 0x30000000
PENDING = 0x145D401
BACK = 0x568859
AIFOUND = 0x568833
ACQ = 0x54B4F0
FOUND = 0x568882
TRIBES = 0x1F9AFC0
D = 0x30000300
TICKS = 0x120F71C
US = 0x145CA28
TSTRIDE = 0x688
UTRIBE = 0x145D314
STANCE = 0x634
HARASS = 0x53D450
NOTARGET = 0x5688FB
LUA = 0x30000D00
mov al, [esi + PENDING]
cmp al, 5
je L_back
cmp al, 0x16
je L_back
movsx eax, word [esi + UTRIBE]
test eax, eax
jle L_back
imul eax, eax, TSTRIDE
movzx eax, word [TRIBES + STANCE + eax]
cmp eax, 1
jb L_none
ja L_units
L_buildings:
lea eax, [esi + US]
mov [D + 0x18], eax
mov eax, [TICKS]
mov [D + 0x1C], eax
push ebx
mov ecx, US
call HARASS
mov dword [D + 0x18], 0
test eax, eax
jz L_moveUp
mov eax, AIFOUND
jmp eax
L_units:
push ebx
mov ecx, US
call ACQ
test eax, eax
jz L_buildings
mov eax, FOUND
jmp eax
L_moveUp:
cmp dword [D + 0x150], 0
je L_none
pushad
mov [D + 0x13C], ebx
call LUA
popad
L_none:
mov eax, NOTARGET
jmp eax
L_back:
mov al, [esi + PENDING]
mov ecx, BACK
jmp ecx
