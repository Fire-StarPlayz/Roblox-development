--[==[
PUSHY PENGUINS - DEVELOPMENT DOCS (non-executable; never required)
Last updated: 2026-12-16, Milestone 0 + 1
Tagline: Waddle. Slide. Climb. Race.

== 1. PROJECT STATE AT INSPECTION ==
Base: Roblox Platformer template + hand-built 13-part block penguin StarterCharacter.
- Penguin rig was R6: R6 ignores HipHeight and sat the body on 0.27-stud legs. Measured: sank 1 stud,
  stalled on 1-stud ledges, jump never fired. REPAIRED (kept original parts).
- Animate (R6 human keyframes), PenguinSlide (overwrote velocity each frame), CharacterLeanScript:
  ARCHIVED (disabled) in ServerStorage.Archive. Original rig backup: ServerStorage.Archive.StarterCharacter_Original
- Platformer controller (jump/coyote/double jump/roll/dash/long jump/stun/recover + server action
  replication): KEPT and EXTENDED.
- Template R15 action animations: disabled via Constants.USE_KEYFRAME_ACTION_ANIMATIONS = false.
- Template level (pastel garden) + Template Library: untouched. Original SpawnLocation DISABLED (not deleted).
- No suspicious third-party scripts found.

== 2. ARCHITECTURE ==
ReplicatedStorage.PushyPenguins.Config.MovementConfig      all movement tuning
ReplicatedStorage.PushyPenguins.Config.SurfaceDefinitions  traction categories (attr "Surface" or Material)
ReplicatedStorage.PushyPenguins.Client.PenguinAnimationController  (Client) procedural animation, one loop
ReplicatedStorage.PushyPenguins.Client.CheckpointController        (Client) toast/effects/return input
ReplicatedStorage.PushyPenguins.Remotes: CheckpointReached, RequestRespawn
ReplicatedStorage.Inputs.PenguinContext  (Input Action System) ReturnToCheckpoint: R / DPadDown / touch
ReplicatedStorage.Platformer.Scripts.Actions.BellySlide    NEW signature move
  Controller: + floor raycast, surface traction, jump buffer, per-action update() hook
  BaseSpecial: ground special = BellySlide (Roll kept, unused). BaseJump: slide -> momentum LongJump, buffering
  LongJump: speed override. ControlScript: cancels action on server teleport (attr respawnCount)
ServerScriptService.PushyPenguins.Bootstrap -> Services.CheckpointService.start()
StarterGui.PenguinHUD: Toast, ControlsHint, ReturnButton (touch only)
Workspace.World.PracticeArea.MovementLab: Milestone 1 test lab (LabSpawn)

CHARACTER: R15 semantics on original parts. HumanoidRootPart = single collider 2 x 2.6 x 2,
bottom 1 stud above feet (HipHeight 1). Visual parts: no collide/query/touch, massless. Same hitbox
for all players; sliding does not change it. RequiresNeck=false, BreakJointsOnDeath=false.

MOVEMENT: walk 22, JumpHeight 7.5, double jump +8, coyote 0.15, buffer 0.15.
BellySlide (Shift / gamepad X / touch Slide; press again to stand): entry speed+12 (min 26, max 70);
downhill +0.85*g*sin, uphill -0.3*g*sin; surface slideDecel; turn 150 deg/s * surface; ends < 11 st/s,
> 1.25 s airborne, wall hit (Stun wobble if >= 34), respawn. Jump within coyote -> LongJump at slide
speed clamped 32..58.

CHECKPOINTS: tag "Checkpoint" + attrs CheckpointId, Course, Order, Region. Accepted only if
Order <= highest+1. Earlier checkpoint = respawn point, progress kept. Y < -60 or tag "KillZone" ->
instant teleport back (no death). Death -> respawn at checkpoint. Progress in memory until Milestone 7.

SURFACES (accel / speed / slideDecel): PackedSnow 1/1/9, Snow .9/1/13, SlipperyIce .1/1.05/1.5,
RoughIce .35/1/5, DeepSnow .6/.65/32, Wood 1.1/1/18, Rock 1/1/24, Default 1/1/16.

== 3. MEASURED (Studio solo playtest 2026-12-16) ==
walk 22.0 | jump apex 7.6 | jump airtime ~0.60 s (~13 studs at walk) | slide entry ~33 |
slide decel snow ~9, ice ~1.5 st/s^2 | 14 deg ice hill 33 -> 70 cap in ~1 s | kicker at ~59 clears
18-stud gap | auto step-up 1 stud (2 needs jump) | ice stop ~0.4 s | fall teleport ~0.8 s.
Provisional limits: single-jump gap <= 10 safe / 12 max; double-jump gap <= 16; step <= 1;
single rise <= 6; double rise <= 13; landing pads >= 6x6.

== 4. TESTS (Milestone 1) ==
PASS: spawn/stand height, walk, jump, double jump, slide start/friction/downhill/cap/kicker,
surface detection, checkpoint toast + ordering rejection, fall teleport, death respawn,
controller + animation after respawn, no game-script console errors.
FIXED: uphill slide too punishing (SLIDE_UPHILL_GRAVITY added); KillZone was under the template
Baseplate (raised to y 1..5).
NOT VERIFIED: multi-client replication of slide pose, gamepad/touch on device, wall-bonk Stun, emotes.

== 5. KNOWN ISSUES ==
1. Mid-air double jump out of a slide loses horizontal speed (Humanoid air control).
2. All-black back makes flipper animation hard to read from behind.
3. Movement client-authoritative (template); plausibility checks still to do.
4. Shift also toggles mouse lock by default.
5. Template level unreachable (original spawn disabled).
6. ActionManager still uses ContextActionService; migrate Slide/Dash to Input Action System.
7. No persistence yet.

== 6. ASSETS ==
No purchased/third-party assets added; procedural animation only; built-in particle textures.
No Robux spent; nothing published.

== 7. ROADMAP ==
M2 parkour framework (batched server-time obstacles) -> M3 Village + Snowy Foothills -> M4..M11.
Recommended (needs your Studio settings): Server Authority (Workspace.AuthorityMode) before
Penguin Rush; evaluate Character Controller Library at the same time.
Full version: PushyPenguins_DevLog.md in the session folder.
== 8. MILESTONE 2: OBSTACLE FRAMEWORK ==
Model: an obstacle is a Model tagged "Obstacle", attribute ObstacleType, params as attributes,
PrimaryPart = the moving part (decor welded to it). Types (ReplicatedStorage.PushyPenguins.Obstacles.Types):
  Slider (moving platforms, gates) | Rotator (disks, sweepers, logs) | Oscillator (tilting ice, pendulums)
  Floater (bobbing glacier) | Cycler (disappearing/alternating, blink+shake warning, ghost when gone)
  Icicle (shake + floor marker, fall, regrow) | SnowballLane (client-local rolling balls)
  Wind (predictable gusts: warn streaks -> gust; push via VectorForce)
Runtime: ObstacleClient (one PreSimulation loop, BulkMoveTo, culled >350 studs). Every pose is a pure
function of workspace:GetServerTimeNow(), so all clients agree with no replication traffic, and the
server/validator can compute any pose. Platform AssemblyLinear/AngularVelocity set from motion so
penguins ride along. Obstacles are anchored and never moved by the server.
Hazards: parts tagged "Hazard" -> Stun knockback (KnockbackSpeed/KnockbackHeight attrs), 1.2s grace.
Detected client-side for your own penguin by Obstacles.EnvironmentEffects (called from Controller).
Definitions: Config.ObstacleDefinitions = difficulty Standards (maxGap/maxRise/minPlatform/minWindow/
maxMoverSpeed) from measured movement + catalogue of 16 segments (difficulty, mechanics, hazards,
race/checkpoint compatible, theme, time).
Library: ServerStorage.PushyPenguins.ObstacleTemplates (16 Segment_* models; Entry/Exit attachment
connectors; route surfaces carry Step). Built by Tools.ObstacleFactory (buildLibrary / buildCourse).
Validator: Tools.ObstacleValidator samples real motion over 14s and checks rise, gaps and timing
windows (both surfaces solid) per difficulty. 16/16 pass; verified it FAILS a widened gap and a
too-short alternating window.
Test course: Workspace.World.PracticeArea.ObstacleCourse (west of the lab plaza via PlazaWalkway),
all 16 segments, 17 checkpoints, CourseKillZone.
M2 tests PASS: moving floe carries penguin (<0.3 stud drift over a 20-stud cycle), rotating disk
carries (0.04 drift / 3s), cycler blinks then drops you at ~4.15s, pendulum knock 45, snowball bump
5.5 studs (stays on path), icicle hits only while falling, wind 160 drifts idle penguin ~3.6 studs
per gust, timed gates block then pass with real keyboard input, evaluate-all 40 obstacles 0.008 ms.
Tuning done: snowball knockback 42 -> 18 (was always knocking off path); wind 70 -> 160 (was negligible).
NOT VERIFIED: 2+ client sync visually (math is shared, untested with 2 clients), balance beams/logs/
tilting ice/floaters/slide sprint by real play, StreamingEnabled behaviour, mobile perf.
Known: hazards/riding are client-side (fits client-owned movement); server-side validation is later.

== M3-M7 + SHOP (2026-12-16) ==
WORLD: WorldBuilder / MountainBuilder (ServerStorage.PushyPenguins.Tools, edit-time, require(x:Clone()).build()).
 Village: spawn plaza, Boutique (BoutiquePrompt), race queue ring (tag RaceQueueZone) + RacePodium, campfire, pond,
 Slide Hill, Bumper Rink (tag BumpZone), 3 leaderboards, Mountain Lift (LiftPrompt). Mountain: 51 checkpoints, 6 regions,
 summit + ReturnPortal (hold E). Region starts 1,10,19,28,37,46. 18 Golden Fish (tag Collectible).
 NOTE: re-running MountainBuilder sets Summit RegionCount=5 (should be 6); re-normalise afterwards.
SERVICES (order): PlayerDataService, CheckpointService, MountainService, RaceService, BumpService, ProgressionService, CosmeticService.
- PlayerDataService: key User_<UserId>; store PushyPenguins_PlayerData (_DEV in Studio); schema v1+migrations; UpdateAsync;
  session lock (600s stale); backoff retries (403 fails fast); unsaveable on load failure; autosave 120s; BindToClose.
- ProgressionService: Snowflakes/XP/levels, 18 achievements, first-time rewards, daily bonus, fish, region lift, race rewards,
  OrderedDataStore boards PP_FastestAscent / PP_RaceWins / PP_Summits.
- RaceService: Waiting > Intermission 20s > Generating > Loading > Countdown 3s > Racing (180s max, 35s grace) > Results 9s
  (podium) > Cleanup. 2-12 ranked; solo = unranked practice after 20s. Modes Classic/Pushy/Classic/Slide; Easy/Med/Med/Hard;
  every 4th round Daily Course. Finish requires all checkpoints and time >= 0.4x estimate.
- Race.CourseGenerator: seeded+deterministic, weighted pool, no repeats, hard-in-row cap, overlap check, per-segment validator,
  fallback beginner course. Built at (0,1400,3200).
- BumpService: BumpZone or Pushy Race only; 2s cooldown, 1.6s protection, 3 hits/target/20s, no bumps near checkpoints.
  Input via BumpContext InputAction (E / ButtonX / touch).
- CosmeticService: 30 cosmetics, Snowflake shop, level/achievement/pass unlocks, secure ProcessReceipt (saved receipt ids).
MONETIZATION: Config.MonetizationConfig - all ids 0 (placeholder, shows "Coming soon").
VERIFIED: checkpoints 1-51 + summit rewards, portal, solo race end-to-end, cheat finish rejected, 36 courses valid,
  fish pay once, shop validation, cosmetics render.
NOT VERIFIED: DataStore saving (Studio API access off), leaderboards, multiplayer races/bumps, real purchases, devices.

== M8/M9 PASS + LIVE MONETIZATION (2026-12-16, later) ==
MONETIZATION (created via Open Cloud, ids in Config.MonetizationConfig):
  Passes: Aurora Collection 2127186912 (149), Royal Penguin Pack 2126773038 (99), Party Penguin Pack 2124147228 (79)
  Products: 500 Snowflakes 3747004858 (49), 1500 Snowflakes 3747004863 (129), 4000 Snowflakes 3747004867 (299),
            Village Fireworks 3747004873 (25). Default icons - upload custom icons in Creator Dashboard.
COSMETICS: builders moved to ReplicatedStorage.PushyPenguins.CosmeticBuilder (shared by server + Boutique).
  Each accessory is measured against the rig (head box, face patch, eyes, nose, belly, arms) and placed
  outside it with a 0.03 gap. Rest-pose box-intersection test: all 17 accessories clear except the
  beanie/viking/cap shells, which intentionally enclose the head top (0.05 larger every side).
  Missing color2 now falls back to a lighter tint of color (fixed a nil-colour crash).
BOUTIQUE: rotating try-on preview (ViewportFrame "TryOn"); tapping a card tries the item / whole pack on.
  Fixed 720x520 design size + UIScaler (Client) shrinks big panels only when they'd overflow (min 0.55).
  Menu buttons and tabs now respect LayoutOrder (Shop, Goals, Settings).
WORLD: Workspace.World.Backdrop - 38 distant low-poly peaks (CornerWedge pyramids, snow caps,
  non-colliding, ModelStreamingMode Persistent). Mountain flanks got 14 terrain rock ribs + 147 rock
  chunks to break the "tiered cake" silhouette; all placed >=10 studs from every Route/Summit/Collectible part.
VERIFIED: passes/products exist (Open Cloud 200s); Boutique preview + try-on (no Snowflakes spent);
  DataStore save round trip in Studio (setting survived stop/restart, DataSaveable=true).
NOT VERIFIED: real Robux purchase flow end-to-end; multiplayer races/bumping; devices; accessory fit
  during animations (only rest pose tested).

== HIGH-ALTITUDE OBSTACLES + WIND (2026-12-16, later) ==
WIND TYPE (Obstacles/Types/Wind): attribute Mode = "Gust" (default) | "Steady" (updraft vents, zone
  LookVector up) | "Rotate" (ObstacleClient spins the zone at RotateSpeed deg/s; welded parts such as
  a weathervane arrow follow, so the arrow always shows the live wind direction). StreakRate attr.
  Measured: upward wind only lifts an AIRBORNE penguin (ground controller holds you down); at
  Strength 260 vs Gravity 160 a jump rose ~130 studs. Vent A uses 215 -> apex ~28 studs.
SHELTERS: parts tagged "WindShelter" block a zone's sideways push when within 7 studs upwind
  (EnvironmentEffects raycast). Verified: 0 force behind the wall, full force from the open side.
CRUMBLE: parts tagged "Crumble" (attrs CrumbleDelay, Respawn) shake, crack (sound), fall and regrow -
  LOCAL to each player (CrumbleClient), so nobody can break the path for others. Verified.
NEW SEGMENTS (ObstacleFactory, take (length, hard) to fit an exact route gap):
  GaleSteps (Advanced) alternating crosswinds + shelter walls; UpdraftLeap (Advanced, not in races,
  ledges marked Assisted so the validator skips the jump-height rule); CrumbleRun (Advanced) cracked
  ice + pulsing headwind; WeathervaneSpin (Expert) rotating wind over pillars.
  Added to ObstacleTemplates; Hard races now roll GaleSteps/CrumbleRun (12 courses, 0 fallbacks).
MOUNTAIN SWAPS (old models in ServerStorage.Archive.MountainSegments_Replaced; exits match to 0.00):
  R5_03 CrumbleRun, R5_06 GaleSteps, R5_08 UpdraftLeap, R6_02 WeathervaneSpinHard,
  R6_03 CrumbleRunHard, R6_04 GaleStepsHard. Terrain corridor of air carved above each (12 wide).
  NOTE: MountainBuilder.Regions now lists the new segments, but a rebuild would build the normal
  (not hard) variants and wipe the terrain ribs/backdrop work - avoid rebuilding.
ATMOSPHERE (Client AltitudeAtmosphere): ambient wind loop (9125742262) swells from y300 to y560,
  louder in wind zones; gust whoosh (6438066124) on entering a gust; blowing snow streaks around the
  camera by altitude (reduced with ReducedWeather). Ice crack sound 9114858583 in CrumbleClient.
NOT VERIFIED: full hand-played runs of each new segment by a human (mechanics were tested by placing
  the penguin; difficulty feel needs real playtesting); audio on mobile.

== SIGNS, AUDIO, M9/M11 (2026-12-16, latest) ==
SIGNS: every sign is built by ServerStorage.PushyPenguins.Tools.SignTool (build + place). Boards are sized
  from their text, posts stand at the board SIDES (never over the text), SurfaceGuis use LightInfluence 0,
  padding, max text size and ClipsDescendants. place() faces the sign at the village hub (-120,40,120),
  stands it on the ground and nudges it until it is clear of parts, terrain and route surfaces.
  Old sign parts are in ServerStorage.Archive.OldSigns. Signs live in World.Village.Signs,
  World.Mountain.Signs and World.PracticeArea.MovementLab.Signs.
  Village directory board arrows are relative to a viewer standing at the hub.
  Exceptions: Crystal Caverns is a banner between its gate pillars (no free ground in the cave; it faces
  the hub). Lab step heights are painted on the step blocks. Race-course segment signs turn toward the
  hub but at most 45 deg from the course heading so racers can read them (CourseGenerator.fitSegmentSign);
  a sign that would clip is removed. Podium rotated side-on to the hub; winners now face the hub.
  Leaderboards: big gold title + auto-fitted list.
AUDIO (Client GameAudio): village music APM "Sunspots underscore" 9045562236, race music APM "Look At Me
  Now (b)" 9040185984 (crossfade by height; ducks above y420 for wind). SFX: checkpoint/collectible =
  template coin 18195448182, countdown beeps = PSE 9118777437, finish/achievement/summit sting = APM
  9041792228. Settings panel has Music/Effects volume (saved musicVolume/sfxVolume -> attributes).
ECONOMY: 8 prestige shop cosmetics (800-2500 snowflakes, ~11.7k total) as long-term goals; first summit
  pays ~1.6k, old shop total was only 2.55k. Cosmetic only, reuse clip-tested shapes.
M11 SELF TEST: print(require(game.ServerStorage.PushyPenguins.Tests.SelfTest).run()) in a PLAY session.
  Last run: 7 pass / 0 warn / 0 fail (98 signs, 44 segments, race seeds, ids, settings, 38 cosmetics, perf).
RELEASE CHECKLIST (needs a human):
  [ ] Play the full mountain by hand, especially Frozen Peak + Summit (new wind/crumble segments)
  [ ] Multiplayer test with 2+ real players (races, bumping, podium, crumble is per-player)
  [ ] Buy one pass + one product with real Robux after publishing (prices already live)
  [ ] Listen to the music/SFX picks (chosen from descriptions, not by ear)
  [ ] Experience questionnaire / maturity label, icon + thumbnails, then publish
]==]

