--[==[
PUSHY PENGUINS: AVALANCHE RUSH - DEVELOPMENT DOCS (non-executable; never required)
Last updated: 2026-12-17, Milestone 0 + 1
Tagline: One mountain. Dozens of penguins. Pure downhill chaos.
Full log: AvalancheRush_DevLog.md in the Claude session folder.

== 0. PLACE STATUS ==
* Built in a NEW LOCAL place (Baseplate template) because Open Cloud refused to add a place to the
  Pushy Penguins experience (POST /universes/v1/user/universes/10504567160/places -> 403 for the
  assistant token). TO DO BY A HUMAN: add a place to experience 10504567160 (Asset Manager > Places >
  Add New Place, name "Avalanche Rush"), then File > Publish to Roblox As... over that place.
* Pushy Penguins (place 116939846053022) was only READ. Not modified.
* Shared bundle waiting in data store PP_DevTransfer key bundle_v1 (base64 SerializationService):
  StarterCharacter, CosmeticBuilder, PP Config folder (Movement/Surface/Obstacle/Progression/Achievements/
  Race/Cosmetics/Monetization), PenguinAnimationController, PlayerDataService, CosmeticService,
  ProgressionService, GameAudio, UIScaler, Lighting snapshot. Load it once this place is in the
  same universe (Milestone 8): Base64Decode -> DeserializeInstancesAsync.

== 1. REUSED FROM PUSHY PENGUINS ==
* StarterCharacter: the 13-part block penguin, byte-identical (R6 Humanoid, root 2x2.6x2 = the only
  collider, HipHeight 1, attribute PenguinRig). Gravity 160, walk 22, JumpHeight 7.5 as in PP.
* SurfaceDefinitions: same names / Surface attribute / Material map / shared fields; AR adds
  downhill, traction, maxSpeed (PP ignores them).
* PenguinAnimationController: same joints, single loop, idle/waddle/emote poses; new slide poses.
* NOT reused: PP Platformer controller + BellySlide action (stand-and-walk controller, slide ends
  < 11 st/s, ContextActionService). Avalanche Rush needs slide-by-default, so it has its own
  controller. The lobby uses the default Humanoid walking (same walk/jump values as PP).

== 2. ARCHITECTURE (Milestone 1) ==
ReplicatedStorage.AvalancheRush
  Config.SlidePhysicsConfig   every slide tunable (see values + comments there)
  Config.SurfaceDefinitions   shared with PP (see 1)
  Shared.SlideStates          state names + isSlideControlled()
  Shared.SlideMath            pure math (downhill, projectOnPlane, rotate, insideBox, turnRate)
  Remotes: SlideState (client->server state), RunEvent (Start/Finish/Recovered/Restart, logged only),
           RequestRecovery (reserved)
  Client (Scripts, RunContext Client):
    PenguinSlideController  state machine + physics (one PreSimulation loop)
    PenguinAnimationController
    CameraController        Scriptable chase cam while sliding, Custom in lobby
    SlideHUD                speedometer, timer, feedback pops, controls card, touch buttons
ReplicatedStorage.Inputs
  AvalancheSlideContext (Priority 2000, Sink, enabled only while sliding):
    Steer (Direction2D: A/D, Left/Right, Thumbstick1, DPad), Jump (Space/ButtonA), Brake (S/Down/ButtonL2),
    TouchSteerLeft/Right (touch UIButtons bound at runtime by SlideHUD), ForwardSink (W/Up do nothing)
  AvalancheGlobalContext (always on): Restart (R / ButtonY)
ServerScriptService.AvalancheRush: Bootstrap -> Services.CharacterService, Services.SlideValidationService
ServerStorage.AvalancheRush.Tools.TestCourseBuilder  (edit-time; require(x:Clone()).build())
Workspace.World.TestCourse (generated)
Collision groups: Penguins (root; not colliding with Penguins in M1), PenguinVisual (all visual parts;
  collides with NOTHING - R6 Humanoids force Torso CanCollide on and the flat sliding Torso dragged).

== 3. HOW THE SLIDE WORKS ==
Humanoid.PlatformStand while sliding; root friction 0. Each physics step: READ root velocity (walls are
respected), split into ground-tangent + normal parts; tangent part gets steering (heading rotated about
the surface normal), traction (velocity follows heading; ice = 0.22 so it drifts), slope accel
g*sin*0.9*surface.downhill, friction slideDecel*0.6, drag 0.0065 v^2, carve loss, brake, anti-stall push
along the course Flow, soft cap; normal part replaced by a hover spring (RideHeight 1.55); WRITE back.
Ground = 3 rays (centre/front/back) averaged, MaxGroundAngle 55, SnapDistance 1.6 (crests stay glued,
ramp lips launch). Airborne = engine gravity + air steering (45% of 60 deg/s), horizontal cap 100.
AlignOrientation aligns belly to the smoothed normal and the heading.
Assists: course assist (heading eases to Flow at up to 60 deg/s when you are not steering and > 12 deg off),
soft edges (outward speed cancelled within 3.5 studs of a SoftEdges piece edge), auto-align if facing
> 75 deg away, bump DEFLECT (slide along what you hit, min 16 st/s), stuck by PROGRESS (no 8-stud
progress for 1 s -> sidestep nudge toward centre; 3.5 s -> relocate to last RecoveryPoint), fall
> 60 below the recovery point or OutOfBounds zone -> relocate, 1.5 s protection after relocation.
World tags: SlideStartZone, FinishZone, RecoveryPoint(Order, SpawnOffset), BoostPad(Boost, Duration),
SnowPile(Slow), OutOfBounds, LobbySpawn. Course pieces: attrs Surface, Flow, SoftEdges; berms: Berm.

== 4. MEASURED (Studio solo playtests, 2026-12-17) ==
Test course: 7 legs, 169 pieces, 170-stud drop, ~1.1 km.
Slide start 26 st/s; 16 deg slope reaches the 78 cap in ~1.1 s (28.7 -> 77.3 over 1.05 s).
Brake: 72.7 -> 49.6 in 0.5 s (~46 st/s^2 incl. slope). Real keyboard D -> steer 1.0 within ~0.25 s.
Full runs after fixes: AUTOPILOT 16.47 s, 99% of run time sliding (not airborne), 1 bonk.
NO INPUT AT ALL 20.98 s, 99% sliding, finishes (course assist + soft edges + recovery).
Kicker launches at ~68-75 st/s, ~0.25 s air. Respawn after death -> controller back to LobbyIdle.

== 5. TESTS ==
PASS (executed): spawn height (root 2.57 above pad), start gate dive, sliding, slope accel, cap,
keyboard steer/brake via Input Action System, jump buffer path (kicker/airborne/landing states),
boost pad, snow pile slow + wobble, solid snowbank bump + deflect, stuck nudge + relocate, OOB
relocate ("Back on track"), finish detection + celebrate + timer, restart (R / START), respawn,
server state replication attribute, DevTouchMovementMode switched by server, no script errors.
FIXED during testing: Torso collision drag (PenguinVisual group); stuck timer reset by nudges
(progress-based); recovery points missed when airborne (70-tall zones); landing feedback spam;
banked turn too tight for 78 st/s (132 -> 204 long, bank 16 -> 20); berm pin (soft edges);
snowbanks on the centre line straight after a recovery point (moved to the sides); client could not set
DevTouchMovementMode (moved to server).
NOT VERIFIED: Space jump by real key press (jump path verified via kicker/coyote only), gamepad and
touch on devices, 2+ clients (others' poses via ReplicatedSlideState), mobile performance,
how it FEELS to a human (all runs were scripted).

== 6. KNOWN ISSUES ==
1. Place not saved/published yet (see 0). Everything is in Studio memory until File > Save.
2. Autopilot still takes 1 bonk per run (location not yet identified; likely turn exit berm).
3. Movement is client-authoritative (like PP). Server only rate-limits states and logs implausible speed.
   Recommend Server Authority (Workspace.AuthorityMode, needs your Studio setting) before races (M5).
4. Penguins pass through each other (M1). Controlled bumping in M5/M11.
5. Scenery is placeholder (valley floor, no trees/mountain). Lobby is just the start platform.
6. Camera has no manual orbit while sliding (by design for M1).
7. Workspace.PlayerScriptsUseInputActionSystem not changed (needs your Studio setting; not required).

== 7. ROADMAP ==
M2 downhill course framework: segment templates with Entry/Exit connectors (like PP ObstacleTemplates),
progress volumes + route graph, recovery spacing standards, course validator.
M3 obstacles (snowballs, glacier spikes, moving ice, warnings) reusing PP Kinematics/ObstacleTypes math.
M4 Great Avalanche (8 regions). M5 race state machine (server-authoritative timing). M6-M13 per brief.
]==]

--[[ ===================== MILESTONE 2 (2026-12-17) =====================
Course framework + progress + NPC sliders. Place is now saved in experience 10504567160 (place 114245263790365).
* Segments: each course leg is a Model with attributes Segment, SegmentIndex, SegmentType (Slope/Turn/Ice/Jump/
  Obstacles/Recovery/Finish), Length, Surface, EntryCFrame, ExitCFrame (connector frames for future template chaining).
* Route data: TestCourseBuilder writes ReplicatedStorage.AvalancheRush.Courses.<CourseId> (generated; rebuild, don't
  hand-edit): centre-line nodes {x,y,z,up,width,segment}, finishOffset. StreamingEnabled-safe (clients never scan parts).
* Shared.CourseRoute: load(id), project(pos, hint) -> dist, lateral, index, seg, height; sample(dist); finish distance.
* ProgressTrackingService (server, 5 Hz): player attrs RaceActive, Progress, Placement, Racers, Segment,
  ServerRunTime, BestRunTime, ProgressFlags. Rejects implausible progress jumps and finishes not seen near the line.
  Server run time is the authority (client timer cosmetic). Fires RunEvent "Finished" to the client.
* PenguinSlideController: fall detection now uses route height (old check compared to the recovery zone centre,
  30 studs above the slide -> false "Back on track!" relocations on steep slopes).
* NpcSliders (client): 5 NPC penguins per client (no network cost), named, coloured scarves, same slope physics,
  rubber-band toward the player except the final 15% (real race), avoid the player, hop kickers, celebrate at finish.
  Not in the player list. Asset: ReplicatedStorage.AvalancheRush.Assets.NpcPenguin (rig copy, no Humanoid).
* RaceHUD (client): progress rail (you cyan / players white / NPCs grey), placement "2nd / 6", region banners,
  official server time banner.
* Tools.CourseValidator: validate(course) -> report. TestCourse: 0 errors, 0 warnings.
Tests: 2 autopilot runs with NPCs: official 15.20 s / 16.43 s (client 15.18), pack stays 10-50 studs away,
no console errors. NOT verified: multiple real players, mobile perf with NPCs, NPC look up close.
Next: M3 obstacle framework (snowballs reusing PP kinematics, glacier spikes, moving ice, warnings).
]]

--[[ ===================== MILESTONE 3 (2026-12-17) =====================
Obstacle framework.
* Shared.Kinematics: REUSED VERBATIM from Pushy Penguins (keep identical). Shared.ObstacleTypes: Slider (ice wall),
  Pendulum (swinging boulder), Spinner (rotating bar), Popper (glacier spikes with warning glow), Roller (giant
  snowball following the route, rises/sinks at the ends). pose(params, t, base, route) -> CFrame, active, telegraph.
* Obstacle model: tag AR_Obstacle, attrs Kind, BaseCFrame, RouteDist, per-kind params; PrimaryPart = hazard volume;
  parts with Follow=true move rigidly; part "Warning" = telegraph. Hazard parts never collide/query/touch.
  ModelStreamingMode Atomic.
* Client.ObstacleClient: animates from workspace:GetServerTimeNow() (no motion replication, all clients agree),
  updates within 450 studs (rollers always), math-overlap hit test on your root -> player BindableEvent
  "Knockback"(dir, strength, label). Publishes RaceRegistry.hazards / hazardOverlaps.
* PenguinSlideController: Knockback handler (keeps 60% speed, side push, Bumped, 1.2 s protection, fires RunEvent "Hit").
* NpcSliders: look-ahead dodge (skill based) and bonk (slowdown + hop) on hazards.
* TestCourseBuilder: new leg 6 "Glacier Gauntlet" (spike pair, sliding wall, pendulum, spinner); 2 rollers on
  the Long Slope. CourseValidator checks obstacle kind/pose and the 40-stud clearance after recovery points.
  Validator: 0 errors, 0 warnings (route 1206 to finish, 8 recovery points, 7 moving obstacles).
Tests (solo, autopilot): full run 18.27 s official with 1 spinner hit; obstacles animate; knockback works; no errors.
IMPORTANT: Workspace.AuthorityMode was found set to Server, which stops this client-authoritative controller
(client can't move its root). Set back to Automatic. Converting the slide controller to Server Authority
(shared BindToSimulation module, state in root attributes, InputContext under each Player) is its own milestone.
Known: an occasional "Unstuck!" relocation per run (location not identified); spike wedges look blocky.
Next: Server Authority conversion (recommended before M5 races) or M4 The Great Avalanche course.
]]

--[[ ===== M3.1 momentum fix (2026-12-17) =====
User feedback: small elevation changes and borders bonked you backwards and killed top speed.
* PenguinSlideController: any per-step speed loss > SeamLossTolerance (2) is a contact. Only isHardObstacle()
  contacts (CanCollide parts WITHOUT a Surface/Berm attribute, e.g. snowbanks) can bonk, and only above
  BumpSpeedLoss. Surface contacts (piece seams, landings, crests, berms) restore the speed and redirect you along
  the border. Recovery Flats now has berms too.
* Tests: autopilot 18.6 s (only hit: spinner), no input 19.3 s (was 22.3 s; hits: snow pile, spikes, spinner), max 85.
* AuthorityMode: the user DID intend Server Authority. It is set to Automatic only until the controller is
  converted (next milestone). Conversion plan (rbx-server-authority skill, "Convert" workflow):
  ReplicatedStorage.Simulation entry module + Client/Server scripts, one BindToSimulation; group "Sliding" ports
  stepSlide; all per-player state (state, heading, steer, timers, lastRecoveryOrder, run start, boost/protection
  end times) moves to attributes on HumanoidRootPart, time() instead of os.clock, no remotes/feedback inside the
  sim (renderers read attributes); GameplayContext InputContext under each Player (SteerAction Direction2D,
  SlideJumpAction, BrakeAction, RestartAction) replacing ReplicatedStorage.Inputs; NPCs/obstacles/HUD stay client
  cosmetics; obstacle knockback becomes a sim-side overlap test (pose is a pure function of time).
]]

--[[ ===================== SERVER AUTHORITY CONVERSION (2026-12-17) =====================
Workspace.AuthorityMode = Server (ON). The slide controller now runs in the shared simulation.
* ReplicatedStorage.Simulation (entry module, Roblox template; Client + Server starter scripts): ONE
  BindToSimulation at 60 Hz. Clones ServerStorage.AvalancheRush.InputTemplates.GameplayContext (SlideSteer,
  SlideJump, SlideBrake, TouchSteerLeft/Right, ForwardSink; Enabled, Sink OFF) and GameplayGlobalContext
  (SlideRestart: R / ButtonY / HUD START) under every Player.
* Simulation.Sliding: the full M1-M3.1 controller. All state = attributes on HumanoidRootPart with SHORT names
  (instance attribute payload must stay <= 1024 bytes; currently ~850): readable State, Steer, Brake, Emote, Fb,
  Run, RunT0, LastRun; codes a1..c4, z1..z6 for the rest (map in the SHORT table). time() clock. Slide mode =
  Humanoid:ChangeState(Physics) (PlatformStand has no Simulation Access). Orientation written to root CFrame.
  Zones, obstacle hits (ObstacleTypes poses at time()), recovery, finish, restart all inside the sim.
  Server PostSimulation bridge -> character ReplicatedSlideState + DevTouchMovementMode.
* Client.SlideBridge (renderer): copies root attributes to the old names (character SlideState/Steer/Braking/
  emote, player SlideFeedback/RunActive/RunTime/LastRunTime) so HUD, camera, animation, NPCs are unchanged.
* SlideHUD: touch + START buttons bind (UIButton) to actions in the player's contexts.
* ObstacleClient: visuals on time(); no longer detects hits. CharacterService: frictionless root at spawn.
* StarterCharacterScripts.Animate: disabled placeholder (default Animate spammed "Unhandled humanoid state").
* RETIRED (kept, disabled): Client.PenguinSlideController, ServerStorage.AvalancheRush.RetiredInputs.
  SlideValidationService's SlideState remote path is now unused (harmless).
* Studio test hooks: set TestAutopilot / TestSteer on the SERVER Player (so both sides agree); teleport from the server.
Tests (solo, Server Authority ON): autopilot full runs 18.45 s and 18.05 s official, max 85; real keys via the
input system: D steer = 1.0 on the server, S brake, Space jump, R restart, A walks in the lobby; client HUD/
timer/placement/NPCs OK; root Predicted; console clean.
NOT verified: 2+ players (Test > Clients and Servers), real latency / mispredictions, touch/gamepad.
Known: brief Airborne/Landing flicker right after a jump on a slope (cosmetic).
POLISH BACKLOG (user, later): at the finish penguins should JUMP and FLAP their wings instead of the dive/slide
pose - do this when the big mountain race is finalized.
Next: M4 The Great Avalanche (big course) / M5 server races.
]]

--[[ ===================== MILESTONE 4: THE GREAT AVALANCHE (2026-12-17) =====================
Active course = Workspace attribute CourseId = "GreatAvalanche" (Workspace.World.GreatAvalanche, generated).
Rebuild: local B = require(ServerStorage.AvalancheRush.Tools.CourseBuilder:Clone())
         print(B.build(require(ServerStorage.AvalancheRush.CourseDefs.GreatAvalanche:Clone())))
Then validate: require(Tools.CourseValidator:Clone()).validate(workspace.World.GreatAvalanche)
* Tools.CourseBuilder: generalised builder driven by a definition (CourseDefs.*). Leg features: berms or
  "halfpipe", tunnel (ice/crystal/rainbow arches + roofs + lights), bridge, lanes (neon strips), kickers
  (small/big), pads, rings (BoostPad zones you slide through), piles (soft / solid snowbank / tree), islands
  (split-lane soft dividers, never on the centre line), obstacles with style (Log, Gate, Crystal) + colour,
  per-region scenery, mountain body under the slide, valley floor tiles, distant mountain ring, finish village.
  Turns always bank INTO the curve (sign taken from yaw). Recovery point at every leg start + halfway along
  legs > 200 studs (Order = leg index or index + 0.5). Route data gains hops (kicker distances for NPC hops),
  islands (NPCs steer around solids) and segment regions (banner once per region).
* CourseDefs.GreatAvalanche: 8 regions / 39 legs, scale 1.5, start Y 3000. Summit Launch, Snowball Valley,
  Glacier Gauntlet, Crystal Cavern, Frostbite Forest, Rainbow Rapids, Avalanche Alley, Final Freefall.
  13,296 studs, 2,553 drop, ~9,700 parts, 41 moving obstacles, 77 recovery points. Validator: 0/0.
* Geometry standards (as built): width >= 46 (lanes in splits >= 12), turns <= 50 deg over >= 300 studs,
  always downhill except the finish leg, transitions >= 36 studs, jumps optional (kickers on the slope).
* Client.RegionAmbience: gentle ColorCorrection tint per region (2.5 s tweens, no flashing).
* Client.SlideView (IMPORTANT): cosmetic scripts read State/Steer/Brake/Emote from the ROOT. Under Server
  Authority client-written CHARACTER attributes are reset on every correction (they flickered to nil:
  NPCs missed run starts, HUD showed lobby hints mid-run). SlideBridge now only writes Player attributes.
* Sliding.updateZones: sphere pre-check before box tests (hundreds of zones now).
* ProgressTrackingService reads Workspace CourseId. TestCourse moved to ServerStorage.AvalancheRush.
  ArchivedCourses with tags stripped (rebuild live with TestCourseBuilder if needed).
Tests (solo, Server Authority ON, autopilot): scale 1.3 -> 153 s; scale 1.5 -> 178.6 s official, max 107,
avg 75, all 8 regions in order (~23 s each), 0 unstucks, NPCs spawn on repeat runs, console clean.
Fixed in testing: wrong-way banking on left turns (pinned you to the outside berm on Slippery Curve);
neon tunnel arches glared (now Glass).
NOT verified: human feel / difficulty per region, mobile performance with ~9.7k parts (StreamingEnabled is on),
multiple players, collectibles (deferred to M6 per roadmap).
Next: M5 multiplayer race system (queue, state machine, countdown, spawning, placement, results).
]]

--[[ ===================== MILESTONE 5: MULTIPLAYER RACE SYSTEM (2026-12-17) =====================
* Services.RaceService (server, started by Bootstrap after ProgressTrackingService). Round loop:
  WaitingForPlayers -> Intermission (15 s) -> LoadingPlayers (2 s: back to lobby, then grid) ->
  StartingCountdown (3 s, drifting players are put back on their slot) -> Racing -> Finishing (45 s grace
  after the first finisher, hard cap 8 min from GO) -> Results (10 s, Remotes.RaceResults to all) ->
  Cleanup (all members back to the lobby) -> loop. Settings: Config.RaceConfig (MinPlayers 2, Studio 1,
  MaxPlayers 24 = 2 rows x 12 grid behind the gate).
* Queue: everyone is queued by default (Player RaceQueued). HUD toggle RACING ON / PRACTICE ONLY ->
  Remotes.RaceRequest "Queue"/"Unqueue" (rate limited). Unqueued players and late joiners practise.
* Fair start: Player RaceHoldUntil (sim time) -> the slide sim freezes the penguin (WalkSpeed 0, no zones)
  and starts EVERY racer's slide at that instant with RunT0 = RaceHoldUntil. Server clears it 1.5 s after GO
  so a respawn can't auto-start. Player RaceReset (token) -> sim restartToLobby once per token.
  New sim state: d1 (last race token), d2 (last reset token).
* Official time = progress finish (server time) - GO (server time): ProgressTrackingService.setRace(members,
  go) also makes Placement/Racers count members only. getRecord / getFinishDistance for RaceService.
* DNF, never blocking the round: R/START back to lobby ("Left the race"), character reset ("Reset"),
  disconnect ("Left the game"), not finished by the deadline. All finished/DNF -> results immediately.
* Client.RaceFlowHUD: status line, big 3-2-1-GO (Workspace RaceGoAt vs GetServerTimeNow), toggle (bottom
  right), results board. RaceHUD shows the official placement when 2+ real racers; NpcSliders spawns
  6 - racers NPCs in official races (0 at 6+). SlideHUD hides lobby hints for racers.
* Studio test hook: Workspace attr TestRaceIntermission (seconds) shortens the intermission, Studio only.
Tests (solo Studio, Server Authority ON): intermission -> grid (frozen, WalkSpeed 0) -> countdown -> GO
starts the slide; autopilot round official 181.7 s from GO, results, cleanup to lobby, next intermission;
R mid-race -> "Left the race" DNF, results shown 0.7 s later; Unqueue -> WaitingForPlayers, Queue ->
Intermission; console clean.
NOT verified: 2+ real players (needs Test > Clients and Servers or a live server), grid with many racers,
penguin-to-penguin pushing at the start, latency. Not built yet: spectating camera, countdown/start sounds,
anticipation animations (polish), rewards (later milestone).
Next: M6 challenges and satisfying feedback (Flow Score, combos, near-miss, collectibles).

== Milestone 6: Challenges and feedback (cloud version 10) ==
Built:
 - Snowflake trails: 121 collectible flakes on 20 legs (CourseDefs EXTRA table -> leg.flakes). CourseBuilder writes
   flakes / rings / challenges into Courses.<id> so the server validates from data (StreamingEnabled-safe).
 - 10 downhill challenges, one per leg, auto-start on entering the leg, no menus: Snowflake Trail, Snowball Slalom (Clean),
   Color Lane (Lane), Glacier Dodge (Clean), Crystal Collector (Flakes 6), Ring Rush (Rings), Shortcut Scout (Lane),
   Boost Tunnel (Rings), Avalanche Escape (Clean), Air Show (Rings 1).
 - FlowConfig (Config): points, combo (x0.25 per step, cap x3), near-miss band 3.5 studs, Snowflake rewards.
 - FlowService (server, Bootstrap after ProgressTracking): 20 Hz swept checks from the server sim copy; flakes/rings/
   obstacles count once per run; near miss needs 0.5 s with no bump; clean landing only on kicker hops (once each);
   bump/unstuck ends combo but never removes points. Player attrs Flow, Combo, RunFlakes, RunChallenges, Snowflakes.
   Remotes.FlowEvent drives the client. Race results carry flow/flakes/challenges; podium Snowflakes 10/6/3 (2+ racers).
 - FlowHUD (client): Snowflakes top right, Flow + combo + "?" how-points-work card (left), challenge panel (right),
   spaced popups (max 3 queued, 0.4 s apart), local pickup sparkle prediction, spinning flakes, ReducedMotion attr.
 - Results board shows Flow per row and a YOUR RUN line.
Snowflakes are SESSION-ONLY (player attribute): not saved, not linked to Pushy Penguins currency. That needs the
data milestone with dev/prod separation and explicit approval.
Tested (solo autopilot): full races 189-198 s; flakes/rings/near-miss/clean landing/challenges award; results payload; HUD.
Not verified: 2+ players, human play of Lane/Flakes challenges (autopilot stays centre), sounds (none yet), mobile layout.
Known: Glacier Gauntlet ice walls can bump the autopilot repeatedly (one run took 392 s); revisit with M7 seeded configs.
Next: M7 dynamic course variation (seeded obstacle configurations).

== Pose fix (2026-12-17) ==
Under Server Authority the local character's Animator is predicted and resets Motor6D.Transform inside every
simulation step (after PreSimulation), so the player penguin stood upright while sliding. PenguinAnimationController
now poses through joint.C0 = baseC0 * pose (client-only, Animator-proof). Verified: torso tilt 84 deg while sliding.

== Milestone 7: Dynamic course variation (cloud version 11) ==
 - Shared.CourseVariation: everything derives from Workspace.RoundSeed (seed 0 = fallback = layout as built).
   Varies: obstacle Phase (any point of the cycle) + Period x0.92/1/1.08; roller lateral mirror + weave x0.8-1.2;
   spinner direction; obstacles present by kind (Popper 80%, Roller 85%, others 92%); snowflake trail A or mirrored B
   per leg (fixed = true keeps one trail); 7 of 10 challenges; side-lane branches closed 35% (never the main lane;
   challenges with branch = true skip when closed); Lighting theme (Classic, Bright Morning, Golden Hour, Snow Haze).
   Read by Simulation.Sliding, ObstacleClient (absent obstacles sink out of sight), FlowService, FlowHUD, NpcSliders.
 - Services.RoundVariationService: Intermission start -> prepare(): up to 6 random seeds, each validated
   (reachability + reaction time: every obstacle cluster replayed at 60 studs/s with 18 studs/s steering over 32
   entry times; must score >= min(fallback, 0.9) everywhere); none pass -> fallback. LoadingPlayers awaits it (10 s
   timeout -> fallback, stale prepares never apply). apply() sets RoundSeed/RoundTheme, toggles BranchGates, Lighting,
   prints "[AvalancheRush] round seed N ..." - reproduce with Studio Workspace attr TestRoundSeed = N.
 - CourseBuilder: mirrored trail twins (flake rows now { x,y,z,dist,leg,variant }), BranchGates folder (angled soft
   Berm gate + stripes per split, built open), course data `branches`, challenge `branch` flag.
 - Tools.ProceduralCourse: procedural slide segment framework. 8 handcrafted segment templates (Slope, Turn, Jump,
   Rollers, Hazards, Rings, Split, Tunnel) with standard-meeting ranges; connector rules (width step <= 16, pitch step
   <= 5, |heading| <= 80, no repeated feature segment); reroll x8 then a safe Slope. P.test(seeds) builds each at
   startY 6000, validates with CourseValidator, then removes it.
Tested: validator on fallback + 14 seeds (all pass; the flagship keeps obstacle-free edges so every cluster scores 1.00);
14 generated courses (12 legs) - final 6 with 0 errors/0 warnings; live solo race on seed 762122 (Golden Hour, branches
18+24 closed, 5 obstacles absent, 6 challenges) finished 187 s, console clean; server/client obstacle configs identical.
Not verified: 2+ players, human feel of the gates, Snow Haze readability on mobile. Boost-pad placement is not varied
yet (some jumps may rely on pads). Generated courses are a tool/test framework, not yet playable rounds.
Next: M8 shared progression and cosmetics (needs the data plan + approval before touching PP data).

=== MILESTONE 8 - Shared progression, cosmetics, achievements, travel (2026-12-17) ===
Owner decisions: Avalanche Rush shares Pushy Penguins' profile (write allowed, PP's lock rules, never delete/reset PP
fields); AR side only - the Pushy Penguins place was NOT edited (PP portal + AR catalog entries in PP = later, reviewed).
- Services.ProfileService: same store/key/protocol as PP PlayerDataService ("PushyPenguins_PlayerData", _DEV in Studio;
  User_<id>; session lock {job,t}, stale 600 s; load waits 6x5 s for a live lock; save skips if another job holds it;
  load failure => not saveable, defaults never written; retries/backoff, 403 fast-fail; autosave 120 s; release on leave
  + BindToClose). Writes only: snowflakes (+), owned (+ ids), achievements (+ AR_/X_), avalanche = {version (own
  migrations), runs, finishes, races, raceFinishes, wins, podiums, bestTime, bestFlow, flakes, challenges, challengeDone,
  courses, equipped (AR overrides; false = empty slot), tutorialDone}. Never changes top-level version.
  recordRun (FlowService, at finish or when a run is abandoned) / recordRace (RaceService results) -> checkAchievements.
  Studio-only debug: ServerStorage.AR_ProfileDebug:Invoke(userId) -> JSON.
- Shared.Cosmetics: PP catalog mirrored item-for-item (keep in sync) + 17 AR_ items (5 colours, goggles, helmet, scarf,
  backpack, 3 trails, 5 titles); fields games ("both"/"AR") and unlock (achievement id). All earned - no paid items.
- Shared.CosmeticBuilder: copy of PP's builder + styles helmet, title (BillboardGui). Massless/no collide/query/touch.
- Config.AchievementsConfig: 13 (AR_FirstDescent, FirstRace, Podium, Winner, Wins5, Descents10, Speedster <3:00,
  SnowflakeHunter 100, ChallengeAce 10, SlalomClean, GlacierGlider, FlowMaster 3000, X_BothWorlds = PP summit + AR
  finish). Podium/win need 2+ racers. Idempotent via the achievements map.
- Services.CosmeticService: wears effective equips (AR override over PP equipped, must be owned + in catalog); colour
  tints the dark feathers; Remotes.LockerRequest (Equip/Unequip, 0.3 s rate limit, ownership checked server-side).
- Services.TravelService: portal arch beside the lobby spawn (ProximityPrompt) + Locker TRAVEL button ->
  TeleportAsync(116939846053022) after a profile flush; no teleport data; failure/TeleportInitFailed => message + retry.
  Blocked during a race. Studio shows "live game only".
- Client.LockerHUD: LOCKER button (hidden in runs/races) with slot tabs, Goals (achievements), Stats; toasts; a
  "progress can't be saved" notice when DataSaveable is false.
- Snowflakes are now persistent and shared (FlowService -> Profile.addSnowflakes; pre-load earnings queued).
Tested (Studio, _DEV store): profile loads with real PP data intact; solo autopilot race 188 s -> run+race recorded,
AR_FirstDescent/AR_FirstRace/X_BothWorlds granted once with 4 AR items; equip/unequip works, unowned item refused;
restart keeps balance/achievements/AR equips, lock released (reload 1.7 s); Pushy Penguins playtest (play mode only)
loads the same profile saveable with the shared balance, and after its save AR still has its section/items/achievements.
Not verified: live teleport (Studio can't teleport), real DataStore (production) path, 2+ players, mobile layout of the
Locker, concurrent PP<->AR lock hand-off timing during a real teleport.
Pending (needs owner review): PP-side portal to Avalanche Rush and adding the AR_ items to PP's catalog so they can
be worn in PP.

=== MILESTONE 9 - User experience (2026-12-17, cloud version 13) ===
Already in place from earlier milestones: speedometer + timer + controls card (SlideHUD), race board / results
(RaceFlowHUD), Flow + challenge panels (FlowHUD), Locker (M8), touch buttons bound as InputBinding.UIButton,
gamepad bindings on every action, input-aware control text via UserInputService.PreferredInput.
New:
- Client.UISettings (module): settings from the profile snapshot; optimistic apply + Remotes.SettingsRequest.
  hudScale -> UIScale "ARScale" on every AR ScreenGui = clamp(min(vw/1100, vh/620), 0.62, 1.1) * hudScale
  (phones get a smaller HUD automatically); highContrast (opaque navy panels, outlined labels); reducedMotion,
  reducedWeather (caps Atmosphere Density 0.3 / Haze 1.2 locally, disables emitters tagged AR_Weather), showHints.
  Player attributes ReducedMotion / ReducedWeather / ShowHints / HighContrast are what other scripts read.
- ProfileService: Remotes.SettingsRequest (RemoteFunction) - whitelist: shared settings reducedMotion,
  reducedWeather, showHints (PP's `settings`, same meaning there); avalanche.ui.hudScale in {0.85,1,1.15,1.3},
  avalanche.ui.highContrast; avalanche.tutorialDone; "sync" re-sends the snapshot (a queued RemoteEvent only reaches
  its first listener, so late client scripts ask again). Snapshot now carries settings + tutorialDone.
- Client.SettingsHUD: SETTINGS button (lobby) + panel (HUD size, high contrast, reduced motion, reduced weather,
  control hints, replay tutorial, controls reference per input). Gamepad: Back opens, B closes, selection starts on
  the first option. LOCKER: gamepad X opens / B closes with selection on the first tab.
- Client.Tutorial: 6 learn-by-doing steps checked from real state (slide, steer both ways, Airborne, Brake, a flake
  pickup or 25 s, finish/run end); shown once (avalanche.tutorialDone) or via REPLAY; SKIP (gamepad R3, not
  selectable so it never steals the stick mid-slide). TutorialActive hides the controls card and lobby hint.
Tested (Studio solo, _DEV store): tutorial shows on first visit and completed all 6 steps from autopilot + real key
presses, saved, not shown after restart; settings saved and re-applied from the server sync (scale 0.62*1.3, opaque
panels, haze capped), invalid requests (hudScale 5, "snowflakes", wrong type) refused; console clean.
Not verified: real phone / tablet (layout only computed: 812x375 -> scale 0.62, 100 px touch buttons -> 62 px), a
physical gamepad (Studio has none; bindings + selection code untested by hand), console TV-safe area, screen readers.
Audio volume sliders wait for M10 (no game audio yet).

=== MILESTONE 10 - Visual and audio polish (2026-12-17, cloud version 14; final playtest pending) ===
- Client.GameAudio (Audio API: AudioPlayer -> AudioFader Music/Sfx/Wind -> AudioDeviceOutput). Roblox-licensed
  library audio only: Pushy Penguins' APM music (lobby 9045562236, run/race 9040185984), pickup 18195448182,
  beep 9118777437, sting 9041792228; Pro Sound Effects whoosh 9126229255, rising whoosh 9125807267, snow impact
  9119316414, snowball hit 9119310194, spiraling wind loop 9119462099. Music crossfades lobby <-> run/race;
  wind loop follows speed while sliding; SFX on boost/bump/land/finish/recover feedback, take-off, flakes (pitch
  climbs with combo), rings, near misses, clean landings, challenges, achievements, race countdown + GO.
  Volumes: MusicVolume / SfxVolume player attributes = profile settings.musicVolume / sfxVolume (shared with PP);
  Settings panel rows (Muted/25/50/75/100%), server whitelist {0,.25,.5,.75,1}. Settings list now scrolls and is
  height-limited to the screen.
- Client.SlideFX (camera-parented parts, no assets): snowfall (tag AR_Weather, off with Reduced weather), speed
  lines above ~85% max speed (off with Reduced motion), boost spark burst + line surge, bump snow puff + stars,
  landing puff, finish confetti. (Snow/brake spray on the penguin already existed in PenguinAnimationController.)
- Lighting: Bloom 0.6/28/1.7, SunRays 0.06/0.6, new ColorCorrection BaseGrade (+0.08 saturation, +0.05 contrast).
- Finish: the penguin now pops up off its belly while slowing (Finishing pose blends upright, flippers flapping),
  and the Celebrate emote (big jumps + wing flaps) also plays while still coasting (< 16 studs/s). Visual only.
Tested (Studio solo, one autopilot race): all 10 audio assets load (IsReady, correct lengths - permissions OK);
lobby music plays, run music takes over in the race; pickup x10, impact x5, puff x2, whoosh x1 fired; speed lines
ran (rate 65 at 85 studs/s). Bug found: AudioPlayer has no :Pause() -> errors every frame and blocked the wind loop;
fixed to :Stop() and saved (v14) but NOT re-tested - Studio stopped starting playtests ("Start play hasn't finished
") even after close/reopen; probably a Studio dialog. Re-test first next session: wind loop, finish confetti +
celebration pose, volume rows, console clean.
Not done: "Improve mountain scenery" (no backdrop/trees added), human listening pass on levels/mix.
UPDATE (cloud version 16, after Studio was unstuck):
- Re-tested in a full autopilot race (194 s): wind loop now plays (vol up to 0.55 at 105 studs/s), finish pose
  goes fully upright (torso UpVector 1.0) and Celebrate runs; sounds played: pickup 32, whoosh 12, impact 8,
  puff 4, rise 4, sting 4; console clean.
- Fix: countdown beeps never fired (state is "StartingCountdown", not "Countdown"). Beeps are now scheduled from
  Workspace.RaceGoAt for players InRace (once per GO time). Measured: 3.0 / 2.0 / 1.0 s before GO and GO (+-0.02 s).
- Scenery: ServerStorage.AvalancheRush.Tools.SceneryBuilder.build("GreatAvalanche") -> World.GreatAvalanche.Scenery:
  236 rocky snow-capped cliff columns under both track edges (tilted with the track, top 5 studs below it, outside
  the width, skipped where another stretch of route is within reach) + pines on ~30%; 906 parts, all decorative
  (no collide/query/touch/shadow). A far mountain ring was tried and removed: the atmosphere haze hid it entirely.
  Note: in the command bar require() caches modules - run a :Clone() of the tool after editing it.
M10 complete except a human listening / feel pass.

=== MILESTONE 11: ADDITIONAL MODES (cloud version 17) ===
- Shared.GameModes: one table per mode (speedMul, boostMul, bumpMul, keepAll, keepMul, periodMul, flakeMul, rankBy,
  fixedSeed, future). Rotation per race round: Rush, Speed, Crystal, Rush, Mayhem, TimeTrial (Endless not in it).
  RaceService sets Workspace.RoundMode at Intermission start (before the seed is validated, so the layout is
  validated for that mode). GameModes.forPlayer(p): round rules only while p is InRace, else Rush (practice).
  Studio hook: Workspace attr TestRaceMode = "Mayhem" etc. forces the mode (ignored live).
- Penguin Mayhem: every optional obstacle present (keepAll), cycles x0.85 (faster), knockback x1.35. Recovery is
  unchanged (same Bumped time + protection), so it stays fair.
- Speed Slide: speed caps x1.15 (78 -> 90, boost 100 -> 115), boost pads x1.35 speed and duration, optional
  precision obstacles keep chance x0.6 (35 -> ~21 of 41). Server checks (1.6x MaxBoostSpeed) still have headroom.
- Crystal Rush: Flake + Ring Flow points x3 (the Snowflake currency is NOT multiplied); finishers ranked by Flow.
- Time Trial: always the fixed fallback layout (seed 0) so times compare; no NPC pack (solo / non-contact).
  LeaderboardService: OrderedDataStore "AR_TimeTrial_GreatAvalanche" (+"_DEV" in Studio), key UserId, value =
  best ms, only ever lowered; server race clock only. Remotes.LeaderboardRequest (RF, created at start) returns
  top 10 (60 s cache) + your time. Results show the world top 5.
  NOT done: registering the store as the player-list leaderboard in Creator Hub (needs a published game - user).
- Endless Descent (future): defined with future = true and excluded from the rotation; profile records already
  hold bestDistance and recordModeResult accepts info.distance. Next: modular segment streaming + voluntary finish.
- Records: ProfileService avalanche.modes[modeId] = { plays, finishes, wins, bestTime, bestFlow, bestDistance }
  (AR-only branch; PP fields untouched). recordModeResult returns which records were beaten; results entries carry
  newBestTime / newBestFlow / pbTime / pbFlow / boardBest. Snapshot includes modes.
- HUD (RaceFlowHUD): mode banner ("NEXT: SPEED SLIDE" + blurb) during intermission/countdown/first 4 s;
  results titled by mode + your mode best line (NEW BEST highlight) + Time Trial world top 5.
Tested (Studio, autopilot): obstacle presence per mode (Rush 35, Mayhem 41 + periods x0.85, Speed 21, TT fixed 41);
Crystal race 2:57 - flake popups up to 75 pts (x3), CRYSTAL RUSH results + NEW BEST TIME; Time Trial race seed 0,
3:08.45 written to the _DEV board and shown as world #1; Speed round top speed 90 (= 78 x 1.15) without boosts;
Mayhem round 41/41 obstacles, 2 bumps recovered in 60 s. Console clean.
Not verified: Mayhem bounce feel by eye, balance with real players, NPC-free Time Trial (code only), board with
many entries.

=== MILESTONE 12: MONETIZATION PREPARATION (cloud version 18) ===
NO real purchases were made or activated. Robux prompts are OFF (MonetizationConfig.RobuxPurchasesEnabled = false).
- Config.MonetizationConfig: the only place product ids live. PART 1 = Pushy Penguins' LIVE experience-wide
  products (same ids, read from PP's MonetizationConfig and Open Cloud on 2026-12-18): passes Aurora 2127186912
  (149), Royal 2126773038 (99), Party 2124147228 (79); products Snowflakes500 3747004858 (49), 1500 3747004863
  (129), 4000 3747004867 (299), Fireworks 3747004873 (25). PART 2 = AR packs with placeholder id 0 ("Coming
  soon", never prompted): Downhill Racer Pack (99), Winter Gear Pack (79), Slide Trails Pack (129), Avalanche
  Supporter nameplate (49) - suggested prices only. Pack items: Shared.Cosmetics PART 3 (source="pass").
- Shared entitlements: game passes belong to the universe, so UserOwnsGamePassAsync works in both places; on
  profile load MonetizationService grants every owned pass's items into the shared profile (never removes),
  exactly like PP. PromptGamePassPurchaseFinished re-verifies with Roblox before granting.
- Secure receipts (MonetizationService.processReceipt), identical rules to PP's CosmeticService: needs loaded +
  saveable profile; purchase ids in the SHARED profile.receipts (receipts[id] = os.time(), newest 200) so a receipt
  fulfilled in either place is never paid twice; PurchaseGranted only after ProfileService.save() reports the
  write happened (save now returns true/false); unknown / id 0 / player absent -> NotProcessedYet. AR must keep
  handling PP products because Roblox may retry a PP receipt while the player is in Avalanche Rush. Fireworks
  plays over the AR lobby.
- Cosmetic shop: Locker > Shop tab. Snowflake shop = PP Boutique items at PP prices (server-validated: exists,
  source shop, not owned, saveable, enough Snowflakes; equips as AR override). Packs + Snowflake bundles show
  name, Robux price, contents, OWNED; buttons say SOON (placeholder) or INFO ("Available in Pushy Penguins")
  while prompts are off. Remotes.ShopRequest (RF, rate limited). No timers, random rewards or repeated prompts.
- Private servers (PrivateServerService + Client.PrivateServerHUD): owner-only SERVER panel - Race mode
  (Rotation or fixed), Bumps (Normal/Gentle x0.6/Bouncy x1.3), Obstacles (Normal/Light x0.5/Full), NPC racers,
  Time between races (15/30/45). Never speed, jumps, shortcuts or recovery. Any non-standard setting (other than
  intermission) = unranked: mode bests and the Time Trial board are not written; results say UNRANKED; lobby note
  for everyone. Workspace attrs PrivateServer, PrivateOwnerId, PS_*; GameModes.current() applies the tweaks and
  CourseVariation's cache keys on GameModes.currentKey(). Studio: Workspace attr TestPrivateServerOwner = userId.
- Studio test hook (no transactions): ServerStorage.AR_MonetizationDebug:Invoke("receipt", userId, productId,
  purchaseId) / ("pass", userId, passKey, true).
Tested (Studio, _DEV data): shop Buy ok / Already owned / Not for sale (unknown + pass item) / rate limit; BuyPass
PP -> "Available in Pushy Penguins", AR -> "Coming soon"; BuyProduct refused while prompts are off. Fake receipts:
500 pack granted +500 and recorded, same id again -> Granted with no second payout, unknown / id 0 / absent
player -> NotProcessedYet, Fireworks granted. Fake pass AR_TrailPack -> 3 trails added once. Private server:
whitelist enforced (bad key/value refused), ranked flag flips, Bouncy -> bumpMul 1.3, a fixed-Mayhem unranked race
left the Mayhem record empty and showed UNRANKED. Normal server: no SERVER button, ranked. Console clean (one
DataStore queue notice at session end when the leave-save and close-save hit the same key; harmless).
Not verified: a REAL Roblox purchase prompt / receipt (needs approval + test purchase), pass ownership for an
account that really owns a pass, the shop on phones.

=== CREATOR DASHBOARD CONFIGURATION (for the owner - nothing here has been done) ===
1. Creator Dashboard > Pushy Penguins experience > Monetization > Passes: create one pass per AR pack (name,
   description and icon from MonetizationConfig PART 2; price is your choice). Copy each Pass ID into
   MonetizationConfig.GamePasses.AR_*.id. Optional: add the AR_ pack items to PP's CosmeticsConfig so they show
   in PP too (separate, approved PP change).
2. Developer products already exist (PP). No new products are needed.
3. Decide whether Avalanche Rush may PROMPT purchases. If yes, set RobuxPurchasesEnabled = true. Test with
   Studio's test purchases (no Robux charged) before publishing.
4. Private servers: Experience > Monetization > Private Servers - enable and set a price (or free). The SERVER
   panel appears automatically for the owner.
5. Leaderboard (M11): Experience > Settings > ... register OrderedDataStore "AR_TimeTrial_GreatAvalanche" as
   the player-list leaderboard if wanted (needs a published game).
6. Experience questionnaire / maturity: unchanged (no random paid items, no gambling). PolicyService is not
   needed because there are no paid random items.
UPDATE 2026-12-18 (owner approved): the 4 AR passes were created via Open Cloud and are for sale -
  AR_RacingPack 2129978586 (99), AR_WinterPack 2130152550 (79), AR_TrailPack 2130428543 (129),
  AR_SupporterPack 2129936583 (49); icons reuse PP's pack icon. RobuxPurchasesEnabled = true (takes effect
  when the place is published). Verified: all 7 passes resolve via GetProductInfoAsync; the creator account owns
  them and joining granted all pack items (real UserOwnsGamePassAsync path). Private servers enabled by the owner.

=== MILESTONE 13: RELEASE CANDIDATE (cloud version 19) ===
Full checklist + launch texts: local file AvalancheRush_ReleaseChecklist.md (same content summarised here).
- Security audit: all 9 remotes (SlideState, RunEvent, RaceRequest, SettingsRequest, LockerRequest,
  TravelRequest, LeaderboardRequest, ShopRequest, PrivateServerRequest) type-check, whitelist, rate limit / guard.
  Rewards, times, records, ownership server-side; debug hooks Studio-only in ServerStorage. No critical issues.
- Performance (Studio, racing): server Heartbeat 60 Hz (worst 21 ms), client 60 fps (worst 19.8 ms, 0/900
  frames < 30 fps), 11.4k parts, StreamingEnabled (target 1024). Fix: CastShadow off on 1,948 flat course parts
  (tagged attribute ShadowOffM13 to undo); obstacles/characters keep shadows.
- NOT done here (needs the owner / live servers): 2+ player test, phone + real gamepad test, live cross-place
  travel, a real purchase with a non-creator account, listening pass, publishing.

=== POLISH 2026-12-18 (owner feedback after publishing) ===
- Snowball hatches (Client.ObstacleClient): every Roller gets a client-only metal hatch (orange rim, dark hole,
  two diamond-plate doors) at its From point and at its To point. Doors swing open ~0.5 s before the ball pops
  out / arrives and shut after. Visual only (no collide/query/touch); the Roller pose and hit tests are unchanged.
- NPC finish (Client.NpcSliders): NPCs brake hard past the line (<= 1.4 s), then stand on the snow (raycast
  ground height, STAND_HEIGHT 2.35), face back up the slope and do happy hops (0.75 s arcs, 2.2 studs) with big
  wing flaps - no more mid-air slide pose.
- Day/night cycle (Services.DayNightService, in Bootstrap after RoundVariationService): 16 min cycle, ~11 min
  day (7:00-17:54) then dusk / ~4-5 min night / dawn. Drives Lighting.ClockTime, publishes Workspace
  NightAmount (0..1) and DayNightCycle = true. Round themes keep tints/haze but no longer set ClockTime.
  Studio-only hook: Workspace attribute TestClock (hours) pins the time.
- Client.ObstacleVisibility (RunContext Client): DAY = glowing obstacle parts become solid navy-tinted
  SmoothPlastic, see-through ice walls become opaque, ice spikes dark steel, box hazards get orange-red
  WarningBand strips (top + bottom, welded, massless, no collide/query); Rainbow Rapids stripes/rings/decor
  stop glowing. NIGHT = original glow, bands glow white, soft blue NightTint ColorCorrection (moonlit snow).
  Flakes, boost rings/pads, branch gates and spike Warning glows never change. Streaming-safe.
  (Highlight outlines were tried first but do not show in Studio captures, so they were not used.)
- Verified in Studio: day and night screenshots of the Rainbow Rapids wall, hatch open/close cycle
  (closed ~4 s, open ~1 s per 5 s roller), 3 NPCs hopping at the finish, console clean.

=== POLISH 2 - 2026-12-18 ===
- Private servers: new owner setting "Time of day" = Day & night (cycle) | Always day | Always night
  (PrivateServerService key "time", Workspace PS_Time; DayNightService pins 13:30 / 00:30). Cosmetic, so it
  is NOT part of the standard-rules check: records still count. Tested: Night -> ClockTime 0.5, ranked stays true.
- Client.PPTheme (new, RunContext Client): restyles every AR ScreenGui to Pushy Penguins' look without rewriting
  the HUDs: PP navy/orange/green/red/grey button colours (also when a HUD recolours later), pill corners,
  big panels get the orange outline + 18 px corners, LOCKER/SETTINGS/SERVER become round navy badges with an
  orange ring in a left column (SHOP / SETUP / SERVER). The badge keeps its label even if its HUD rewrites it.
- Canyon snowball bridges (Client.ObstacleClient): rollers whose start point has Decor "CanyonWall" parts on
  both sides (found by name - they are CanQuery off) get a wooden bridge across the canyon 18 studs up with
  snow tunnels in both walls. A client-only ball rolls out of a tunnel, waits, rolls off the open edge and
  drops onto the slide (snow puff) exactly where/when the real roller is fully out of the snow (hand-off at
  6% of the cycle); the real roller is hidden (LocalTransparencyModifier) while it would rise/sink, and
  bursts into a snow puff at 94%. Open-slope rollers keep the hatches. Hit tests unchanged.
- Rollers kick up a little snow spray where they touch the slide (client, within 220 studs).
- Winter Fun shop drop (Snowflakes, both games, same ids/prices): Color_Snowman 400, Hat_PomBeanie 300,
  Scarf_MintSwirl 350, Goggles_Sunny 600, Trail_SnowballBounce 900, Cape_SledHero 1600.
- Future update ideas: see the local file AvalancheRush_FutureIdeas.md.

=== POLISH 3 - 2026-12-18 (boosts + Locker) ===
- 9 more BoostPads (attr AddedPolish3, Boost 18 / Duration 1.4, same look) filling the long gaps: d 1450, 3750,
  4200, 4650, 5200, 6900, 7400, 10300, 11400 (placed >= 420 studs from other pads, clear of obstacles,
  roller paths and snow piles, on flat slide pieces). 32 pads total. All flat pads got white ">>>" SurfaceGui
  chevrons (Rotation 90 = along the pad's LookVector, the boost direction).
- Snow Charge meter + Snow Rocket (Simulation.Sliding, Server Authority): root attr "Charge" 0..1 fills while
  racing (0.04/s sliding, 0.22/s airborne, +0.15 per boost pad, +0.08 per nice landing; not while bumped/
  recovering/boosting/finished; reset when not in a run). New InputAction SlideBoost (LeftShift, E, ButtonR2;
  touch ROCKET button) in InputTemplates.GameplayContext. Pressing it at full charge adds 26 st/s along the
  heading and 1.8 s of Boosting (MaxBoostSpeed cap), empties the meter. Same rules for everyone, nothing paid.
  Tested: meter filled in an autopilot race, a real LeftShift press took 76 -> 96 st/s, state Boosting, meter 0.
- SlideHUD: SNOW CHARGE bar above the speedometer (blue->orange gradient), pulses orange and shows the key
  when full; controls card lists the new key; ROCKET touch button.
- LockerHUD rebuilt in the Pushy Penguins Boutique layout: 720x520 navy panel with orange outline, rotating
  try-on penguin preview (client only), tabs (Hats/Colours/Neck/Face/Back/Trails/Titles/Packs/Snowflakes/
  Goals/Stats), 160x150 cards with colour/gradient swatch, name, status and an Equip / Take off / Snowflake
  price / R$ / Locked button. Slot tabs show every item (owned first, then shop by price, then items to
  earn / pack items with "See pack"). Requests unchanged (LockerRequest / ShopRequest, server-validated).

=== POLISH 4 - 2026-12-18 (tricks, mystery boxes, more cosmetics) ===
- Fixed: a DistantMountains wedge (2048 studs) sat across the final stretch (d~13100) - you slid through
  it and it hid the sky. The 4 wedges nearest the route were pushed out to >= 900 studs clearance
  (attr MovedPolish4).
- Tricks (Simulation.Sliding): press jump again in the air (Space / A / JUMP) -> Trick 1 spin, 2 flip,
  3 cheer barrel-roll (root attrs Trick, TrickT, TrickN = landed count). TRICK_TIME 0.42 s; a trick
  counts as landed if >= 50% done at touchdown (else "Wobbly landing!"). Up to 3 per jump (chain at
  70%). Landing reward: +12 st/s (+5 per extra trick), ~0.9 s Boosting, +0.08 Snow Charge per trick.
  PenguinAnimationController spins the root (after smoothing), raises flippers for the cheer and
  plays a sped-up Pro Sound Effects penguin call FROM that penguin (AudioEmitter on the root ->
  AudioListener on the camera -> SfxFader) on take-off and again on landing.
  Tested: "Trick! Hooray!" landed, 79 -> 97 st/s, Boosting.
- Mystery boxes: 56 gift boxes in 12 rows (Workspace.World.GreatAvalanche.MysteryBoxes, tag
  MysteryBox). MysteryBoxService pops them (radius 6.5, back in 4 s) and, if the slot is empty, rolls
  a power-up weighted by Placement (back of the pack: more speed; leader: more defence). Items, used
  with SlideItem (Q / L1 / ITEM touch):
    fish Turbo Fish (+22, 1.3 s) | fish3 Triple Fish (3 x +16) | bubble Bubble Shield (6 s, ignores
    obstacles / snow piles / bonks) | snowman Snowman Drop (snowman behind you) | snowball Snowball
    Toss (lobs a snowball that lands ahead of the penguin one place in front).
  Snowman / snowball hazards are SnowPile zones (Slow 0.3), melt after 14 s (Workspace.PowerUpHazards).
  No stacking: the Snow Rocket (Shift) and speed items (Q) can't be fired while another fired boost
  is running (SlFireUntil) - "Boost already going!". Tested: rocket then Q blocked; Q after = dash.
  Private servers: new option Power-ups On/Off (PS_Items); Off is non-standard (no records).
- Mystery finds: each pop has a 1/40 chance (guaranteed by 60 pops) to award a Mystery-only cosmetic
  the player doesn't own (source = "mystery", fx = "sparkle"); never sold (MonetizationService only
  sells source = "shop"). Server-wide banner via Remotes.MysteryEvent.
- Cosmetics: +16 "Snow Day" shop items (Snowflakes) and +10 Mystery Box items (MB_ ids) with a
  sparkle shimmer (CosmeticBuilder fx, torso sparkles for colours). Locker shows Mystery cards with a
  rainbow outline + MYSTERY tag. Pushy Penguins' CosmeticsConfig still needs the same entries.
- Follow-up (same day): controls card hidden by default; a small "H  Controls" chip (click/tap or H)
  opens it. Boost speed lines: 3 thin sky-blue Trails on the root while Boosting (PenguinAnimation-
  Controller). Boost sound already existed (rising whoosh on pads / rocket / fish). Item roll:
  Shared.ItemRoll builds a seeded 11-step cycle (seed = ItemGiveAt, so the order differs every
  pickup; never repeats, never shows the answer right before landing), slowing down to land on the
  server's single pick after ~1.04 s with a ding; HUD shows drawn icons (fish, three fish, bubble,
  snowman, snowball) instead of names. The item is only usable once the roll lands (ItemGiveAt is set
  in the future; the sim waits for it).
- Polish 5 (2026-12-18, later):
  * Finish sting fix: the 4 s sting was shared by finish, placement reward, challenges, achievements
    and EVERY player's mystery find (so it doubled at the finish and fired at random mid-race). Now
    it is finish-only; the others got short chimes; other players' finds are banner-only. GameAudio
    also ignores the same feedback kind re-sent within a moment (prediction corrections re-send it
    with a new timestamp; finish window 6 s).
  * Tricks: 5 random kinds picked by the sim (deterministic hash of sim state, never the same twice
    in a row): Spin, Backflip, Barrel roll, Flipper wave, Star jump. Landing feedback names it.
    TRICK_GAP 0.12 s after a trick ends before the next can start; a mid-air press is held 0.2 s
    (quick double-taps count) and only starts a trick if there is enough air left to land it
    (raycast + gravity estimate) - otherwise it does nothing (no wobble on tiny hops). Landed at
    40% done. Gold sparkle burst + happy chirp the moment a trick starts.
  * Emotes: EmoteService (server) + EmoteBar (client 2x2 bar, keys 1-4, lobby only): Wave, Dance,
    Head tilt, Cheer via replicated character attr "emote". Idle penguins tilt their heads now and
    then. Finish celebration: hops, then a random follow-up (hops / dance / wave) + a chirp.
  * Tested: picks varied (2000-sample check even, 0 repeats), 4/5 flat-hop tricks landed with no
    wobbles, gap blocks spam, emotes Wave/HeadTilt screenshotted, finish message once, console clean.
- PhotoCam (2026-12-18): DEV TOOL for promo screenshots, not a game feature. Client script
  AvalancheRush.Client.PhotoCam; exits immediately unless Studio or group rank 255 (owner), so
  players never get it. No GUI. Keys: ] next angle, [ previous (normal camera at the end),
  \ hide/show ALL UI incl. top bar + name tags. Angles: Low chase, Hero front, Side track, Drone,
  Orbit, Telephoto side. Smooths relative to the penguin; pulls in front of walls/snow.
- NPC outfits (2026-12-18): NpcSliders.dressNpc gives each NPC 1-3 random everyday cosmetics
  (Snowflake shop items priced <= 700 only: no prestige, achievement, Robux pack or Mystery items),
  weighted toward hats/glasses; a neck item replaces the plain coloured band (the band colour still
  identifies the NPC on the race HUD). Client-only, built with the shared CosmeticBuilder.
]]

return nil
