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

    ; 5-digit Score (AX = number, CL = color)
    mov ax, [score]
    mov bx, 56
    mov dx, 4
    mov cl, 0Eh                     ; Yellow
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

    ; "LVL 1-" at col 248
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
    mov bx, 80
    mov dx, 98
    mov ah, 0Fh
    call draw_string_buf

    mov ax, [score]
    mov bx, 184
    mov dx, 98
    mov cl, 0Eh
    call draw_number_buf

    mov si, str_restart
    mov bx, 64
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

; Draw 5-digit number: AX = number, CL = color, BX = X, DX = Y
draw_number_buf:
    push ax
    push bx
    push cx
    push dx
    push bp

    mov bp, dx                      ; BP = Y coordinate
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