return nil

== PLAYTEST FIXES (Dec 17) ==
- Slide Hill reset: ObstacleCourse.CourseKillZone (top y18) stretched over the whole Movement Lab lower lane (floors y11).
  Now x -415..-322 (course only). MovementLab.KillZone spans y -2..8 (basin floor is y6, lab floors y11+).
  CheckpointService also resets anyone whose root/feet are inside a KillZone box (Touched alone can miss it).
- Snowflake Lodge moved off the Practice Lab path (now ~(-214,80), door faces the path). Both lodges are
  hollow cabins ("Cabin" model): doorway, fireplace, lamp, rug, benches (Seats).
  Snowflake Lodge cocoa counter: ProximityPrompt tagged "CocoaPrompt" -> ProgressionService gives a held
  CocoaMug (ServerStorage.PushyPenguins.CocoaMug, 30 s, looks only) + achievement "CozyCocoa" (15).
  Ranger Hut: trail map board inside.
- Signs: every village sign >= 2.5 studs from paths and outside the plaza disc (r34); directory arrows
  recomputed for its new spot. Lab lane signs replaced by floor "LaneLabel"s at both ends of each strip.
  Slide Hill sign is an overhead banner across the slide top. Lab/mountain signs >= 2 studs from walkways.
- Blank dark-blue walls: WindSign plaques removed (factory + world); every board now has text on both
  faces (BackGui/FrontGui; leaderboard BoardGui placeholders in edit).
