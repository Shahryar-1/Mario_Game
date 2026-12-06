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
; ============================================================================
; LOSE LIFE / RESPAWN HANDLER
; ============================================================================
lose_life:
    call sfx_hurt
    dec byte [lives]
    cmp byte [lives], 0
    jle .trigger_game_over

    ; Respawn Mario at start of current level
    mov word [mario_x], 24
    mov word [mario_y], 132
    mov word [mario_vx], 0
    mov word [mario_vy], 0
    ret

.trigger_game_over:
    mov byte [game_state], 1        ; 1 = Game Over screen
    ret

; ============================================================================
; GRAPHICS RENDERING ENGINE (Double-Buffered VGA Mode 13h)
; ============================================================================
draw_world:
    ; 1. Fill sky background in back-buffer
    push es
    mov es, [buf_seg]
    xor di, di

    ; Top 16 pixels: dark navy HUD bar (color 1)
    mov cx, 320 * 16 / 2
    mov ax, 0101h
    rep stosw

    ; Remaining 184 lines: classic Mario sky blue depending on level
    mov al, 35h                     ; Bright sky blue (Level 1 & 3)
    cmp byte [current_level], 2
    jne .fill_sky
    mov al, 11h                     ; Underground/Night dark blue (Level 2)
.fill_sky:
    mov ah, al
    mov cx, 320 * 184 / 2
    rep stosw
    pop es

    ; 2. Draw decorative clouds & bushes
    call draw_scenery

    ; 3. Draw 20x16 Tilemap Grid
    mov si, active_map
    mov word [tile_row], 0

.row_loop:
    mov word [tile_col], 0

.col_loop:
    mov al, [si]
    cmp al, 0
    je .next_tile

    ; Compute screen X = tile_col * 16, screen Y = tile_row * 12
    mov bx, [tile_col]
    shl bx, 4                       ; BX = X
    mov dx, [tile_row]
    imul dx, 12                     ; DX = Y

    push si
    call draw_tile
    pop si

.next_tile:
    inc si
    inc word [tile_col]
    cmp word [tile_col], 20
    jl .col_loop

    inc word [tile_row]
    cmp word [tile_row], 16
    jl .row_loop

    ; 4. Draw Active Goomba Enemies
    mov si, enemies
    mov cx, 4
.draw_enemies_loop:
    push cx
    cmp word [si+6], 1
    jne .skip_enemy
    mov bx, [si]
    mov dx, [si+2]
    push si
    mov si, sprite_goomba
    mov byte [flip_flag], 0
    ; Toggle horizontal flip every 8 frames for walking waddle animation
    mov al, [anim_tick]
    shr al, 3
    and al, 1
    mov [flip_flag], al
    call draw_sprite_12x12
    pop si
.skip_enemy:
    add si, 8
    pop cx
    loop .draw_enemies_loop

    ; 5. Draw Mario Sprite
    mov bx, [mario_x]
    mov dx, [mario_y]
    mov al, [mario_dir]
    mov [flip_flag], al
    mov si, sprite_mario
    call draw_sprite_12x12

    ret

; ============================================================================
; DECORATIVE SCENERY (Clouds & Hills in Sky)
; ============================================================================
draw_scenery:
    ; Draw 3 fluffy white clouds across the sky
    mov bx, 36
    mov dx, 32
    mov cx, 24
    mov bp, 10
    mov al, 0Fh
    call fill_rect

    mov bx, 145
    mov dx, 26
    mov cx, 28
    mov bp, 10
    mov al, 0Fh
    call fill_rect

    mov bx, 250
    mov dx, 36
    mov cx, 24
    mov bp, 10
    mov al, 0Fh
    call fill_rect
    ret

; ============================================================================
; TILE RENDERER (16x12 pixels per tile)
; Input: AL = Tile ID, BX = Pixel X, DX = Pixel Y
; ============================================================================
draw_tile:
    cmp al, 1
    jne .check_brick
    jmp .ground_tile
.check_brick:
    cmp al, 2
    jne .check_question
    jmp .brick_tile
.check_question:
    cmp al, 3
    jne .check_pipe
    jmp .question_tile
