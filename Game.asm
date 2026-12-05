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

; ============================================================================
; MARIO PHYSICS & MOVEMENT
; Simple variables, gravity, horizontal/vertical tile collision detection
; ============================================================================
update_mario:
    ; --- 1. Horizontal Input ---
    mov word [mario_vx], 0

    cmp byte [key_left], 1
    jne .check_right
    mov word [mario_vx], -2
    mov byte [mario_dir], 1         ; Facing left

.check_right:
    cmp byte [key_right], 1
    jne .apply_x
    mov word [mario_vx], 2
    mov byte [mario_dir], 0         ; Facing right

.apply_x:
    mov ax, [mario_x]
    add ax, [mario_vx]

    ; Keep Mario within left/right screen boundaries (0 .. 308)
    cmp ax, 2
    jge .check_max_x
    mov ax, 2
.check_max_x:
    cmp ax, 306
    jle .store_x
    mov ax, 306
.store_x:
    mov [mario_x], ax

    ; --- 2. Horizontal Solid Tile Collision ---
    cmp word [mario_vx], 0
    je .handle_jump
    jg .moving_right

.moving_left:
    ; Check left side top (x, y+2) and bottom (x, y+10)
    mov ax, [mario_x]
    mov bx, [mario_y]
    add bx, 2
    call is_solid_pixel
    cmp al, 1
    je .ResolveLeft

    mov ax, [mario_x]
    mov bx, [mario_y]
    add bx, 10
    call is_solid_pixel
    cmp al, 1
    jne .handle_jump

.ResolveLeft:
    ; Snap Mario to the right edge of the blocking tile
    mov ax, [mario_x]
    xor dx, dx
    mov cx, 16
    div cx
    inc ax
    imul ax, 16
    mov [mario_x], ax
    jmp .handle_jump

.moving_right:
    ; Check right side top (x+11, y+2) and bottom (x+11, y+10)
    mov ax, [mario_x]
    add ax, 11
    mov bx, [mario_y]
    add bx, 2
    call is_solid_pixel
    cmp al, 1
    je .ResolveRight

    mov ax, [mario_x]
    add ax, 11
    mov bx, [mario_y]
    add bx, 10
    call is_solid_pixel
    cmp al, 1
    jne .handle_jump

.ResolveRight:
    ; Snap Mario to the left edge of the blocking tile
    mov ax, [mario_x]
    add ax, 11
    xor dx, dx
    mov cx, 16
    div cx
    imul ax, 16
    sub ax, 12
    mov [mario_x], ax

    ; --- 3. Jumping & Gravity ---
    ; SPACEBAR = High Jump (-9 velocity)
    ; UP ARROW / W = Simple Jump (-6 velocity)
.handle_jump:
    cmp byte [mario_on_ground], 1
    jne .apply_gravity

    cmp byte [key_space], 1
    je .do_high_jump
    cmp byte [key_jump], 1
    je .do_simple_jump
    jmp .apply_gravity

.do_high_jump:
    mov word [mario_vy], -9
    mov byte [mario_on_ground], 0
    mov byte [gravity_tick], 0
    call sfx_jump
    jmp .apply_gravity

.do_simple_jump:
    mov word [mario_vy], -6
    mov byte [mario_on_ground], 0
    mov byte [gravity_tick], 0
    call sfx_jump

.apply_gravity:
    ; Apply gravity every 3rd frame for a high, smooth, floaty classic Mario jump arc
    inc byte [gravity_tick]
    cmp byte [gravity_tick], 3
    jl .move_y
    mov byte [gravity_tick], 0

    inc word [mario_vy]
    cmp word [mario_vy], 5          ; Terminal fall velocity
    jle .move_y
    mov word [mario_vy], 5

.move_y:
    mov ax, [mario_y]
    add ax, [mario_vy]
    cmp ax, 16
    jge .store_y
    mov ax, 16
    mov word [mario_vy], 0
