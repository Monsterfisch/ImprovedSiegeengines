use32
org 0x30000000
ROWS = 0x2DCA800
VALID = 0x2C42198
cmp eax, 400
jae L_bad
cmp edx, 400
jae L_bad
push ecx
mov ecx, edx
imul ecx, ecx, 400
add ecx, eax
cmp byte [VALID + ecx], 0
pop ecx
je L_bad
lea edx, [edx + edx*2]
add eax, [ROWS + edx*4]
ret
L_bad:
or eax, -1
ret
