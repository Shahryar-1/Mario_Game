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
    mov al, 11h                     ; Underground/Night dark (Level 2)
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

