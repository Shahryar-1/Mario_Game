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

