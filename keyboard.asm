; ============================================================================
; KEYBOARD INTERRUPT HANDLER (INT 09h)
; Tracks simultaneous Left, Right, Jump, Restart, and Esc key presses/releases
; ============================================================================
install_keyboard:
    cli
    push es
    xor ax, ax
    mov es, ax
    mov ax, [es:09h*4]
    mov [old_int09_off], ax
    mov ax, [es:09h*4+2]
    mov [old_int09_seg], ax

    mov word [es:09h*4], keyboard_isr
    mov [es:09h*4+2], cs
    pop es
    sti
    ret

restore_keyboard:
    cli
    push es
    xor ax, ax
    mov es, ax
    mov ax, [old_int09_off]
    mov [es:09h*4], ax
    mov ax, [old_int09_seg]
    mov [es:09h*4+2], ax
    pop es
    sti
    ret

keyboard_isr:
    push ax
    push bx
    push ds

    push cs
    pop ds

    in al, 60h              ; Read scan code from keyboard controller port 60h

    ; Ignore extended 0xE0 prefix byte
    cmp al, 0E0h
    je .isr_done

    mov bl, al
    and bl, 7Fh             ; BL = base key scancode (bits 0..6)
    rol al, 1               ; Bit 7 (release flag) moves into Bit 0
    and al, 1
    xor al, 1               ; AL = 1 if key pressed, 0 if key released

    ; Left Arrow (4Bh) or 'A' (1Eh)
    cmp bl, 4Bh
    je .set_left
    cmp bl, 1Eh
    je .set_left

    ; Right Arrow (4Dh) or 'D' (20h)
    cmp bl, 4Dh
    je .set_right
    cmp bl, 20h
    je .set_right

    ; Up Arrow (48h), 'W' (11h), or Spacebar (39h)
    cmp bl, 48h
    je .set_jump
    cmp bl, 11h
    je .set_jump
    cmp bl, 39h
    je .set_space

    ; 'R' key (13h) for restart
    cmp bl, 13h
    je .set_r

    ; ESC key (01h)
    cmp bl, 01h
    je .set_esc
    jmp .isr_done

.set_left:
    mov [key_left], al
    jmp .isr_done
.set_right:
    mov [key_right], al
    jmp .isr_done
.set_space:
    mov [key_space], al
    jmp .isr_done
.set_jump:
    mov [key_jump], al
    jmp .isr_done
.set_r:
    mov [key_r], al
    jmp .isr_done
.set_esc:
    mov [key_esc], al

.isr_done:
    ; Send End-Of-Interrupt (EOI) to Master PIC
    mov al, 20h
    out 20h, al

    pop ds
    pop bx
    pop ax
    iret

