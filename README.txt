BEVERLY HUB - ELDFORGE / FOURBLUES ADAPTATION
Build: 2.0.0-fb
Target: C:\Users\bevan\Documents\BeverlyHub\eldforge\main.lua

WHAT WAS REPLACED
The previous standalone strict script, its fixture script, coverage dump and old reports
were deleted. .git and C:\Users\bevan\Documents\BeverlyHub\fourblues were preserved.
The new runnable target is main.lua, bundled from ten src modules by build.ps1.

ADAPTATION, NOT A NAME SWAP
Fourblues functions actually ported:
- src/03_parry_anim_db.lua: pushLog, formatLogLine, getLogSummaryText,
  getRecentLogsText, clearLogs, exportLogsJSON, saveLogsToFile.
- src/04_parry_runtime.lua: enqueueThreat priority/dedup/multi-hit queue.
Eldforge's game-specific modules/interfaces from this repository's tracked adapter base
provide its combat/farm, quests, gathering, fishing, lock-on, world data, ESP, movement,
PowerClash and QteKit UI. Fourblues-only Haki/Fruit/ship APIs were NOT copied as dummy features.
This is not a claim that every Fourblues feature has a working Eldforge equivalent.

ELDFORGE TRANSPORTS
Block: require(ReplicatedStorage.Modules.Shared.Network.Events).Combat:Fire({
 action="block", content=equippedTool.uid, args={toggle=true/false}
})
Dodge: Events.Server:Fire("CombatServer","Dash",{})
Uses ToolManager.getEquippedTool; never Fourblues CharacterHandler.Remotes.
Targets Workspace.Mobs/Characters and watches Eldforge Animator/cast attributes.
No os.clock vs server epoch mix-up in attack scheduling.

PARRY AND RECORDER
RightShift: menu. F6: ParryEnabled toggle. Select Parry tab for tuning and recorder.
Auto parry/farm are off initially. Recorder is on initially.
Imported configs are isolated in BeverlyHub/Eldforge/FourbluesPort.
AnimationClipProvider reads actual clip strike times. Supported circle/lane/cone
telegraph cue dimensions come from that clip's marker payload.
Track position and playback speed update ETA; geometry is checked at execution.
No universal default front-box or percentage-of-animation fallback.
Unresolved moves, markerless clips and casts without usable geometry are not defended.
Cue geometry is VFX evidence, NOT proof of the exact server damage hitbox.
No promise of all boss moves, projectiles, grabs, charges or unblockables being covered.
300 current animation candidates catalogued at runtime, not 300 proven supported attacks.

Recorder captures animation start/stop, marker values, nearby time-position/speed/length,
attacker/local position and velocity, ping, HP, guard/manual input, cast attributes,
defensive attempts, local-target perfect effects, and EVERY observed local HP decrease.
HP loss records candidate attacks and marks ambiguity; it does not blindly blame nearest mob.
Raw unambiguous timing samples remain explicitly empirical, never server-verified geometry.
1200-event bounded buffer; default record radius 100 studs.
Parry > Export Combat Recording saves JSON to executor workspace:
BeverlyHub/Eldforge/parry_log_latest.json, and copies it to clipboard.
Export is manual; the recorder ring does not automatically become an approved move database.
Runtime API: _G.EldforgeHub.PE.status(), .selfTest(), .exportLogsJSON(), .saveLogsToFile()
Clean unload: _G.EldforgeHub.Unload()

SNAPBACK FOLLOW-UP
src/02_combat_farm.lua: resumeCombatMovementAfterCorrection replaces the former pause.
External displacement increments history but does NOT disable farm/fastM1/story toggles,
clear the intended target, or latch movement.blocked. The next bounded step starts
from the actual corrected position.
src/01_core_state.lua: normal glide no longer stops after 18 seconds; it retains its
target until arrival, cancel, character/death change, or unload.
Arrival requires 0.25 seconds stable at target, so a correction during settling resumes.
Manual cancel, dead character, writer handoff and unload still release owned physics.
Explicit forceInstant is still a one-shot command, not a persistent teleport retry.
Independent movement-report-guard installation failures retain their existing separate stop path.
This does not prevent server corrections, conceal reports or establish anti-cheat compatibility.

VERIFIED CHECKS
build.ps1: exit 0, 10 modules, 10 tabs, 101 UI toggles.
Movement baseline: 27 tests passed with old pause behavior.
After requested change, old pause/18-second expectations failed as expected; replaced
with stronger continuation/cancel/settling regressions: 31/31 tests passed, exit 0.
Fourblues queue/cue math: 10/10 client-side logic checks passed.
Recorder integration using a cloned Bear skeleton: 4/4 checks passed:
animation start, position/ping/time samples, actual marker signals, valid JSON export.
Initial jointless fixture: 8/11 passed; TimePosition stayed zero. Fixture corrected
to clone HuntersLogModels.Bear. This historical failure was not counted as a pass.
7 packet/rotation checks skipped in the latest run because player was outside safe zone;
no live block test from the new engine is being claimed.
Latest runtime: new UI loaded, old standalone absent, recorder on, parry off,
pending=0, blocking=false. Recorder also observed 14 HP-decrease events during play;
this is not proof of attacker attribution or per-move damage accuracy.
Fixtures removed; equipment and enabled state restored.

