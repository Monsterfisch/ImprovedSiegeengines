use32
org 0x30000000
AIBRANCH = 0x5781D9
BACK = 0x5782B3
TARGETING = 0x145D3D8
STANCE = 0x634
UTRIBE = 0x145D314
TSTRIDE = 0x688
TRIBES = 0x1F9AFC0
movsx eax, word [esi + UTRIBE]
test eax, eax
jle L_orig
imul eax, eax, TSTRIDE
cmp word [TRIBES + STANCE + eax], 2
jne L_orig
movzx eax, word [esi + TARGETING]
cmp eax, 5
je L_orig
cmp eax, 9
je L_orig
mov eax, AIBRANCH
jmp eax
L_orig:
db 0x66,0x81,0xBE,0xE2,0xD2,0x45,0x01,0xB0,0x01
push BACK
ret
