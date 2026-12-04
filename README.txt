BEVERLY HUB - ELDFORGE / FOURBLUES ADAPTATION
Build: 1.0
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

SOLVER-PHASE + SURFACE TRANSIT UPDATE - 2026-12-03
Based on the user-developed current source, not the previous Beverly snapshot.
Source 01: refreshMovementOwners reapplies existing physics/noclip owners in
PreSimulation; it never creates a permanent global physics owner. Guarded long
glides now use 32-stud surface raycast legs and actual short landing opportunities
every 1.8+ seconds; cliffs rise with bounded translation rather than a new teleport.
Original destination, speed settings, attack offsets and explicit instant requests
are retained. Unknown/steep surfaces fall back to the old direct path; this is not
proof of protection across unstreamed geometry.
Source 08: flight has one PreSimulation writer instead of a render writer, separate
Fly/Player noclip ownership, bounded dt, root-aware correction history and continuing
from the observed position. No server-state/ground attributes are forged.
Baseline observation: active Wolf 7/8 took precedence despite Bear selection;
external displacements 151.085 and 223.298 studs were observed.
Physics-only Bear trial: 30 seconds, 141 samples, 3 large glide corrections.
That trial did NOT fix the long-flight/through-hill failure and is not a pass.
First surface trial attempt: SaveManager.LoadJSON deferred callbacks restored Off;
zero active samples. Excluded, not counted as a successful movement trial.
The repeat used the settled config, selected E_Bear and ran Guild Hunts Only.
Offline regressions: 136 passed. Live outcomes are appended below after measurement.
Server snapback immunity, arbitrary manual long-flight immunity and universal bypass
are NOT established. The automatic path changes deliberately avoid long unsupported
chords; sparse physical landing checkpoints can add small travel pauses.

Surface iteration 1 long route: inbound completed; outbound timed out at 45.06s.
5 large observed frame jumps; maximum reported correction 388.937 studs.
This was a failed long-route trial, NOT a bypass success.
Iteration 2 moves glide writes onto PreSimulation, waits for sustained actual floor
contact (bounded 0.85s), and learns a speed cap only for destinations that cause
large external corrections. Each correction halves that route's effective speed
down to a WalkSpeed-derived floor; the configured global speed is not changed.
Route profiles are limited to 16 and are runtime-only. Unknown surfaces/forced
instant travel remain unproven. 138 offline regressions passed.

Adaptive iteration 2 inbound completed in 27.364s: 1 large correction (239.330 studs),
then route-local speed cap 72.5; 62 surface legs and 15 confirmed floor contacts.
Global glide speed 145 and user-adjusted Behind offset 7.7 were preserved.
This is continued/recovered travel, NOT zero-snapback or immunity.

Final integration: distant streamed targets previously entered the close-range
combat writer directly (5 large corrections in a 45s Bear trial).
stepCombatAgainst now routes approaches beyond 80 studs through guarded transit;
it rechecks target range before handing back to unchanged close-range geometry.
armCombatMovementGuard is shared by transit entry and the combat writer so missing
guards still fail closed before movement. User quest/gather/parry/UI work is retained.
Unified approach trial: 45.032s, 206 samples, 120 active glide samples, 65 surface
legs, 15 confirmed floor contacts. One large correction (317.198 studs), then
destination-local backoff to 72.5 and continued movement; combat corrections=0.
Do not report this as zero snapbacks or a controlled statistical comparison.
Final main.lua loaded at epoch 5; guard ready/active, idle PlatformStand false.
1.2s flight activation/cleanup smoke test passed with zero recorded corrections.
This is not a prolonged manual flight server test. Farm, Auto Quest and flight
are restored OFF after bounded tests. Speed 145, Behind offset 7.7 and fly speed 80
were preserved. 141 tests passed; block check and live execution succeeded.

WEAPON EQUIP FIX - 2026-12-03
Old ensureWeaponEquipped accepted any held Tool or the first non-name-filtered
Backpack Tool. Eldforge skills are also Tools, so this could select Threefold Slash
while EqWeapon was copper_sword. The new selector follows EqWeapon and weapon slot E,
rejects activateWithoutEquip/skill-catalog Tools, and verifies actual Character
parenting. It calls the same native EquipTool path as the game's E handler; it does
not press numeric skill keys or synthesize E (which can conflict with interaction).
Normal and burst rotations wait for verified readiness and use the returned weapon
UID, not a transient skill UID. Missing weapons wait; ready weapons are not toggled.
Live hot-applied without resetting hub/movement: selected iron_sword, E, non-instant
weapon drawn after sheathing. Exactly one equip attempt; five repeats made no more
attempts. Numeric skill Tools remained in Backpack. Farm/Quest states preserved.
20 new equip regressions, 161 total tests passed. Build/UTF-8 checks passed.
Core movement and safety modules are byte-identical to the pre-equip-fix baseline.

