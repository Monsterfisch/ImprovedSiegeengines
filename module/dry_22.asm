use32
org 0x30000000
DIRS = 0x30001A90
BIDS = 0x27290B8
FLAMMABLE = 0x410930
OILFIRE = 0x30059C40
QFLAG = 0x300515E0
AIMS = 0x300516F0
HEIGHT = 0x27C6138
REACH = 0x5
STEP = 0x3
BLIST = 0x30002AF0
IGNITE = 0x30059B30
SEEDGAP = 0x5
SEED = 0x5
BMAXHP = 0xF98AC2
FIRE = 0x405140
TILEAT = 0x300010D0
TICKS = 0x120F71C
STAMP = 0x30002D90
TMS = 0x2526708
POURABLE = 0x30059910
BDEPTH = 0x30002D00
ENQUEUE = 0x30059D50
OIL = 0x30001980
QUEUE = 0x30001AE0
BSTATE = 0xF989A0
RINGSTEP = 0x30059A20
DAMAGE = 0x516F00
cmp dword [OIL + 0x04], 0
je FIRE
push ebx
push esi
push edi
push ebp
mov eax, [esp + 0x14]
mov [OIL + 0x4C], eax
mov eax, [esp + 0x18]
sar eax, 3
mov [OIL + 0x50], eax
mov eax, [esp + 0x1C]
sar eax, 3
mov [OIL + 0x54], eax
mov dword [OIL + 0x98], -1
xor ecx, ecx
L_aim:
cmp ecx, 32
jge L_aimed
mov edx, ecx
shl edx, 4
add edx, AIMS
mov eax, [edx]
cmp eax, [OIL + 0x4C]
jne L_aimNext
mov eax, [edx + 4]
sub eax, [OIL + 0x50]
add eax, 4
cmp eax, 8
ja L_aimNext
mov eax, [edx + 8]
sub eax, [OIL + 0x54]
add eax, 4
cmp eax, 8
ja L_aimNext
mov eax, [edx + 12]
cmp dword [OIL + 0x98], -1
je L_aimTake
cmp eax, [OIL + 0x9C]
jl L_aimNext
L_aimTake:
mov [OIL + 0x98], edx
mov [OIL + 0x9C], eax
L_aimNext:
inc ecx
jmp L_aim
L_aimed:
mov edx, [OIL + 0x98]
cmp edx, -1
je L_center
mov eax, [edx + 4]
mov [OIL + 0x50], eax
mov eax, [edx + 8]
mov [OIL + 0x54], eax
mov dword [edx], 0
L_center:
mov eax, [OIL + 0x50]
mov edx, [OIL + 0x54]
call TILEAT
test eax, eax
jl L_land
call POURABLE
test eax, eax
jnz L_landed
L_land:
mov ebx, 1
L_lring:
cmp ebx, 3
jg L_out
mov dword [OIL + 0x48], 0
L_lstep:
lea eax, [ebx*8]
cmp [OIL + 0x48], eax
jge L_lnext
call RINGSTEP
mov eax, [OIL + 0x50]
add eax, [OIL + 0x40]
mov edx, [OIL + 0x54]
add edx, [OIL + 0x44]
call TILEAT
test eax, eax
jl L_lskip
call POURABLE
test eax, eax
jz L_lskip
mov eax, [OIL + 0x40]
add [OIL + 0x50], eax
mov eax, [OIL + 0x44]
add [OIL + 0x54], eax
jmp L_landed
L_lskip:
inc dword [OIL + 0x48]
jmp L_lstep
L_lnext:
inc ebx
jmp L_lring
L_landed:
inc dword [OIL + 0x10]
mov dword [OIL + 0x14], 0
mov dword [OIL + 0x18], 0
mov dword [OIL + 0x1C], 0
mov eax, [OIL + 0x50]
mov edx, [OIL + 0x54]
call TILEAT
mov ecx, [OIL + 0x10]
mov [STAMP + eax*4], ecx
mov [QUEUE], eax
mov ecx, [OIL + 0x50]
mov [QUEUE + 4], ecx
mov ecx, [OIL + 0x54]
mov [QUEUE + 8], ecx
mov dword [QUEUE + 12], 0
mov dword [OIL + 0x14], 1
L_pop:
mov esi, [OIL + 0x18]
cmp esi, [OIL + 0x14]
jge L_burn
mov [OIL + 0x5C], esi
mov byte [QFLAG + esi], 0
inc dword [OIL + 0x18]
shl esi, 4
add esi, QUEUE
xor ebx, ebx
L_dir:
cmp ebx, 4
jge L_pop
mov edi, [esi + 4]
add edi, [DIRS + ebx*8]
mov ebp, [esi + 8]
add ebp, [DIRS + ebx*8 + 4]
inc ebx
mov eax, edi
mov edx, ebp
call TILEAT
test eax, eax
jl L_dir
mov ecx, [OIL + 0x10]
cmp [STAMP + eax*4], ecx
je L_dir
mov edx, [esi]
movzx ecx, byte [HEIGHT + edx]
movzx edx, byte [HEIGHT + eax]
sub ecx, edx
jns L_abs
neg ecx
L_abs:
cmp ecx, 0x19
jge L_dir
push eax
call POURABLE
test eax, eax
pop eax
jz L_wall
mov ecx, [OIL + 0x14]
cmp ecx, [OIL + 0x08]
jge L_dir
mov edx, [OIL + 0x10]
mov [STAMP + eax*4], edx
inc dword [OIL + 0x14]
shl ecx, 4
mov [QUEUE + ecx], eax
mov [QUEUE + ecx + 4], edi
mov [QUEUE + ecx + 8], ebp
mov edx, [esi + 12]
inc edx
mov [QUEUE + ecx + 12], edx
jmp L_dir
L_wall:
mov edx, [OIL + 0x10]
mov [STAMP + eax*4], edx
movsx edx, word [BIDS + eax*2]
test edx, edx
jle L_dir
mov ecx, [OIL + 0x5C]
mov byte [QFLAG + ecx], 1
mov ecx, [OIL + 0x1C]
L_seen:
dec ecx
js L_new
push ecx
shl ecx, 4
cmp [BLIST + ecx], edx
pop ecx
jne L_seen
jmp L_dir
L_new:
mov ecx, [OIL + 0x1C]
cmp ecx, 32
jge L_dir
inc dword [OIL + 0x1C]
push ecx
shl ecx, 4
mov [BLIST + ecx], edx
mov [BLIST + ecx + 4], eax
mov [BLIST + ecx + 8], edi
mov [BLIST + ecx + 12], ebp
pop ecx
mov edx, [esi + 12]
mov [BDEPTH + ecx*4], edx
jmp L_dir
L_burn:
mov eax, [OIL + 0x14]
dec eax
shl eax, 4
mov eax, [QUEUE + eax + 12]
mov [OIL + 0x58], eax
xor esi, esi
L_light:
cmp esi, [OIL + 0x14]
jge L_damage
mov edi, esi
shl edi, 4
mov ebx, 5
test esi, esi
jz L_strength
mov eax, [QUEUE + edi + 12]
sub eax, REACH
jl L_lit
xor edx, edx
mov ecx, SEEDGAP
div ecx
test edx, edx
jnz L_lit
mov ebx, [OIL + 0x58]
sub ebx, [QUEUE + edi + 12]
inc ebx
cmp ebx, SEED
jle L_strength
mov ebx, SEED
L_strength:
mov [OIL + 0x8C], ebx
mov dword [OIL + 0x74], 0
mov eax, [OIL + 0x4C]
mov [OIL + 0x78], eax
mov eax, [QUEUE + edi + 4]
shl eax, 3
add eax, 4
mov [OIL + 0x7C], eax
mov eax, [QUEUE + edi + 8]
shl eax, 3
add eax, 4
mov [OIL + 0x80], eax
mov eax, [QUEUE + edi]
movzx eax, byte [HEIGHT + eax]
add eax, 8
mov [OIL + 0x84], eax
mov eax, [QUEUE + edi + 12]
imul eax, eax, STEP
add eax, [TICKS]
inc eax
mov [OIL + 0x70], eax
test esi, esi
jz L_now
call ENQUEUE
test eax, eax
jnz L_lit
L_now:
push dword [OIL + 0x8C]
push dword [OIL + 0x84]
push dword [OIL + 0x80]
push dword [OIL + 0x7C]
push dword [OIL + 0x78]
test esi, esi
jnz L_seedNow
call IGNITE
jmp L_fired
L_seedNow:
call OILFIRE
L_fired:
add esp, 0x14
L_lit:
inc esi
jmp L_light
L_damage:
cmp dword [OIL + 0x0C], 0
je L_out
inc dword [OIL + 0x58]
xor esi, esi
L_hurt:
cmp esi, [OIL + 0x1C]
jge L_out
mov edi, esi
shl edi, 4
push dword [BLIST + edi]
mov ecx, BSTATE
call FLAMMABLE
test eax, eax
jz L_skip
cmp eax, 4
je L_skip
mov eax, [BLIST + edi]
imul eax, eax, 0x32C
movzx eax, word [BMAXHP + eax]
mov ecx, [OIL + 0x58]
sub ecx, [BDEPTH + esi*4]
jle L_skip
imul eax, ecx
mov ecx, [OIL + 0x58]
imul ecx, ecx, 3
xor edx, edx
div ecx
test eax, eax
jnz L_hit
mov eax, 1
L_hit:
mov [OIL + 0x8C], eax
mov dword [OIL + 0x74], 1
mov eax, [OIL + 0x4C]
mov [OIL + 0x78], eax
mov eax, [BLIST + edi + 4]
mov [OIL + 0x7C], eax
mov eax, [BLIST + edi + 8]
mov [OIL + 0x80], eax
mov eax, [BLIST + edi + 12]
mov [OIL + 0x84], eax
mov eax, [BDEPTH + esi*4]
inc eax
imul eax, eax, STEP
add eax, [TICKS]
inc eax
mov [OIL + 0x70], eax
call ENQUEUE
test eax, eax
jnz L_skip
push 0
push 0
push dword [OIL + 0x78]
push 0
push dword [OIL + 0x8C]
push dword [OIL + 0x84]
push dword [OIL + 0x80]
push dword [OIL + 0x7C]
mov ecx, TMS
call DAMAGE
L_skip:
inc esi
jmp L_hurt
L_out:
pop ebp
pop edi
pop esi
pop ebx
ret