.check_pipe:
    cmp al, 4
    jne .check_coin
    jmp .pipe_tile
.check_coin:
    cmp al, 5
    jne .check_flag
    jmp .coin_tile
.check_flag:
    cmp al, 6
    jne .check_empty
    jmp .flag_tile
.check_empty:
    cmp al, 7
    jne .tile_done
    jmp .empty_tile
.tile_done:
    ret

.ground_tile:
    ; Classic reddish-brown ground block with bright top highlight & mortar lines
    mov cx, 16
    mov bp, 12
    mov al, 06h                     ; Brown fill
    call fill_rect
    mov cx, 16
    mov bp, 2
    mov al, 2Ah                     ; Orange-tan top edge
    call fill_rect
    add bx, 7
    mov cx, 2
    mov bp, 12
    mov al, 00h                     ; Vertical mortar line
    call fill_rect
    ret

.brick_tile:
    ; Classic brick wall pattern
    mov cx, 16
    mov bp, 12
    mov al, 04h                     ; Brick red
    call fill_rect
    ; Horizontal mortar lines
    mov cx, 16
    mov bp, 1
    mov al, 06h
    call fill_rect
    push dx
    add dx, 6
    mov cx, 16
    mov bp, 1
    mov al, 00h
    call fill_rect
    pop dx
    ; Vertical mortar joints
    push bx
    add bx, 7
    mov cx, 1
    mov bp, 6
    mov al, 00h
    call fill_rect
    pop bx
    push bx
    push dx
    add bx, 3
    add dx, 6
    mov cx, 1
    mov bp, 6
    mov al, 00h
    call fill_rect
    pop dx
    pop bx
    ret

.question_tile:
    ; Golden '?' prize block
    mov cx, 16
    mov bp, 12
    mov al, 0Eh                     ; Bright gold/yellow
    call fill_rect
    ; Border highlight
    mov cx, 16
    mov bp, 1
    mov al, 06h
    call fill_rect
    ; Draw '?' symbol in center
    push bx
    push dx
    add bx, 6
    add dx, 2
    mov cx, 4
    mov bp, 2
    mov al, 06h
    call fill_rect
    add bx, 2
    add dx, 2
    mov cx, 2
    mov bp, 3
    mov al, 06h
    call fill_rect
    sub bx, 1
    add dx, 4
    mov cx, 2
    mov bp, 2
    mov al, 06h
    call fill_rect
    pop dx
    pop bx
    ret

.empty_tile:
    ; Used / hit block (steel gray-brown)
    mov cx, 16
    mov bp, 12
    mov al, 08h
    call fill_rect
    ret

.pipe_tile:
    ; Classic green warp pipe with light green specular highlight
    mov cx, 16
    mov bp, 12
    mov al, 02h                     ; Dark green
    call fill_rect
    push bx
    add bx, 3
    mov cx, 4
    mov bp, 12
    mov al, 0Ah                     ; Bright lime highlight stripe
    call fill_rect
    pop bx
    ret

.coin_tile:
    ; Spinning golden coin sprite centered in tile
    add bx, 2
    mov byte [flip_flag], 0
    mov si, sprite_coin
    call draw_sprite_12x12
    ret

.flag_tile:
    ; Goal Flagpole + Green triangular banner
    push bx
    push dx
    add bx, 7
    mov cx, 2
    mov bp, 12
    mov al, 0Fh                     ; White pole
    call fill_rect
    sub bx, 6
    add dx, 1
    mov cx, 6
    mov bp, 5
    mov al, 0Ah                     ; Bright green flag banner
    call fill_rect
    pop dx
    pop bx
    ret
; ============================================================================
; FILLED RECTANGLE PRIMITIVE (Draws to offscreen back-buffer)
; Input: BX = X, DX = Y, CX = Width, BP = Height, AL = Color
; ============================================================================
fill_rect:
    push es
    push di
    push ax
    push bx
    push cx
    push dx
    push bp

    mov es, [buf_seg]

    ; Compute initial offset DI = Y * 320 + X
    push ax
    mov ax, dx
    imul ax, 320
    add ax, bx
    mov di, ax
    pop ax

