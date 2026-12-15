use32
org 0x30000000
DEPOSIT = 0x145D3C4
EPILOGUE = 0x5660A0
OIL = 0x30001400
RESUME = 0x566027
OILAIM = 0x300598E0
cmp dword [OIL + 0x00], 0
je L_pour
push eax
push edx
push edx
call OILAIM
test eax, eax
pop edx
pop eax
jz L_refused
L_pour:
mov [eax + DEPOSIT], si
jmp RESUME
L_refused:
jmp EPILOGUE
