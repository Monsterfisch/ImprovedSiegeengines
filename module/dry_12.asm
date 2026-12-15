use32
org 0x30000000
OIL = 0x30001400
push ecx
push edx
mov eax, [OIL + 0x48]
lea ecx, [ebx + ebx]
xor edx, edx
div ecx
sub edx, ebx
test eax, eax
jnz L_right
mov [OIL + 0x40], edx
neg ebx
mov [OIL + 0x44], ebx
neg ebx
jmp L_done
L_right:
cmp eax, 1
jne L_bottom
mov [OIL + 0x40], ebx
mov [OIL + 0x44], edx
jmp L_done
L_bottom:
neg edx
cmp eax, 2
jne L_left
mov [OIL + 0x40], edx
mov [OIL + 0x44], ebx
jmp L_done
L_left:
neg ebx
mov [OIL + 0x40], ebx
neg ebx
mov [OIL + 0x44], edx
L_done:
pop edx
pop ecx
ret