.row_lp:
    push cx
    push di
    rep stosb
    pop di
    pop cx
    add di, 320
    dec bp
    jnz .row_lp

    pop bp
    pop dx
    pop cx
    pop bx
    pop ax
    pop di
    pop es
    ret

; ============================================================================
; 12x12 PIXEL-ART SPRITE RENDERER (With Transparency & Horizontal Flip)
; Input: SI = Sprite data pointer (144 bytes), BX = X, DX = Y, [flip_flag]
; Color 00h is treated as transparent
; ============================================================================
draw_sprite_12x12:
    push es
    push di
    push ax
    push bx
    push cx
    push dx

    mov es, [buf_seg]

    ; Compute top-left pixel offset DI = Y * 320 + X
    mov ax, dx
    imul ax, 320
    add ax, bx
    mov di, ax

    mov cx, 12                      ; 12 rows

.row_loop:
    push cx
    push di

    cmp byte [flip_flag], 1
    je .flipped_row

    ; --- Normal Left-to-Right Row ---
    mov cx, 12
.col_norm:
    lodsb
    cmp al, 0
    je .skip_norm
    mov [es:di], al
.skip_norm:
    inc di
    loop .col_norm
    jmp .next_row

    ; --- Horizontally Mirrored Row ---
.flipped_row:
    add di, 11
    mov cx, 12
.col_flip:
    lodsb
    cmp al, 0
    je .skip_flip
    mov [es:di], al
.skip_flip:
    dec di
    loop .col_flip

.next_row:
    pop di
    add di, 320
    pop cx
    loop .row_loop

    pop dx
    pop cx
    pop bx
    pop ax
    pop di
    pop es
    ret

; ============================================================================
; DOUBLE BUFFER FLIP & VSYNC
; ============================================================================
flip_buffer:
    push ds
    push es
    push si
    push di
    push cx

    mov ds, [buf_seg]
    mov ax, 0A000h
    mov es, ax
    xor si, si
    xor di, di
    mov cx, 32000                   ; 64,000 bytes = 32,000 words
    rep movsw

    pop cx
    pop di
    pop si
    pop es
    pop ds
    ret

wait_vsync:
    mov dx, 03DAh
.wait_end:
    in al, dx
    test al, 08h
    jnz .wait_end
.wait_start:
    in al, dx
    test al, 08h
    jz .wait_start
    ret

; ============================================================================
; HUD RENDERER (Draws Score, Coins, Lives, and Level using BIOS Font / Direct)
; Draws directly onto the top bar of the back-buffer using BIOS 8x8 ROM font
; ============================================================================
draw_hud:
    ; "MARIO:" at col 1
    mov si, str_mario
    mov bx, 8
    mov dx, 4
    mov ah, 0Fh                     ; White
    call draw_string_buf

    ; 5-digit Score
    mov ax, [score]
    mov bx, 56
    mov dx, 4
    mov ah, 0Eh                     ; Yellow
    call draw_number_buf

    ; "COINS:" at col 112
    mov si, str_coins
    mov bx, 108
    mov dx, 4
    mov ah, 0Fh
    call draw_string_buf

    xor ah, ah
    mov al, [coins_collected]
    mov bx, 156
    mov dx, 4
    mov ah, 0Eh
    call draw_number_2d_buf

    ; "LIVES:" at col 184
    mov si, str_lives
    mov bx, 184
    mov dx, 4
    mov ah, 0Fh
    call draw_string_buf

    xor ah, ah
    mov al, [lives]
    mov bx, 232
    mov dx, 4
    mov ah, 0Ch                     ; Bright Red
    call draw_number_1d_buf

    ; "WORLD 1-" at col 248
    mov si, str_level
    mov bx, 252
    mov dx, 4
    mov ah, 0Fh
    call draw_string_buf

    xor ah, ah
    mov al, [current_level]
    mov bx, 300
    mov dx, 4
    mov ah, 0Ah                     ; Bright Green
    call draw_number_1d_buf
    ret

