# Fluffy (eldforge)

Modular Luau client utility and UI overlay bundled into `main.lua`.

## Structure

- `src/01_core_state.lua` — shared runtime state, configuration, themes, and movement primitives
- `src/02_action_loop.lua` — action loop, targeting, and skill dispatch
- `src/03_anim_catalog.lua` — animation catalog, event logging, and JSON export
- `src/04_timing_runtime.lua` — priority event queue, timing runtime, and bounds visualizer
- `src/05_target_progression.lua` — target tracking and progression helpers
- `src/06_task_runner.lua` — task runner, board workflows, and gathering
- `src/07_world_tasks.lua` — world tasks and navigation helpers
- `src/08_overlay_guards.lua` — character state, runtime guards, and drawing overlay
- `src/09_hud_lifecycle.lua` — session utilities, HUDs, and cleanup
- `src/09_logo_asset.lua` — local/remote asset loader
- `src/10_ui_builder.lua` — UI layout, save manager, and status bindings
- `build.ps1` — concatenates `src/*.lua` into `main.lua` and runs Luau block-balance verification
- `loader.lua` — remote bundle loader

## Build

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```
