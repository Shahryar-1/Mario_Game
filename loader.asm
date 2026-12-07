; ============================================================================
; LEVEL LOADER
; Copies the current level's tilemap and enemy spawn table into active memory
; ============================================================================
load_level:
    push es
    push ds
    pop es

    ; Reset Mario's starting position and velocity
    mov word [mario_x], 24
    mov word [mario_y], 132
    mov word [mario_vx], 0
    mov word [mario_vy], 0
    mov byte [mario_on_ground], 0
    mov byte [mario_dir], 0
    mov byte [gravity_tick], 0

    ; Select level data pointers based on current_level (1, 2, or 3)
    cmp byte [current_level], 1
    je .lvl1
    cmp byte [current_level], 2
    je .lvl2
    jmp .lvl3

.lvl1:
    mov si, level1_map
    mov bx, level1_enemies
    jmp .copy_data
.lvl2:
    mov si, level2_map
    mov bx, level2_enemies
    jmp .copy_data
.lvl3:
    mov si, level3_map
    mov bx, level3_enemies

.copy_data:
    ; Copy 320 bytes (20 columns x 16 rows) into active_map
    mov di, active_map
    mov cx, 320
    rep movsb

    ; Copy 4 enemies (each 4 words = 8 bytes -> 32 bytes total)
    mov si, bx
    mov di, enemies
    mov cx, 16
    rep movsw

    pop es
    ret

