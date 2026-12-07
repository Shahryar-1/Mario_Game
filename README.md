# Super Mario Engine

A 16-bit platform game written entirely in x86 assembly language (NASM) for DOS, running in VGA mode 13h (320x200, 256 colors).

**Course:** EL2003 – Computer Organization and Assembly Language  
**Institution:** National University of Computer & Emerging Sciences (FAST-NUCES), Chiniot-Faisalabad Campus  
**Semester:** 3rd semester students

## Overview

The player guides Mario through three single-screen levels (an overworld, an underground cavern and a sky level) and reaches the flagpole at the right edge of each one. Along the way the player collects coins, hits question blocks, and stomps Goombas while avoiding pits and side hits.

The project is a single `.COM` program that talks directly to the hardware: VGA video memory, the keyboard controller, the PC speaker and the vertical-retrace status port. It does not use any libraries.

## Features

- Three playable levels with different layouts: World 1-1, underground 1-2 and sky 1-3
- Smooth multi-key input through a custom INT 09h keyboard handler
- Tile-based collision for ground, bricks, question blocks, pipes and used blocks
- Gravity with a normal jump and a high jump
- Goomba enemies that patrol, turn at walls and ledges, and can be stomped
- Scoring, coin counter, three lives, pits and respawn
- Double-buffered rendering synchronized with the vertical retrace (no flicker)
- Transparent, mirrored 12x12 pixel-art sprites
- HUD and dialogs drawn with the BIOS ROM 8x8 font
- PC speaker sound effects (jump, coin, stomp, hurt, level complete)
- Game Over and Victory screens with restart

## Controls

| Key | Action |
|---|---|
| Left Arrow / A | Move left |
| Right Arrow / D | Move right |
| Up Arrow / W | Normal jump |
| Space | High jump (restart on the end screen) |
| R | Restart (on the Game Over or Victory screen) |
| Esc | Quit to DOS |

## Scoring

| Event | Points |
|---|---|
| Coin | 100 |
| Question block | 100 |
| Stomping a Goomba | 200 |
| Reaching the flagpole | 500 |

The player starts with 3 lives. A life is lost by touching a Goomba from the side or by falling into a pit.

## Requirements

- [NASM](https://www.nasm.us/) to assemble the source
- [DOSBox](https://www.dosbox.com/) 0.74-3 or later to run the game (or a real DOS machine with a VGA card)

## Build and Run

Assemble the source into a DOS `.COM` file:

```
nasm -f bin Game.asm -o GAME.COM
```

Run it in DOSBox:

```
dosbox
Z:\> mount c C:\path\to\project
Z:\> c:
C:\> GAME.COM
```

The game was tested in DOSBox at 3000 cycles. The sound effects use delay loops, so their length depends on the emulated CPU speed.

## Project Structure

The source code is organized into separate `.asm` files, with `Game.asm` serving as the entry point that includes each module via NASM `%include`:

| File | Responsibility |
|---|---|
| `Game.asm` | Entry point, start-up, main game loop, game states, and module includes |
| `keyboard.asm` | Keyboard interrupt handler (`INT 09h`) |
| `loader.asm` | Level loader (resets Mario and copies level map/enemies into active memory) |
| `physics.asm` | Mario physics, movement, tile collision, and tile lookup helpers |
| `gameplay.asm` | Collectibles, goal flag, Goomba enemy AI, and life/respawn handler |
| `graphics.asm` | Double-buffered VGA Mode 13h engine, scenery, tiles, 12x12 sprites, and vsync |
| `hud.asm` | HUD, Game Over / Victory screens, and BIOS 8x8 ROM font text renderer |
| `sound.asm` | PC speaker sound effects (`play_tone` via 8253 PIT channel 2 and port 61h) |
| `data.asm` | Game state variables and UI text strings |
| `sprites.asm` | 12x12 pixel-art sprite data (Mario, Goomba, coin) |
| `levels.asm` | Level tilemaps, enemy spawn tables (Levels 1–3), and runtime buffers |

## Known Limitations

- Sound effects use busy-wait loops, so the game pauses briefly while a tone plays.
- Levels are fixed single screens with four enemies each; there is no scrolling.
- Collision rules are simple and there is no invulnerability period after being hit.
- The back buffer is placed at `CS + 1000h` without requesting memory from DOS, so it needs enough free memory after the program.

## Team

| Name | Roll Number | Modules |
|---|---|---|
| Shahryar | 25F-0004 | 1–5: start-up and main loop, keyboard handler, level loader, level data, Mario physics |
| Sameer Arshad | 25F-0006 | 6–8: items, enemies and lives, graphics engine, HUD, text and end screens |

## Repository

https://github.com/Shahryar-1/Mario_Game