; ============================================================================
; GAME OVER & VICTORY SCREEN RENDERER
; ============================================================================
draw_end_screen:
    call draw_world
    call draw_hud

    ; Draw centered dark dialog box (X=60, Y=60, W=200, H=80)
    mov bx, 60
    mov dx, 60
    mov cx, 200
    mov bp, 80
    mov al, 00h
    call fill_rect

    ; Gold border around dialog box
    mov bx, 60
    mov dx, 60
    mov cx, 200
    mov bp, 2
    mov al, 0Eh
    call fill_rect
    mov dx, 138
    call fill_rect

    cmp byte [game_state], 2
    je .victory_text

    ; --- GAME OVER TEXT ---
    mov si, str_gameover
    mov bx, 124
    mov dx, 78
    mov ah, 0Ch                     ; Red
    call draw_string_buf
    jmp .common_end_text

.victory_text:
    ; --- VICTORY TEXT ---
    mov si, str_victory
    mov bx, 88
    mov dx, 78
    mov ah, 0Ah                     ; Green
    call draw_string_buf

.common_end_text:
    mov si, str_final_score
    mov bx, 96
    mov dx, 98
    mov ah, 0Fh
    call draw_string_buf

    mov ax, [score]
    mov bx, 184
    mov dx, 98
    mov ah, 0Eh
    call draw_number_buf

    mov si, str_restart
    mov bx, 72
    mov dx, 118
    mov ah, 0Bh                     ; Cyan
    call draw_string_buf

    call flip_buffer
    ret

; ============================================================================
; ROM BIOS 8x8 FONT TEXT RENDERER (Draws directly to back-buffer!)
; ============================================================================
; Input: AL = ASCII char, AH = Color, BX = X, DX = Y
draw_char_buf:
    push es
    push ds
    push si
    push di
    push ax
    push bx
    push cx
    push dx

    mov cl, ah                      ; CL = color

    ; BIOS 8x8 font table resides at F000:FA6Eh for ASCII 0..127
    xor ah, ah
    shl ax, 3                       ; Multiply ASCII code by 8 bytes per glyph
    add ax, 0FA6Eh
    mov si, ax

    mov ax, 0F000h
    mov ds, ax
    mov es, [cs:buf_seg]

    ; Compute screen offset DI = Y * 320 + X
    mov ax, dx
    imul ax, 320
    add ax, bx
    mov di, ax

    mov ch, 8                       ; 8 scanlines per character
.char_row:
    lodsb                           ; AL = bitmask for this row
    mov ah, al
    mov dl, 8                       ; 8 pixels wide
.char_col:
    shl ah, 1
    jnc .skip_px
    mov [es:di], cl
.skip_px:
    inc di
    dec dl
    jnz .char_col

    add di, 320 - 8
    dec ch
    jnz .char_row

    pop dx
    pop cx
    pop bx
    pop ax
    pop di
    pop si
    pop ds
    pop es
    ret

; Input: SI = null-terminated string, BX = X, DX = Y, AH = Color
draw_string_buf:
    push ax
    push bx
    push si
.next_ch:
    lodsb
    cmp al, 0
    je .done_str
    call draw_char_buf
    add bx, 8
    jmp .next_ch
.done_str:
    pop si
    pop bx
    pop ax
    ret

; Draw 5-digit number in AX at (BX, DX) with color AH
draw_number_buf:
    push ax
    push bx
    push cx
    push dx
    push bp

    mov bp, dx                      ; BP = Y coordinate
    mov cl, ah                      ; CL = Color
    add bx, 32                      ; Rightmost digit X
    mov ch, 5                       ; 5 digits

.lp5:
    xor dx, dx
    push cx
    mov cx, 10
    div cx                          ; AX = AX / 10, DX = remainder
    pop cx
    push ax
    mov al, dl
    add al, '0'
    mov ah, cl
    mov dx, bp
    call draw_char_buf
    pop ax
    sub bx, 8
    dec ch
    jnz .lp5

    pop bp
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Draw 2-digit number in AL at (BX, DX) with color AH
draw_number_2d_buf:
    push ax
    push bx
    push cx
    push dx

    mov cl, ah                      ; CL = color
    xor ah, ah
    mov ch, 10
    div ch                          ; AL = tens, AH = ones
    push ax
    add al, '0'
    mov ah, cl
    call draw_char_buf
    pop ax
    add bx, 8
    mov al, ah
    add al, '0'
    mov ah, cl
    call draw_char_buf

    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Draw 1-digit number in AL at (BX, DX) with color AH