- Removed from lanes: old LabSteps (ServerStorage.Archive), a lantern and a log bench nudged off.
- SelfTest has a "walkways" suite covering all of the above.
- Follow-up: sign/path checks now sample each part's whole footprint every 1.5 studs (corner-only checks
  missed long boards crossing a path mid-span). Moved Sign_PENGUINRUSH (now beside the path before the arch,
  sightlines from the path verified), Sign_MountainLift, Sign_SlideHill, Sign_PENGUINMOVEMENTLAB.
  Race entrance bunting: free ends now tied to BuntingPole (+ gold BuntingPoleCap) parts in the ground.

--[[
AVALANCHE RUSH LINK (2026-12-18, owner approved changing this place):
- AvalancheTravelService (in Bootstrap): big calm portal 63 studs in front of VillageSpawn at (-120,40,195):
  24-stud ice arch, soft cyan glow, tall pale beacon, floor ring, sparkles, large "AVALANCHE RUSH" sign.
  Walk in or use the prompt -> saves the profile, then TeleportAsync to place 114245263790365. No teleport data.
  Studio shows "Travel only works in the live game". ProgressClient shows "Travel" RewardEvent messages.
- Catalog sync: MonetizationConfig has the 4 AR passes (AR_RacingPack 2129978586, AR_WinterPack 2130152550,
  AR_TrailPack 2130428543, AR_SupporterPack 2129936583) - shown in the Boutique Packs tab, buyable here, granted
  on join. CosmeticsConfig has the AR_* items with the same ids/colours as AR (pass items + source "avalanche"
  items earned in AR, shown as "Earn it in Avalanche Rush"). AR helmet style is not listed (no builder here).
  Verified in Studio: the creator account's AR pack items equip and render here; an un-earned AR item says Not owned.

=== WINTER FUN SHOP DROP - 2026-12-18 ===
Six new Snowflake items in CosmeticsConfig (also in Avalanche Rush's Shared.Cosmetics with the same ids and
prices, so buying in either game owns it in both): Color_Snowman 400, Hat_PomBeanie 300, Scarf_MintSwirl 350,
Goggles_Sunny 600, Trail_SnowballBounce 900, Cape_SledHero 1600. Existing styles only (beanie/scarf/goggles/
cape/trail/color); each was build-tested with CosmeticBuilder.

=== SNOW DAY DROP + MYSTERY BOX ITEMS - 2026-12-18 ===
- CosmeticsConfig: +16 "Snow Day" Snowflake shop items and +10 Avalanche Rush Mystery Box items
  (MB_ ids, source = "mystery", fx = "sparkle"), same ids/colours/styles as AR's Cosmetics module.
  Mystery items are found only in AR's mystery boxes (free, never sold: CosmeticService only sells
  source = "shop"); they are wearable here once owned (shared profile owned[id]).
- CosmeticBuilder: fx = "sparkle" adds a soft two-colour shimmer; CosmeticService.applyColor adds
  torso sparkles for sparkle colours. BoutiqueClient labels Mystery items "Avalanche Rush Mystery Box".
- Tested in Edit: all 26 items build on the penguin (8 accessories with sparkles); playtest console clean.
]]