use32
org 0x30000000
OIL = 0x30001980
RESUME = 0x566027
DEPOSIT = 0x145D3C4
OILAIM = 0x30059E60
EPILOGUE = 0x5660A0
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