draw_number_1d_buf:
    push ax
    add al, '0'
    call draw_char_buf
    pop ax
    ret

; ============================================================================
; RETRO PC SPEAKER SOUND EFFECTS (Authentic 8253 PIT Channel 2 Beeps)
; ============================================================================
; Input: AX = Frequency Divider, CX = Duration loop count
play_tone:
    push ax
    push cx
    push dx

    mov dx, ax
    mov al, 0B6h
    out 43h, al
    mov al, dl
    out 42h, al
    mov al, dh
    out 42h, al

    in al, 61h
    or al, 03h
    out 61h, al

.tone_wait:
    push cx
    mov cx, 450
.inner:
    nop
    loop .inner
    pop cx
    loop .tone_wait

    call speaker_off

    pop dx
    pop cx
    pop ax
    ret

speaker_off:
    push ax
    in al, 61h
    and al, 0FCh
    out 61h, al
    pop ax
    ret

sfx_jump:
    mov ax, 2600
    mov cx, 12
    call play_tone
    mov ax, 1800
    mov cx, 15
    call play_tone
    ret

sfx_coin:
    mov ax, 1200
    mov cx, 15
    call play_tone
    mov ax, 900
    mov cx, 25
    call play_tone
    ret

sfx_stomp:
    mov ax, 3200
    mov cx, 15
    call play_tone
    mov ax, 2000
    mov cx, 15
    call play_tone
    ret

sfx_hurt:
    mov ax, 3500
    mov cx, 25
    call play_tone
    mov ax, 4800
    mov cx, 35
    call play_tone
    ret

sfx_level_win:
    mov ax, 1800
    mov cx, 20
    call play_tone
    mov ax, 1500
    mov cx, 20
    call play_tone
    mov ax, 1200
    mov cx, 20
    call play_tone
    mov ax, 900
    mov cx, 40
    call play_tone
    ret

; ============================================================================
; DATA SECTION: VARIABLES, SPRITES, AND 3 PLAYABLE LEVELS
; ============================================================================
section .data

; --- Game State Variables ---
buf_seg         dw 0
old_int09_off   dw 0
old_int09_seg   dw 0

key_left        db 0
key_right       db 0
key_jump        db 0
key_space       db 0
key_r           db 0
key_esc         db 0

mario_x         dw 24
mario_y         dw 132
mario_vx        dw 0
mario_vy        dw 0
mario_on_ground db 0
mario_dir       db 0                ; 0 = Right, 1 = Left
gravity_tick    db 0
anim_tick       db 0
flip_flag       db 0

score           dw 0
coins_collected db 0
lives           db 3
current_level   db 1
game_state      db 0                ; 0 = Play, 1 = Game Over, 2 = Victory

tile_row        dw 0
tile_col        dw 0

; --- UI Text Strings ---
str_mario       db 'MARIO:', 0
str_coins       db 'COINS:', 0
str_lives       db 'LIVES:', 0
str_level       db 'LVL 1-', 0
str_gameover    db 'GAME OVER!', 0
str_victory     db 'YOU WIN! SUPER MARIO!', 0
str_final_score db 'FINAL SCORE:', 0
str_restart     db 'PRESS R OR SPACE TO PLAY', 0

; ============================================================================
; PIXEL-ART SPRITES (12x12 pixels, standard VGA Mode 13h palette)
; Palette Key:
;   00h = Transparent
;   04h = Classic Red (Cap & Shirt)
;   0Ch = Bright Red highlight
;   06h = Brown (Hair, Mustache, Boots, Goomba body)
;   0Eh = Skin Peach/Yellow / Gold Coin
;   09h = Blue Overalls
;   0Fh = Pure White
; ============================================================================

