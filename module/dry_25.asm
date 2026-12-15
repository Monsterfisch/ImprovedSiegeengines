use32
org 0x30000000
OIL = 0x30001980
TICKS = 0x120F71C
TMS = 0x2526708
PENDMAX = 0x400
GAME = 0x30001870
PEND = 0x30051900
DAMAGE = 0x516F00
OILFIRE = 0x30059C40
pushfd
push eax
push edx
mov eax, [TICKS]
mov edx, eax
sub edx, [OIL + 0x68]
mov [OIL + 0x68], eax
mov [OIL + 0x6C], edx
pop edx
pop eax
cmp dword [OIL + 0x64], 0
je L_game
pushad
mov ebx, [TICKS]
cmp dword [OIL + 0x6C], 4000
jb L_run
mov edi, PEND
mov ecx, PENDMAX * 8
xor eax, eax
cld
rep stosd
mov dword [OIL + 0x64], 0
jmp L_done
L_run:
xor esi, esi
L_event:
cmp esi, PENDMAX
jge L_done
mov edi, esi
shl edi, 5
add edi, PEND
mov eax, [edi]
test eax, eax
jz L_next
cmp eax, ebx
ja L_next
cmp dword [edi + 4], 0
jne L_damage
push dword [edi + 24]
push dword [edi + 20]
push dword [edi + 16]
push dword [edi + 12]
push dword [edi + 8]
call OILFIRE
add esp, 0x14
jmp L_free
L_damage:
push 0
push 0
push dword [edi + 8]
push 0
push dword [edi + 24]
push dword [edi + 20]
push dword [edi + 16]
push dword [edi + 12]
mov ecx, TMS
call DAMAGE
L_free:
mov dword [edi], 0
dec dword [OIL + 0x64]
L_next:
inc esi
jmp L_event
L_done:
popad
L_game:
popfd
jmp GAME