.store_y:
    mov [mario_y], ax

    ; Assume in air until ground collision confirms otherwise
    mov byte [mario_on_ground], 0

    ; --- 4. Vertical Solid Tile Collision ---
    cmp word [mario_vy], 0
    jl .moving_up

.moving_down:
    ; Check bottom-left (x+2, y+12) and bottom-right (x+9, y+12)
    mov ax, [mario_x]
    add ax, 2
    mov bx, [mario_y]
    add bx, 12
    call is_solid_pixel
    cmp al, 1
    je .land_on_tile

    mov ax, [mario_x]
    add ax, 9
    mov bx, [mario_y]
    add bx, 12
    call is_solid_pixel
    cmp al, 1
    jne .check_pit

.land_on_tile:
    ; Snap Mario's feet to top of the tile row
    mov ax, [mario_y]
    add ax, 12
    xor dx, dx
    mov cx, 12
    div cx
    imul ax, 12
    sub ax, 12
    mov [mario_y], ax
    mov word [mario_vy], 0
    mov byte [mario_on_ground], 1
    jmp .check_pit

.moving_up:
    ; Check top-center (x+6, y) for head-bonk on bricks or question blocks
    mov ax, [mario_x]
    add ax, 6
    mov bx, [mario_y]
    call get_tile_at_pixel
    cmp al, 1
    je .head_bonk
    cmp al, 2
    je .head_bonk
    cmp al, 3
    je .hit_question_block
    cmp al, 4
    je .head_bonk
    cmp al, 7
    je .head_bonk
    jmp .check_pit

.hit_question_block:
    ; Turn '?' block (tile 3) into empty block (tile 7) and award coin + 100 pts!
    mov byte [si], 7
    add word [score], 100
    inc byte [coins_collected]
    call sfx_coin

.head_bonk:
    ; Snap Mario below the ceiling tile and stop upward velocity
    mov ax, [mario_y]
    xor dx, dx
    mov cx, 12
    div cx
    inc ax
    imul ax, 12
    mov [mario_y], ax
    mov word [mario_vy], 0

.check_pit:
    ; Did Mario fall below the bottom of the screen?
    cmp word [mario_y], 184
    jl .done
    call lose_life

.done:
    ret

 ============================================================================
; TILE LOOKUP HELPERS
; Map Grid: 20 columns (16px wide each = 320px) x 16 rows (12px tall each = 192px)
; ============================================================================
; Input:  AX = pixel X, BX = pixel Y
; Output: AL = tile ID, SI = address in active_map
get_tile_at_pixel:
    push bx
    push cx
    push dx

    ; Clamp X to 0..319, Y to 0..191
    cmp ax, 0
    jge .x_ok
    xor ax, ax
.x_ok:
    cmp ax, 319
    jle .y_check
    mov ax, 319
.y_check:
    cmp bx, 0
    jge .y_ok
    xor bx, bx
.y_ok:
    cmp bx, 191
    jle .compute
    mov bx, 191

.compute:
    ; Column = X / 16
    shr ax, 4
    mov cx, ax              ; CX = column (0..19)

    ; Row = Y / 12
    mov ax, bx
    xor dx, dx
    mov bx, 12
    div bx                  ; AX = row (0..15)

    ; Map index = Row * 20 + Column
    imul ax, 20
    add ax, cx
    mov si, active_map
    add si, ax
    mov al, [si]

    pop dx
    pop cx
    pop bx
    ret

; Input:  AX = pixel X, BX = pixel Y
; Output: AL = 1 if solid block, 0 if passable
is_solid_pixel:
    push si
    call get_tile_at_pixel
    pop si
    ; Solid tiles: 1 (Ground), 2 (Brick), 3 ('?' Block), 4 (Pipe), 7 (Empty Block)
    cmp al, 1
    je .solid
    cmp al, 2
    je .solid
    cmp al, 3
    je .solid
    cmp al, 4
    je .solid
    cmp al, 7
    je .solid
    xor al, al
    ret