; --- MARIO SPRITE (12x12) ---
sprite_mario:
    db 00h,00h,00h,0Ch,0Ch,0Ch,0Ch,0Ch,00h,00h,00h,00h
    db 00h,00h,0Ch,0Ch,0Ch,0Ch,0Ch,0Ch,0Ch,0Ch,0Ch,00h
    db 00h,00h,06h,06h,06h,0Eh,0Eh,06h,0Eh,00h,00h,00h
    db 00h,06h,0Eh,06h,0Eh,0Eh,0Eh,06h,0Eh,0Eh,0Eh,00h
    db 00h,06h,0Eh,06h,06h,0Eh,0Eh,0Eh,06h,06h,06h,00h
    db 00h,00h,06h,0Eh,0Eh,0Eh,0Eh,06h,06h,06h,00h,00h
    db 00h,00h,0Ch,0Ch,09h,0Ch,0Ch,09h,0Ch,0Ch,00h,00h
    db 00h,0Ch,0Ch,0Ch,09h,0Ch,0Ch,09h,0Ch,0Ch,0Ch,00h
    db 00h,0Eh,0Eh,09h,09h,0Eh,09h,09h,09h,0Eh,0Eh,00h
    db 00h,00h,09h,09h,09h,09h,09h,09h,09h,09h,00h,00h
    db 00h,00h,09h,09h,09h,00h,00h,09h,09h,09h,00h,00h
    db 00h,06h,06h,06h,00h,00h,00h,00h,06h,06h,06h,00h

; --- GOOMBA ENEMY SPRITE (12x12) ---
sprite_goomba:
    db 00h,00h,00h,00h,06h,06h,06h,06h,00h,00h,00h,00h
    db 00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h
    db 00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h
    db 00h,06h,06h,0Fh,01h,06h,06h,01h,0Fh,06h,06h,00h
    db 00h,06h,06h,0Fh,01h,06h,06h,01h,0Fh,06h,06h,00h
    db 06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h
    db 06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h
    db 00h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,00h
    db 00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h
    db 00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h
    db 00h,00h,08h,08h,08h,00h,00h,08h,08h,08h,00h,00h
    db 00h,08h,08h,08h,08h,00h,00h,08h,08h,08h,08h,00h

; --- COIN SPRITE (12x12) ---
sprite_coin:
    db 00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h
    db 00h,00h,00h,0Eh,0Eh,0Fh,0Eh,0Eh,0Eh,00h,00h,00h
    db 00h,00h,0Eh,0Eh,0Fh,06h,06h,0Eh,0Eh,0Eh,00h,00h
    db 00h,00h,0Eh,0Eh,0Fh,06h,06h,0Eh,0Eh,0Eh,00h,00h
    db 00h,00h,0Eh,0Eh,0Fh,06h,06h,0Eh,0Eh,0Eh,00h,00h
    db 00h,00h,0Eh,0Eh,0Fh,06h,06h,0Eh,0Eh,0Eh,00h,00h
    db 00h,00h,0Eh,0Eh,0Fh,06h,06h,0Eh,0Eh,0Eh,00h,00h
    db 00h,00h,0Eh,0Eh,0Fh,06h,06h,0Eh,0Eh,0Eh,00h,00h
    db 00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h
    db 00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
    db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h

; ============================================================================
; LEVEL TILEMAPS (20 Columns x 16 Rows = 320 bytes per level)
; Tile Legend:
;   0 = Empty Sky
;   1 = Ground Block
;   2 = Brick Platform
;   3 = '?' Question Prize Block
;   4 = Green Pipe
;   5 = Collectible Coin
;   6 = Goal Flagpole
;   7 = Used Steel Block
; ============================================================================

; --- LEVEL 1: WORLD 1-1 OVERWORLD ---
level1_map:
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 0 (HUD area)
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 1
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 2
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 3
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 4
    db 0,0,0,0,0,0,0,0,0,0,5,5,5,0,0,0,0,0,0,0 ; Row 5
    db 0,0,0,0,0,0,0,0,0,2,3,2,3,2,0,0,0,0,0,0 ; Row 6
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 7
    db 0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,5,5,0,0,6 ; Row 8
    db 0,0,0,0,2,3,2,0,0,0,0,0,0,0,2,2,2,0,0,6 ; Row 9
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,6 ; Row 10
    db 0,0,0,0,0,0,0,0,4,0,0,0,0,0,0,0,0,0,0,6 ; Row 11
    db 0,0,0,0,0,0,0,0,4,0,0,5,0,4,0,0,0,0,0,6 ; Row 12
    db 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1 ; Row 13 (Main floor)
    db 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1 ; Row 14
    db 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1 ; Row 15

