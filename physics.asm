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

; ============================================================================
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