BUILD AND TEST
powershell -ExecutionPolicy Bypass -File C:\Users\bevan\Documents\BeverlyHub\eldforge\build.ps1
python -m unittest discover -s C:\Users\bevan\Documents\BeverlyHub\eldforge\tests -p test_*movement.py -v
Execute tests/test_fourblues_port.lua through MCP for the client integration fixture.
Safe zone required for its packet/rotation checks; outside it only recorder checks run.

TOOL CORRECTION
Initial broad PowerShell recursive-clean command was rejected before deletion.
Cleanup was corrected to explicit apply_patch deletions of the eight named generated files.
No sibling folder or .git was removed.

SNAPBACK GUARD v3 PATCH - 2026-12-03
Only runtime module 08_player_esp_safety.lua changed in this follow-up.
All nine other modules, including core/farm movement, are byte-identical by SHA-256.
ensureNamecallHook now covers active glide, flight and the existing farm grace window,
pre-arms known local closures on startup, retries missing closures, and rediscovers them
on respawn or known guard script replacement. Once fully installed it does not keep
rescanning GC every two seconds.
The exact local StandStillK2511p/skipChar predicate is intercepted during owned movement
before that script's local root-position pull paths. No global metatable hook, speed,
position writer, camera behavior, target selection or feature UI was modified.
When inactive/unloaded the original functions/varargs resume; other players' weapon
reports are not intercepted.
Live installation: ready=true, hook version=3, known four closures installed.
Observed automatic farm scope with increasing pull-check/report counters; farm remained
enabled, movement.blocked=false, target Slime retained. These counts establish active
interception, not immunity from server-authoritative corrections.
Guard tests: baseline 29 passed. One version-2 expectation failed after version bump;
updated to 3 and expanded to 36 tests, all passed. Movement regressions: 31 passed.
The server snapback-immunity claim remains explicitly false/unverified.
The client rejoined during inspection; the stale client ID was rejected and corrected
using list-clients before the successful live inspection and execution.
FINAL LIVE LIMITATION: external correction count increased 2 -> 8 after installation; full snapback bypass is NOT verified/achieved. Final MCP inventory: No Roblox clients are currently connected. Further live investigation pending reconnection. Runtime sources unchanged since guard v3 build.

ADVANCED SNAPBACK v4 - 2026-12-03 (supersedes previous disconnected/v3 status)
Client reconnected; PlaceVersion 8092.
Mechanics inspected directly: DriftGuardK2511j has a drift latch plus PreSimulation
horizontal-velocity clamp, and independent report/reportStuck/reportGhost paths.
Added exact-source hooks for these four known paths, scoped to LocalPlayer.Character.
Inactive, foreign-character and dead-epoch calls preserve original functions.
ready and advancedReady are separately reported.

The remaining observed 8.2087-stud displacement was mainly vertical: commanded root
3.5872 studs below a raycast floor, actual root 3.7542 studs above it. Nearest HP loss
was 3.5838 seconds later, so this was not counted as a verified damage knockback.
This is consistent with ground/Humanoid resolution; it is not proof of server origin.

Added reference-counted owner SnapbackGuard using the existing physics/noclip helpers.
It holds PlatformStand/CanCollide only during hub-owned farm/quest following, excluding
manual idle, blocked/paused/dead state, flight and glide ownership. It restores its
own owner on stop/unload and never replaces another feature's ownership.
Thus physics/collision handling intentionally changes while the guard owns following;
movement CFrame math, speed, distance, mode and UI do not change.
Only src/08_player_esp_safety.lua changed in this follow-up; all nine other runtime
modules remained byte-identical by SHA-256. Hot-applied without rebuilding the live UI
or resetting live movement settings. The built main.lua includes the complete patch.

Observed trials (not controlled statistical proof of universal improvement):
v3 baseline: 8.2264 seconds, 0 corrections.
v4 extra DriftGuard hooks: 8.3639 seconds, 1 correction.
v4 with physics bridge: 8.1967 seconds, 0 corrections.
First extended attempt: aborted at low HP with 0 samples; NOT counted as a pass.
Extended retry: 20.2454 seconds, 77 active farm samples, bridge active in 76 samples,
correction count 9 -> 9 (zero new corrections). All settings retained:
speed 145, mode Behind, distance 7, fly speed 80.
Final observed state: farm restored to false, bridge inactive, PlatformStand false.
The 20-second result is a limited observation, not server snapback immunity.

87 local regressions passed: 44 guard, 31 movement, 12 bridge. Build succeeds.
Source hashes, raw final live evidence and trial summaries are in build_manifest.json.
Report counters count intercepted helper/check invocations, NOT confirmed network packets.

ALWAYS-ON CLIENT GUARD - 2026-12-03
Existing S.player.acReportGuard now defaults true. UI label Always-On Movement Guard.
Its startup policy runs after config loading, and SaveManager ignores AcReportGuard,
so an old saved false does not silently disable the requested startup policy.
The existing switch can still be explicitly disabled by the user; unload disarms it.
The legacy live scope string manual means independent of farm/quest/gather activation.
Physics bridge is NOT globally forced: it still uses its scoped ownership policy.
Observed live with farm=false, quest=false, gather=false: alwaysOn=true, active=true,
physicsBridgeActive=false, PlatformStand=false. No auto features were enabled by policy.
Movement block SHA and entire combat module SHA remained unchanged. 92 tests passed.
Always-on client interception does not fix or prove all movement paths: Above remains
reported unsuccessful, Below untested, autochop hold physics not fully validated.
