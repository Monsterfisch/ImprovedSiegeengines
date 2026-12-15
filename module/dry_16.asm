use32
org 0x30000000
SPEECH = 0x44B440
RINGSTEP = 0x300594A0
OIL = 0x30001400
UNITS = 0x145D03C
TICKS = 0x120F71C
AIMS = 0x30051170
TILEAT = 0x300010D0
POURABLE = 0x30059390
SFX = 0xF22980
CURPLAYER = 0x24BAADC
push ebx
push esi
push edi
push ebp
mov esi, [esp + 0x14]
imul esi, esi, 0x490
add esi, UNITS
movsx eax, word [esi + 0x3E8]
mov [OIL + 0x20], eax
movsx eax, word [esi + 0x3EA]
mov [OIL + 0x24], eax
movsx eax, word [esi + 0xC4]
mov [OIL + 0x28], eax
movsx eax, word [esi + 0xC6]
mov [OIL + 0x2C], eax
mov eax, [OIL + 0x20]
mov edx, [OIL + 0x24]
call TILEAT
test eax, eax
jl L_search
call POURABLE
test eax, eax
jnz L_ok
L_search:
cmp word [esi + 0x39C], 0x19
je L_quiet
mov eax, [OIL + 0x20]
sub eax, [OIL + 0x28]
mov [OIL + 0x30], eax
imul eax, eax
mov ecx, [OIL + 0x24]
sub ecx, [OIL + 0x2C]
mov [OIL + 0x34], ecx
imul ecx, ecx
add eax, ecx
mov [OIL + 0x38], eax
cmp eax, 1600
jg L_refuse
mov ebx, 1
L_ring:
cmp ebx, 4
jg L_refuse
mov dword [OIL + 0x48], 0
L_step:
lea eax, [ebx*8]
cmp [OIL + 0x48], eax
jge L_nextRing
call RINGSTEP
mov edi, [OIL + 0x20]
add edi, [OIL + 0x40]
mov ebp, [OIL + 0x24]
add ebp, [OIL + 0x44]
mov eax, edi
mov edx, ebp
call TILEAT
test eax, eax
jl L_next
call POURABLE
test eax, eax
jz L_next
mov eax, edi
sub eax, [OIL + 0x28]
mov ecx, ebp
sub ecx, [OIL + 0x2C]
mov edx, eax
imul edx, [OIL + 0x30]
push ecx
imul ecx, [OIL + 0x34]
add edx, ecx
pop ecx
test edx, edx
jle L_next
imul eax, eax
imul ecx, ecx
add eax, ecx
imul edx, edx
add edx, edx
mov ecx, eax
imul ecx, [OIL + 0x38]
cmp edx, ecx
jl L_next
shl eax, 2
mov ecx, [OIL + 0x38]
lea ecx, [ecx + ecx*4 + 64]
cmp eax, ecx
jg L_next
mov [esi + 0x3E8], di
mov [esi + 0x3EA], bp
jmp L_ok
L_next:
inc dword [OIL + 0x48]
jmp L_step
L_nextRing:
inc ebx
jmp L_ring
L_refuse:
movsx eax, word [esi + 0x96]
cmp eax, [CURPLAYER]
jne L_quiet
push 9
push 30
mov ecx, SFX
call SPEECH
L_quiet:
mov word [esi + 0x2C0], 0xB
mov word [esi + 0x39C], 0
mov dword [esi + 0x2B0], 0
xor eax, eax
jmp L_out
L_ok:
mov eax, [OIL + 0x94]
inc dword [OIL + 0x94]
and eax, 31
shl eax, 4
add eax, AIMS
movsx ecx, word [esi + 0x96]
mov [eax], ecx
movsx ecx, word [esi + 0x3E8]
mov [eax + 4], ecx
movsx ecx, word [esi + 0x3EA]
mov [eax + 8], ecx
mov ecx, [TICKS]
mov [eax + 12], ecx
mov eax, 1
L_out:
pop ebp
pop edi
pop esi
pop ebx
ret 4
