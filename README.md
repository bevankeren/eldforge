# Beverly Hub — Eldforge

Modular Luau suite for **Eldforge** (`PlaceId: 102667004801396`, `GameId: 9256885673`), built with **BeverlyLIB** (`Side` TabLayout, `SaveManager`, 9 themes, adaptive layout, search & script health).

## Build

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

Concatenates `src/*.lua` cleanly into `main.lua` (UTF-8 without BOM) and runs Luau block-balance verification on each module and the bundled output.

## Architecture (`src/`)

| Module | Responsibilities |
| :--- | :--- |
| `01_core_state.lua` | Epoch/unload guard, `BeverlyLIB` + `SaveManager` loader, full `S` state, 9 themes, AC-safe CFrame Glide engine (`PlatformStand` / no banned movers), Eldforge entity/zone/tool/data helpers |
| `02_combat_farm.lua` | Mob & Boss Farm (Nearest, Specific, Zone, Bosses Only, Guild Hunt / Boss Bounty target), Below/Above/Behind positioning, Sky Retreat Heal, Unified Combat Rotation (Melee, Brawler, Bow, Staff, Gun), Fast M1, Auto Class Skills, Auto Weapon Art, Auto Race Skill, Auto Forge Spirit, InstaKill |
| `03_parry_anim_db.lua` | Parry Engine (`PE`) calibration persistence (`BeverlyHub/Eldforge/parry_cal_v1.json`), JSON export, Eldforge AnimID & windup catalog (`Assets.Animations.Mobs`, `Weapons`, `SkillAnims`, `MobFx.MARKERS`) |
| `04_parry_runtime.lua` | 4-Layer Real-Time Parry & Dodge Runtime (`AnimationPlayed` + `MobFx` markers, `AttackState` windups, `BossSkillCue` / `MobCastAt` + `AddonFx` telegraphs, projectile scanner), Face Attacker, Auto Perfect Block (`0.15s`), Auto Perfect Dodge (`0.20s`), Smart AoE Evade, Auto PowerClash (`Mash`), Auto QteKit Solver, 3D Hitbox Visualizer, Floating Combat Log HUD |
| `05_lockon_progression.lua` | Lock-On System (Camera Lock, Face Target, `MouseHitUtil` & Bow/Staff/WeaponArt aim redirect, prediction + ping comp, FOV circle & reticle), Auto Stat Upgrades (`Strength`/`Stamina`/`Intellect`/`Agility`/`Spirit`) |
| `06_quests_activities.lua` | Auto Story & Main Quests (`Tutorial`/`AdventurerFn`, 27 ordered `SideQuestData` quests, `PlayerData.Quests` parser, `_SideQuestSpots`, NPC dialog/accept/turn-in, Boss Bounty, Guild Board Hunts & Promotion Trials), Auto Gather (Trees, Ores, Herbs, Coin Chests, Relics, Satchel Drops) |
| `07_world_fishing.lua` | Auto Fishing (`Fishing` remote + `QteKit`/bite solver + nearby water detection), Instant Teleports to all 7 Zones, 17 Landmarks, 18 Services, 12 Bosses, and 58 NPCs |
| `08_player_esp_safety.lua` | WalkSpeed / JumpHeight locks, AC-Safe Flight & Noclip, Infinite Stamina, No Dash Cooldown, hookless Fall Exempt + optional singleton AC Report Guard, Staff Detector (Group `739905547` + Admins), PlayerGuard, Nearby Retreat, Drawing ESP (Players, Mobs/Bosses, Coin Chests, Resources, NPCs), Player Chams, FullBright, FOV, No Screen Shake |
| `09_huds_unload.lua` | Server Hop & Rejoin, Discord Webhook notifications, Rare/Boss Spawn Notifier HUD, Draggable Player Radar HUD, Promo Code Redeemer, clean `EldforgeHub.Unload()` |
| `10_ui_builder.lua` | Full `BeverlyLIB` window across 5 categories / 10 tabs, DependencyBoxes, Keybinds, Themes, Config SaveManager & Diagnostics |
