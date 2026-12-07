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
    mov dl, al                      ; Save result (AL must not be overwritten by POP)
    pop ax                          ; Restore probe X
    cmp dl, 1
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
    jz .enemy_done
    jmp .enemy_loop
.enemy_done:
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