FLUFFY HUB LOGO
Original user-supplied pink cat: assets/fluffy-logo.png (1254 x 1254 PNG).
Original pixels/background are unchanged. SHA-256 is recorded in build_manifest.json.
09_logo_asset.lua resolves a packaged or cached PNG, otherwise downloads the repo
asset and registers it through getcustomasset (getsynasset fallback). Executors need
custom-image/filesystem support; unsupported/offline failures keep the default icon
instead of breaking the UI. No personal Downloads path is embedded in the script.
10_ui_builder.lua uses it for the header and the existing menu button. Image tint
is white and only the logo's theme color binding is removed, preserving pink across
themes without changing other UI elements. Images are loaded/cached once, not polled.
11 branding tests and 172 total regressions passed; main.lua builds from 11 modules.
Live in-game visual verification was unavailable: no MCP client connected.

LOGO V2 / CACHE-SAFE EXECUTION
Use this entry point for future updates:
loadstring(game:HttpGet("https://raw.githubusercontent.com/bevankeren/eldforge/refs/heads/main/loader.lua"))()
loader.lua creates a fresh bundle request on each execution. A connected-client
probe confirmed /main/main.lua was cached without the logo module, while the
/refs/heads/main path and a cache-busted request included the logo.
The executor also rejected nested custom-asset paths with Failed to publish asset
file. A flat root filename published successfully. The UI now uses a user-approved
256x256 PNG (49,117 bytes), cached as FluffyHubLogo-a15c144f340e.png. The original
1254x1254 PNG remains untouched at assets/fluffy-logo.png.
Native ImageLabels bypass cached icon adapters, preserve header/pill behavior,
and keep the pink colors. REGISTERED is distinct from READY; actual IsLoaded is
checked, including a bounded delayed check. Header and minimized-menu logos were
observed in game using the published custom URI. The complete cache-safe loader
is verified after pushing the matching bundle.

EXACT MOB IDENTITIES
Farm Specific Mob, Guild Hunt/Bounty and Auto Quest now share matchesMobType.
Bear no longer substring-matches Werebear or Mutant Bear; Spider also cannot match
Elite Spider by substring. Boss level annotations are normalized without deleting
variant words. Replicated species IDs and explicit boss names take precedence over
cosmetic plates. Known boss display aliases (e.g. Stag King -> Deer) are retained.
Friendly/tamed mobs are rejected; stale wrong quest hold targets are cleared.
16 new regressions, 200 total passed. Exact real-instance selector evaluation picked
Bear_14718 for all three Bear modes in an isolated selection probe; no quest switch
or remote attack was used by that probe. The user's Buffalo quest was restored.
Core movement block and the complete combat movement/action tail are unchanged.

AUTOMATIC SKILL EXCLUSION: LEAP SLASH
canAutoCastSkill blocks Leap Slash by normalized UID or GameData UID/name/display
name. Normal farm/quest/FastM1 rotation, gather burst and automatic weapon-art UID
selection share the same predicate. The blocked skill does not consume a cooldown
or prevent the next allowed skill. Other skills (including Leap Smash), M1 and
manual hotbar/key input are unchanged. No UI toggle or key hook was added.
Verbatim isolated baseline emitted leap_slash once in each rotation; patched normal
and burst rotations emitted zero. 12 policy regressions, 212 total tests passed.
No MCP client was connected; this was not a live animation test. Exec the loader
again after the push to apply the new bundle.

GROUNDED MOVEMENT DEFAULT - 2026-12-04
Prior live state: Behind mode, WalkSpeed 10, PlatformStand true, FloorMaterial Air,
zero root velocity, report hooks ready and corrections continuing (20 before reload).
The local StandStill client also contains root-position pullbacks. These observations
do not identify which server rule produced the earlier security-check kick.

S.ui.groundedMovement now defaults true. Travel > Movement engine selects Grounded
or the explicit Legacy CFrame engine. Grounded uses Humanoid.MoveTo, real pathfinding,
normal collisions and game-owned WalkSpeed. It overrides instant/glide preferences,
maps Above/Below combat positioning to Behind, and suppresses the effects of fly,
manual noclip, speed/jump overrides, underground gather and sky-heal ascent.
The legacy values remain stored; selecting Legacy re-enables the old risky behavior.
Grounded report hooks pass through to the game's original checks, not suppress them.

No-path errors have no teleport fallback. Native travel has cancellation checks after
path computation, bounded stalled-route retries and a 180-second maximum route budget.
Unexpected displacement ends the current route with a 2-second retry cooldown; three
events in 15 seconds latch a stop until an explicit Farm/Quest reset. Displacement
does not itself prove a server correction. This is NOT an anti-cheat bypass guarantee.

Validation: 302 offline tests passed, including 20 native/ownership regressions;
build block check and git diff --check passed. The first client disconnected before
the live walking smoke test started; its cause was not observed.
On the reconnected client, tests/test_grounded_live.lua completed ARRIVED: 7.575 studs
travelled toward a 10-stud nearby goal in 1.257 seconds (normal arrival tolerance),
18 samples, no PlatformStand, WalkSpeed 16 before/after and zero recorded corrections.
Subsequent probe: on Sand, PlatformStand false, report suppression inactive and zero
additional suppressed reports. No kick was present in that client's captured log.
This is a SHORT smoke test, not sustained farm/quest, long-route, or immunity proof.
Farm, Auto Quest and Gather were OFF before and after this new-session smoke test.
