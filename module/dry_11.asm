use32
org 0x30000000
BTYPE = 0xF98A86
FLAGS = 0x268B868
BIDS = 0x27290B8
push edx
mov edx, [FLAGS + eax*4]
test edx, 0x10300131
jnz L_no
movsx edx, word [BIDS + eax*2]
test edx, edx
jz L_yes
imul edx, edx, 0x32C
movzx edx, word [BTYPE + edx]
cmp edx, 0x32
je L_yes
cmp edx, 0x43
je L_yes
cmp edx, 0x55
je L_yes
L_no:
xor eax, eax
pop edx
ret
L_yes:
mov eax, 1
pop edx
ret