.solid:
    mov al, 1
    ret


    ; ============================================================================
; COLLECTIBLES & GOAL FLAG CHECK
; ============================================================================
check_items_and_goal:
    ; Check center of Mario (x+6, y+6)
    mov ax, [mario_x]
    add ax, 6
    mov bx, [mario_y]
    add bx, 6
    call get_tile_at_pixel

    ; Tile 5 = Floating Coin
    cmp al, 5
    jne .check_flag

    ; Collect coin!
    mov byte [si], 0
    add word [score], 100
    inc byte [coins_collected]
    call sfx_coin
    ret

.check_flag:
    ; Tile 6 = Goal Flagpole
    cmp al, 6
    jne .done

    ; Level complete! Award 500 bonus points
    add word [score], 500
    call sfx_level_win

    inc byte [current_level]
    cmp byte [current_level], 4
    je .victory
    call load_level
    ret

.victory:
    mov byte [game_state], 2        ; 2 = Victory screen
.done:
    ret

; ============================================================================
; ENEMY AI & MARIO-ENEMY COLLISION (4 Goombas per level)
; Each enemy struct in `enemies` array:
;   +0: X position (word)
;   +2: Y position (word)
;   +4: VX velocity (word, -1 or +1)
;   +6: Active flag (word, 1 = alive, 0 = squashed)
; ============================================================================
update_enemies:
    mov di, enemies
    mov cx, 4

.enemy_loop:
    push cx
    cmp word [di+6], 1              ; Is enemy alive?
    je .enemy_alive
    jmp .next_enemy
.enemy_alive:

    ; Move enemy horizontally
    mov ax, [di]
    add ax, [di+4]
    mov [di], ax

    ; Reverse direction at screen edges
    cmp ax, 4
    jle .reverse_dir
    cmp ax, 304
    jge .reverse_dir

    ; Check if enemy hits a wall or is about to walk off a ledge
    cmp word [di+4], 0
    jl .probe_left

.probe_right:
    mov ax, [di]
    add ax, 12
    jmp .do_probe
.probe_left:
    mov ax, [di]
    dec ax

.do_probe:
    ; 1) Wall collision check at enemy mid-height (y+6)
    push ax
    mov bx, [di+2]
    add bx, 6
    call is_solid_pixel
    pop ax
    cmp al, 1
    je .reverse_dir

    ; 2) Floor ledge check below leading foot (y+13)
    mov bx, [di+2]
    add bx, 13
    call is_solid_pixel
    cmp al, 0
    je .reverse_dir
    jmp .check_mario_hit

.reverse_dir:
    neg word [di+4]

.check_mario_hit:
    ; Bounding-box collision between Mario (12x12) and Goomba (12x12)
    ; |mario_x - enemy_x| < 10 AND |mario_y - enemy_y| < 11
    mov ax, [mario_x]
    sub ax, [di]
    cmp ax, 10
    jge .next_enemy
    cmp ax, -10
    jle .next_enemy

    mov ax, [mario_y]
    sub ax, [di+2]
    cmp ax, 11
    jge .next_enemy
    cmp ax, -11
    jle .next_enemy

    ; Collision detected! Check if Mario is falling onto the Goomba from above
    cmp word [mario_vy], 0
    jg .stomp_enemy
    mov ax, [mario_y]
    add ax, 6
    cmp ax, [di+2]
    jl .stomp_enemy

    ; Otherwise Mario takes damage!
    pop cx
    call lose_life
    ret

.stomp_enemy:
    ; Squash Goomba, bounce Mario upward, add 200 points!
    mov word [di+6], 0
    mov word [mario_vy], -7
    mov byte [gravity_tick], 0
    add word [score], 200
    call sfx_stomp

.next_enemy:
    add di, 8
    pop cx
    dec cx
    jnz .enemy_loop
    ret
    