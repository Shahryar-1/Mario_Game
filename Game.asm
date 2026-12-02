bits 16
org 100h
section .text
start:
    ; Ensure DS = CS
    push cs
    pop ds

    ; Calculate back-buffer segment (CS + 1000h = next 64KB boundary)
    mov ax, cs
    add ax, 1000h
    mov [buf_seg], ax

    ; Switch to VGA Mode 13h (320x200, 256 colors)
    mov ax, 0013h
    int 10h

    ; Install custom keyboard interrupt handler (INT 09h) for smooth multi-key controls
    call install_keyboard

reset_full_game:
    mov word [score], 0
    mov byte [coins_collected], 0
    mov byte [lives], 3
    mov byte [current_level], 1
    mov byte [game_state], 0        ; 0 = Playing, 1 = Game Over, 2 = Victory

    call load_level


; ============================================================================
; MAIN GAME LOOP (60 FPS synced to VGA Vertical Retrace)
; ============================================================================
main_loop:
    ; Check ESC key to quit at any time
    cmp byte [key_esc], 1
    je exit_game

    ; Check current game state
    cmp byte [game_state], 0
    jne .end_screen_state

    ; --- ACTIVE GAMEPLAY STATE ---
    call update_mario
    call update_enemies
    call check_items_and_goal
    call draw_world
    call draw_hud
    call flip_buffer
    call wait_vsync
    inc byte [anim_tick]
    jmp main_loop

.end_screen_state:
    ; --- GAME OVER OR VICTORY SCREEN ---
    call draw_end_screen
    call wait_vsync

    ; Press R or SPACE to restart the game
    cmp byte [key_r], 1
    je reset_full_game
    cmp byte [key_space], 1
    je reset_full_game
    jmp main_loop

exit_game:
    call speaker_off
    call restore_keyboard

    ; Return to DOS 80x25 Text Mode (03h)
    mov ax, 0003h
    int 10h

    ; Exit to DOS
    mov ax, 4C00h
    int 21h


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