level1_enemies:
    ;  X,   Y,  VX, Active
    dw 90,  144,  1, 1
    dw 170, 144, -1, 1
    dw 160, 60,   1, 1
    dw 250, 144, -1, 1

; --- LEVEL 2: WORLD 1-2 UNDERGROUND CAVERN (Gaps & Elevated Platforms) ---
level2_map:
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 1
    db 2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2 ; Row 2 (Underground brick ceiling)
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 3
    db 0,0,0,0,0,0,0,0,0,0,0,5,5,5,0,0,0,0,0,0 ; Row 4
    db 0,0,0,0,0,0,0,0,0,0,2,2,3,2,2,0,0,0,0,0 ; Row 5
    db 0,0,0,0,0,0,5,5,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 6
    db 0,0,0,0,0,2,3,3,2,0,0,0,0,0,0,0,5,0,0,6 ; Row 7
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,2,2,2,0,6 ; Row 8
    db 0,0,0,5,0,0,0,0,0,0,0,5,5,0,0,0,0,0,0,6 ; Row 9
    db 0,0,2,2,2,0,0,0,0,0,2,2,2,2,0,0,0,0,0,6 ; Row 10
    db 0,0,0,0,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,6 ; Row 11
    db 0,0,0,0,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,6 ; Row 12
    db 1,1,1,1,1,0,0,1,1,1,0,0,0,1,1,1,1,1,1,1 ; Row 13 (Floor with deadly pits!)
    db 1,1,1,1,1,0,0,1,1,1,0,0,0,1,1,1,1,1,1,1 ; Row 14
    db 1,1,1,1,1,0,0,1,1,1,0,0,0,1,1,1,1,1,1,1 ; Row 15

level2_enemies:
    dw 96,  72,   1, 1
    dw 180, 48,  -1, 1
    dw 176, 108,  1, 1
    dw 240, 144, -1, 1

; --- LEVEL 3: WORLD 1-3 SKYTRESS CHALLENGE ---
level3_map:
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 0
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 1
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; Row 2
    db 0,0,0,0,0,0,0,0,0,0,0,0,5,5,5,0,0,0,0,0 ; Row 3
    db 0,0,0,0,0,0,0,0,0,0,0,2,3,3,2,0,0,0,0,6 ; Row 4
    db 0,0,0,0,0,0,0,5,5,0,0,0,0,0,0,0,0,0,0,6 ; Row 5
    db 0,0,0,0,0,0,2,2,2,2,0,0,0,0,0,0,2,2,2,6 ; Row 6
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,6 ; Row 7
    db 0,0,0,5,5,0,0,0,0,0,0,0,5,5,0,0,0,0,0,6 ; Row 8
    db 0,0,2,3,2,0,0,0,0,0,0,2,2,2,2,0,0,0,0,6 ; Row 9
    db 0,0,0,0,0,0,0,5,5,0,0,0,0,0,0,0,0,0,0,6 ; Row 10
    db 0,0,0,0,0,0,2,2,2,0,0,0,0,0,0,0,4,0,0,6 ; Row 11
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,4,0,0,6 ; Row 12
    db 1,1,1,1,0,0,0,0,0,0,1,1,1,0,0,1,1,1,1,1 ; Row 13
    db 1,1,1,1,0,0,0,0,0,0,1,1,1,0,0,1,1,1,1,1 ; Row 14
    db 1,1,1,1,0,0,0,0,0,0,1,1,1,0,0,1,1,1,1,1 ; Row 15

level3_enemies:
    dw 112, 60,   1, 1
    dw 192, 36,  -1, 1
    dw 192, 96,   1, 1
    dw 275, 144, -1, 1

; --- Runtime Active Map & Enemy Buffers ---
active_map:
    times 320 db 0

enemies:
    times 16 dw 0
