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

