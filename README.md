# Encore Again 2

https://yphil.itch.io/encore

A 3D retro-vector arcade space shooter built in **Godot 4** (GDScript).

The project is structured around procedural 3D vector/low-poly visuals, synthesized WebAudio-style procedural sound effects/music via `AudioStreamGenerator` / `AudioEffect`, and data-driven sector progression across 6 levels.

## Tech Stack & Architecture

* **Engine:** Godot 4.x (GDScript)
* **3D Assets:** Low-poly `.glb` meshes modeled in Blender (`res://models/`) with external `.tres` PBR/unshaded materials (`res://materials/`).
* **Audio:** Procedural synthwave loops and SFX generated in code (`sfx.gd`) with real-time low-pass filter sweeps and dedicated `Music`, `SFX`, and `Radio` audio buses.
* **UI / HUD:** 100% programmatic `CanvasLayer` UI (`game_hud.gd` & `lock_on_hud.gd`) with full keyboard + joypad focus loops and persistent `ConfigFile` preferences (`user://prefs.cfg`).

## Project Structure

```text
├── audio/          # Voice callouts & dry-fire/bonus samples (.wav / .ogg)
├── fonts/          # Custom HUD typography
├── materials/      # External Godot materials (.tres) for ship, missiles, and bonuses
├── models/         # Low-poly Blender exports (.glb)
├── scenes/         # Main world & entity scenes
└── scripts/
    ├── game_data.gd       # Autoload: sector configs, run persistence, high score & user prefs
    ├── sfx.gd             # Autoload: procedural synthwave generator, SFX pool & audio buses
    ├── player_ship.gd     # 6-DOF/arcade flight physics, laser heat, hull/lives & Aegis shield
    ├── missile_pod.gd     # Dual 6-round magazine system (unlocked dumb-fire vs. locked homing)
    ├── bonus.gd           # Data-driven bonus catalog (level gating, weighted rarity, 3D icon display)
    ├── world_spawner.gd   # Arena pillar lattice spawning & weighted bonus drops
    ├── enemy.gd           # Geometric drone AI archetypes (Dumb, Smart, Genius)
    └── game_hud.gd        # Programmatic HUD, tactical radar, pause/game-over menus & overlays
```

## Running Locally

1. Clone the repository:
   ```bash
   git clone <repo-url>
   ```
2. Open the project folder in **Godot 4.3+**.
3. Press **`F5`** to run the main scene.

## Controls & Debug Shortcuts

* **Move / Pitch:** `WASD` / `Arrow Keys` / Left Stick
* **Fire Laser:** `Space` / Left Click / Joypad `A`
* **Fire Missile:** `Enter` / `B` / Joypad `X` (consumes Homing mag when locked, Regular mag when unlocked)
* **Lock Target:** `Shift` / `Tab` / Joypad `Y`
* **Pause / Settings:** `Esc` / Joypad `Start`
* **Debug Keys:** `L` (skip to next sector), `1`/`2`/`3` or `B` (spawn test bonuses)
