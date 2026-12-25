# Working on Warming House Hockey

For people who want to run the game from source, change it or build the downloads. To just play, see [Download and install](../README.md#download-and-install). How the game plays is in [the manual](MANUAL.md).

The game is made with [Godot 4.8](https://godotengine.org/) and written in GDScript. Nearly everything is built in code: the rink, the six ponds and their scenery, the menus and the animation.

- [Run from source](#run-from-source)
- [Build the Mac and Windows downloads](#build-the-mac-and-windows-downloads)
- [Tuning](#tuning)
- [The skater model](#the-skater-model)
- [Project layout](#project-layout)
- [Testing tools](#testing-tools)

## Run from source

You need Godot 4.8 and [Git LFS](https://git-lfs.com/), which holds the sounds and the skater model. Without it the checkout has small placeholder files where the audio should be.

```
git lfs install
git clone https://github.com/justinheinze/warming-house-hockey.git
cd warming-house-hockey
godot --path .
```

You can also import `project.godot` in the Godot editor and press Play. Use `godot --path . --audio-driver Dummy` for silent play. This works on Mac, Windows and Linux.

On a Mac, double-clicking **Play.command** in Finder does the same. The launcher imports a fresh checkout, tries normal sound, then retries silently if startup stalls for about ten seconds, which CoreAudio occasionally does on some Macs before the scene loads. Use `./Play.command --silent` to skip the wait.

## Build the Mac, Windows and Linux downloads

**Package.command** builds Mac, Windows and Linux packages in `build/dist`, each with a short **READ ME FIRST** note. It runs on a Mac and supports two build flavors:

- **Steam builds** (`./Package.command`): bundles GodotSteam + Steamworks native libraries for **Online Play** (Steam Lobbies + SDR), Achievements, Rich Presence, and Cloud Saves:
  ```
  build/dist/Warming-House-Hockey-0.18.0-Mac.zip        Apple silicon and Intel
  build/dist/Warming-House-Hockey-0.18.0-Windows.zip    64-bit Windows 10 and 11
  build/dist/Warming-House-Hockey-0.18.0-Linux.tar.gz   64-bit Linux and the Steam Deck
  ```
- **Standalone zips** (`./Package.command --standalone`): omits all Steam binaries and tags the build with `standalone` so **Online Play** appears grayed out (`STEAM ONLY`) while all solo modes, **Local Play**, and **LAN Play** work offline:
  ```
  build/dist/Warming-House-Hockey-0.18.0-Standalone-Mac.zip
  build/dist/Warming-House-Hockey-0.18.0-Standalone-Windows.zip
  build/dist/Warming-House-Hockey-0.18.0-Standalone-Linux.tar.gz
  ```

Mac, Windows and Linux copies play together over both Steam and LAN, and everybody needs a copy from the same build.

The first build on a machine needs Godot's export templates: in Godot choose **Editor**, **Manage Export Templates**, **Download and Install**. The script says so if they are missing. The Linux package is a `tar.gz` so the program keeps its permission to run. It is left out, with a note, when the Linux template (`linux_release.x86_64`) is not installed. The Linux build has been exported on a Mac and its contents checked, but it has not been run on Linux or on a Steam Deck.

A plain run signs the Mac app for nobody in particular, and another Mac then refuses it until its owner opens **System Settings**, **Privacy & Security** and clicks **Open Anyway**. To avoid that, sign it with an Apple Developer ID and have Apple notarize it (inner `.dylib` libraries are signed automatically before the outer app bundle). Name the certificate and a notarytool keychain profile (made once with `xcrun notarytool store-credentials`):

```
POND_SIGN_IDENTITY='Developer ID Application' POND_NOTARY_PROFILE=my-profile ./Package.command
```

Add `--standalone` to build and notarize the standalone zips instead. This sends the app to Apple and waits a few minutes for the answer. A notarized app opens with a double-click and one **Open**. The right note for either case goes into the zip.

The Windows program is not signed. On the blue "Windows protected your PC" box a player clicks **More info**, then **Run anyway**, once.

What goes into the builds is set in `export_presets.cfg` (six presets: macOS, Windows and Linux, each with a Standalone twin): everything except the Blender sources, `steam_appid.txt`, the `build` folder and the test suites (plus `addons/godotsteam/*` in the Standalone presets). The version number in the file names comes from `application/short_version` in that file. The wording of the notes is in `packaging/`. See [docs/STEAM.md](STEAM.md) for Steamworks setup.

## Tuning

Everything that shapes the game is a number you can change in the Godot Inspector.

**Skating and shooting**: open `scenes/skater.tscn` and select the **Skater** node. Settings are grouped under Skating, Edges and Puck, each with a tooltip. The ones that change the feel most:

- `stride_accel`: how explosive the first few strides are.
- `turn_rate_top_speed`: how tight a turn is at full speed.
- `edge_hold`: how hard you can turn before the skates break loose and scrub speed.
- `carve_retention`: how much speed a clean turn keeps.
- `stop_decel`: how sharp a hockey stop is.

**The game**: open `scenes/main.tscn` and select the **Main** node for `match_seconds`, `team_size` and `ai_skill` (0 to 1: how sharp the computer's skaters are. The Rookie, Pro and All-Star settings are 0.18, this value and 0.94). Rink size and goal placement are on the **Rink** node, camera height and distance on the **Camera** node, and puck friction and bounce on the Puck node in `scenes/puck.tscn`.

Team names and colours are in `src/game/team.gd`.

**Arcade**: the numbers are constants at the top of `src/game/arcade.gd`: how fast the meter fills (`HEAT`, `TRICKLE`), how hard a check has to be (`FLATTEN`, `RUN_UP`), and the reach and length of each special.

**Career, clubs and trophies**: the season's length, the number of playoff places and the tour of the ponds are constants at the top of `src/game/career.gd`. The Team Builder's colours, name ideas and towns are lists in `src/game/custom_club.gd`. Each trophy is one line in `src/game/trophies.gd`: the record it watches, how high that has to get, and the choice it unlocks. To add a prize, add the choice to the end of its list in `src/skater/skater_look.gd` (or a design to `Team.KITS`), then add a trophy that names it.

**Ponds**: `src/rink/pond.gd` has each pond's sky, sun or moon, floodlights, fog, snowfall, ice colour and sounds as plain values, with the stock ones at the top of the file. What stands on the bank is in `src/rink/scenery.gd`, one `_dress_...()` function per pond, built from the props in `src/rink/landmarks.gd`. To add a pond, add it to `Pond.Id` and `COUNT`, give it values in `Pond.named()`, write its `_dress_...()` function and add it to the list in `Scenery.show_pond()`. The camera in a game sees only the far bank, out to about 30 metres behind the boards and 5 metres up, so put what matters there. Anything further back shows in the opening shot, replays and the Locker Room. At night, set `light_specular` to 0 on any light that faces the camera, or the ice mirrors it as a white blob.

**Club styles**: `src/ai/team_style.gd` has one line of seven dials (0 to 1) and a four-skater lineup per club: forecheck, passing, shooting, tempo, physical, flair and caution. Each dial is described at the top of the file. After a change, play the clubs against each other with the `--sim` command under Testing tools to see what it did.

## The skater model

The skater is modelled in Blender and lives in `art/blender/skater.blend`. The game loads the exported copy, `art/models/skater.glb`.

Each skater has a 21-bone Skeleton3D built in `src/skater/skater_rig.gd`. The rig converts the motion controls to local poses for the pelvis, spine, chest, neck, head and both chains of limbs. Shirts, sleeves, shorts and socks share weighted meshes. Rigid equipment follows bone attachments. Each skater gets independent inverse binds for their build. Replay interpolates the recorded controls and runs the same solve.

Each arm has one joint the controls do not drive: `BEND` sits at the elbow and takes half the fold. The sleeve round the elbow hangs on it, between the upper arm and the forearm, so a deep fold turns the cloth in two steps and the sleeve keeps its width. Blended straight from upper arm to forearm it pinched flat.

Loose cloth moves in `shaders/skater_cloth.gdshader`, which pushes each vertex by wind, drag and a ripple. A crease in the model splits one place into several vertices with different normals, and pushing each along its own normal tore the cloth open along every crease, wider the faster the skater went. The rig therefore gives every cloth surface one push direction per place, the average of the normals there (`_cloth_push()`), and stores it where a tangent would go so that it turns with the bones. The shader reads it as `TANGENT`. Bound parts get it in `bind()`; hats, which ride on one joint, get it from `SkaterRig.seamless()` when `_adopt()` sees a cloth material. A mesh drawn with the cloth shader and no push directions would flutter the wrong way, and the locker regression checks for both that and split places.

The head, beard and mustache use matching Blender shape keys in the order defined by `SkaterLook.CHOICES.profile` after Classic. All three share the Exhale, Cheer, Grimace, Strain and Smirk shapes so the jaw and facial hair move together. The head also has a Blink shape. Keep the shape keys and their order when re-exporting.

`src/skater/skater.gd` advances the stride on the physics clock. In `src/skater/skater_visual.gd`, each skate loads, pushes, releases at the toe and returns under the hips. Cornering changes the two paths independently. The lowest point of the rotated steel sets contact height before solving the knee. Loaded blades steer along the measured track of the foot in world space. The solver allows lateral skid on stops and resets its history after a replay or teleport. Keep `RUNNER` in sync with the blade profile in `build_skate()` when editing the boots. The animation regression checks contact, sideways slip during a sprint, reach, recovery, crossovers and sleeve alignment.

The head and neck source is bundled in `art/blender/head.json`. See [head geometry credits](../art/blender/HEAD-CREDITS.md) for the CC0 source files. Rebuilding the model works offline. The build script also exports a reduced version of the head as `art/models/spectator.glb`. The crowd instances that mesh with the same movement phase and cheer timing as each coat.

All eight club crests in `art/marks` are original SVGs, and the game's crest is `art/marks/crest.png`. Run `python3 art/marks/build_ice.py` with Pillow to regenerate the ice grooves, centre-ice seal (`seal.png`), and boot splash (`boot.png`). The maps are checked in, so playing does not require Python. The interface uses [Archivo](https://github.com/google/fonts/tree/main/ofl/archivo) under the [SIL Open Font License](../art/fonts/archivo/OFL.txt). The weight and width presets live in `src/ui/pond_style.gd`. For jersey numbers and ice lettering, Barlow Condensed comes from [Google Fonts](https://github.com/google/fonts/tree/main/ofl/barlowcondensed) under the [SIL Open Font License](../art/fonts/OFL.txt).

The Blender scene contains 31 objects.

- **16 moving parts** include `torso`, `head`, `thigh_L/R`, `shin_L/R`, `skate_L/R`, `upper_arm_L/R`, `forearm_L/R`, `glove_L/R`, `glove_top` and `stick`.
- **15 pieces of gear** that ride on the head or torso. The game shows the ones a skater has chosen and hides the rest: `hat_toque`, `hat_beanie`, `hat_helmet`, `hat_cap`, `hat_trapper`, `hat_band`, `hair_top`, `hair_short`, `hair_flow`, `beard`, `mustache`, `shades`, `visor`, `hood`, `flannel`.

The blade and shaft share a single mesh with a 53° lie. The stick pivots at the heel and mirrors for a left shot. Each glove turns independently of its cuff. While the stick is simply carried the knob rides beside the top-hand hip (`TOP_HIP`), and it comes out in front for a shot, a poke, the backhand or a hard stride without the puck. The shaft can rock back onto the heel as far as `SHAFT_LOW` (42°) so the knob can sit that low.

The top arm is short for where the knob sits, so its elbow has to fold, and `_top_elbow()` chooses where. The elbow can be anywhere on a ring around the line from shoulder to wrist. The function weighs every place on that ring: it prefers the elbow down, back and out, leans it toward the way the glove's cuff opens (`TOP_CUFF_PULL`), and charges for an elbow inside the jersey (`TOP_ELBOW_OUT`), too near the shoulder's height (`TOP_ELBOW_DROP`) or above or below the wrist by more than `TOP_ELBOW_OVER` and `TOP_ELBOW_UNDER`. Because it is one weighing and not a set of rules, the elbow cannot flip across the arm as the hand moves. `TOP_ELBOW_RATE` still smooths whatever swing is left. A folded arm also draws its shoulder back a little (`TOP_SHOULDER_BACK`).

Skating hard away from the puck, the lower hand comes off the stick (`_one_hand`). The knob then rides in front of the top-hand hip (`ONE_HAND_KNOB`) and a stride swings it ahead and back (`ONE_HAND_SWING`). Keep it inside the elbow: the top glove is built for a forearm that arrives from outside the hand, as it does with both hands on, and a knob carried wide of the elbow bends the wrist about 70°. The knob also leans into a turn with the upper body (`ONE_HAND_LEAN`), on the line the body rolls about, and sits further out on a broader build (scaled by `_shoulder_width`). Left upright over the hips, it ends up under a shoulder leaning toward it, which folds the arm, or wide of one leaning away, which lines the forearm up with the shaft; both bend the wrist 45–55°. The blade skims the ice (`ONE_HAND_BLADE_UP`), pointed at a spot ahead (`ONE_HAND_BLADE_AIM`), and slides ahead and back with the hand. In `animation_regression.gd`, `check_stride()` holds the wrist within 30° of `TOP_CUFF` through a straight sprint and the blade just over the ice, and `check_one_hand_turns()` holds it within 35° through the tightest turn each way on the usual, narrowest and broadest builds.

Striding hard with both hands on and nothing for the stick to do (`_stick_out`: not carrying, shooting, passing, poking, blocking or defending), the stick is carried out in front, the way the body leans. The knob moves ahead of the hips (`STRIDE_KNOB_AHEAD`), the hands come closer together (`STRIDE_HANDS_IN`), the shoulders turn less with each push (`STRIDE_TWIST_CUT`) and the blade leads (`STRIDE_BLADE_AHEAD`). The hands go with the shoulders when a lean shifts them to one side of the hips (`STRIDE_LEAN`). The stick then rides where the hands hold it: the blade slides out and back on the ice as the hips sink and rise through the stride. Do not pin the blade to one spot in this pose. With the knob beside the hip and the blade held still, each stride shoved the top hand up under the leaning shoulder and bent the wrist 60–110° for part of it. The blade's lead fades out as the puck comes within `STRIDE_BLADE_NEAR`, which leaves the blade within about 15 cm of where the game has it.

That is the pose the lower hand comes off from, and the change goes in order (`_one_ramp`). The lower hand is off the stick by `ONE_HAND_LET_GO`, and only from `ONE_HAND_CARRY_FROM` does the top hand start for its one-handed place: a hand that is leaving while it still holds the stick drags the knob after it. The hand also waits until the stick has had nothing to do for `ONE_HAND_SETTLE` seconds, so it does not leave halfway through a follow-through. `check_hand_comes_off()` holds the wrist within 38° through the two-handed sprint and within 36° while the hand comes off, at several points in the stride, for both shots and two builds, and after a shot.

Rushing the puck at speed (`_rush`: striding hard while carrying, not shooting, passing, protecting or mid-deke), the blade is pinned to the puck rather than sliding freely, so the top hand adapts to the stick's length instead. It hangs `RUSH_HANG` below its shoulder, at the spot on the ring around the blade that minimizes `_rush_spot_cost()` — staying beside the hip (`RUSH_ACROSS`) while clearing the jersey (`RUSH_BODY_WIDE`, `RUSH_BODY_DEEP`, `RUSH_BODY_AHEAD`) and stopping no further behind the shoulder than `RUSH_BEHIND`. The same grounded stick-length ring (`_stick_ring`) also covers standing backhand carries, puck protect and grounded dekes so the shaft never flips vertical and drives the knob above the head, with the jersey ellipse shifting with the leaning chest on wide turns. The shaft may lie flatter (`RUSH_SHAFT_LOW`) through rushes, passes and shot follow-throughs; `_overhand_angle()` rolls the glove within its legal overhand band toward the constrained forearm; `_top_elbow()` leans harder toward the cuff (`_elbow_pull`), may ride higher when the hand draws back beside the hip (`RUSH_ELBOW_OVER`, `RUSH_ELBOW_FROM`), and relaxes `TOP_ELBOW_DROP` when a shot or pass lifts the hand toward shoulder height. Turning into the stick side opens the chest, straightens the back slightly, keeps the hips less far inside (`RUSH_TURN_*`), and seats the puck nearer the heel (`RUSH_SEAT`) so the puck does not jam under the body. `check_puck_rush()` and `check_stick_actions()` in `animation_regression.gd` check straight rushes, turns each way, backhand carry height and wrist angle, weave smoothness, puck protect, dekes, shots and passes.

A skater who is not pushing and has no part in the play stands easy: `_ease` rises over about a second when the puck is more than 6 to 10 m away and falls quickly when the play returns. It lifts the hips (`EASE_RISE`) and straightens the back (`EASE_STRAIGHTEN`). Face-offs, the locker room and anyone carrying, shooting, checking or stopping keep the ready crouch. Slow idle motion (the weight drifting between the feet, the locker-room glance and smile) reads `_idle_time`, which does not wrap every breath the way `_breath_phase` does.

The top hand wears `glove_top` (true left-hand chirality for a right shot, mirrored in X onto the right hand for a left shot by `apply_look()`). The padded back of the glove faces forward/out, the palm is hidden against the knob, the four fingers wrap over the front and curl underneath (pinky at the knob), and the thumb runs down the shaft toward the blade (+Y). Its three backhand rolls angle toward the knob end (ulnar tilt).

The glove has no cuff of its own. Its wrist is a ball over the butt end of the stick, centred at `TOP_WRIST`, and the cuff is the `forearm_L`/`forearm_R` gauntlet, which rides on the forearm and turns about the middle of that ball. The forearm reaches the top hand from a different side in every stance, so a cuff fixed to the glove met the arm at 50° to 100°; on the ball it meets the hand cleanly. `TOP_CUFF` is the way the forearm leaves the wrist with the hand at rest, and the elbow search leans toward it. The ball hides the joint but not the angle: a pose that brings the forearm in more than about 40° off `TOP_CUFF` still reads as a bent wrist, so fix the pose, not the glove. `TOP_WRIST` and the ball's size must match between `skater_visual.gd` and `build_skater.py`. The gauntlet is open at the top, with a floor set down inside it, so the sleeve runs into a cuff and not onto a lid.

The lower hand wears `glove_L` or `glove_R` palm-up (palm −Z cradling the shaft from below, knuckle row +Z facing down toward the ice, thumb on the outside pointing down the shaft), and slides along the shaft or releases during a sprint or tuck. If you change the pads or shaft length, check `TOP_GRIP` and `TOP_WRIST` in `skater_visual.gd` and the pad positions in `check_glove_shape()` in `locker_regression.gd`.

**To change how the skater looks**, open `skater.blend` in Blender, edit, save, then export:

```
blender --background art/blender/skater.blend --python art/blender/export_skater.py
```

Three things must stay as they are for the game to pick the model up:

- **Object names**, as listed above.
- **Each part's origin**, which sits on the joint it pivots at, and its length. They are listed at the top of `art/blender/build_skater.py`. Gear shares the origin of the part it is worn on.
- **Material names.** The game recolours a material by its name, and gives every skater their own copy. The club sets `jersey`, `yoke`, `band`, `hem`, `armband`, `cuff`, `collar` (the pieces of the jersey a stripe design can pick out), `sock`, `sock_stripe` and `pants_stripe`. The skater's look sets `skin`, `hair`, `toque`, `hat_trim`, `hood`, `glove`, `glove_trim`, `shaft`, `shaft_accent`, `blade`, `tape`, `grip`, `skate`, `holder` and `lace`. The eye colour uses `iris`. The rest (`pants`, `palm`, `eye`, `dark`, `lens`, `steel`) are used as they appear in Blender.

**To add a choice to the locker room**, edit `src/skater/skater_look.gd`. A new colour for something is one more entry in its list of names and its list of colours. A new piece of gear is a new object in the model, plus its name in `HEAD_GEAR` or `BODY_GEAR` and a line in `worn()` saying when it is on. Jersey designs are in `src/game/team.gd` (`KITS`, `KIT_TRIM` and which club wears which in `CLUB_KITS`).

`build_skater.py` is the script that generated the model. Running it rebuilds `skater.blend` from scratch and **overwrites any hand edits**, so use it only to start over. (As of December 2026 the `.blend` holds no hand edits: an unchanged run reproduces `skater.glb`, `spectator.glb` and the textures byte for byte.)

Every part must face outward. The game culls back faces, so a part that is inside out loses its near wall and shows the inside of its far one, lit backwards. Blender's `recalc_face_normals` guesses which side is the outside and guessed wrong for the whole left sleeve, which shipped inside out until it was caught. `_turn_shells_outward()` in the build script now turns back any closed shell that encloses negative volume and prints `TURNED OUTWARD` when it does, and the locker regression fails if any body part is inside out, which also covers hand edits made in Blender. It calls `face_textures.py` to generate the facial, hair and jersey PBR maps in `art/textures/` aligned to `head.json`, assigns frontal head and eye UVs, and bakes soft AO (`RGB`) plus per-vertex dynamic cloth looseness (`A`) into the `Shading` colour attribute. Keep that colour attribute active when editing in Blender so the exporter preserves both shading and cloth pin weights.

## Project layout

```
scenes/          main.tscn (the game), skater.tscn, puck.tscn
src/game/        match.gd, team.gd, cup.gd, goal_replay.gd
                 controls.gd (which key and button each control is on, and moving them)
                 benchmark.gd (times each preset for Settings and --benchmark)
                 first_look.gd (picks a starting preset the first time the game runs on a computer)
                 handheld.gd (tells a Steam Deck from a desk, and what starts out differently there)
                 career.gd (seasons, standings, playoffs, going up and down)
                 custom_club.gd (a Team Builder club), trophies.gd (what to do and what it unlocks)
                 arcade.gd (arcade rules: heat, big hits, the six specials and their effects)
                 skills_rink.gd (five practice stations)
                 local_player.gd (controls), local_roster.gd (lobby and skater assignments)
                 locker.gd (the save file: looks, clubs, the career and the records)
src/skater/      skater.gd (movement, shooting, passing, poke checks)
                 skate_skills.gd (skater roles, moves, stamina and contact)
                 skater_visual.gd (poses and dresses the Blender model), player_controller.gd (input)
                 skater_look.gd (hats, hair, gloves, sticks: every choice in the locker room)
src/ai/          team_brain.gd (computer-controlled skaters), team_style.gd (how each club plays)
src/puck/        puck.gd
src/rink/        rink.gd, goal.gd, ice_marks.gd (skate cuts), crowd.gd (spectators)
                 pond.gd (the six ponds: light, weather, ice and sound for each)
                 scenery.gd (builds a pond: sky, lights, trees, snowfall and what is on the bank)
                 render_scale.gd (how many pixels the pond is drawn with, and the frame rate to hold)
                 landmarks.gd (cabins, fish houses, the lift bridge, Paul and Babe and the other props)
                 kit.gd (small helpers for building props out of boxes and cylinders)
                 impact_fx.gd (snow, ice and wood chips thrown up by shots, checks and goals)
src/camera/      broadcast_camera.gd
src/ui/          hud.gd (scoreboard and banners), field_guide.gd, frame_counter.gd
                 clubhouse.gd (menus, bracket, standings, Team Builder and Trophy Case pages)
src/audio/       pond_audio.gd (music, ambience and effects)
                 announcer.gd (the two-voice broadcast booth: which lines to say and when)
src/net/         net_session.gd (hosting, joining, the lobby, snapshots, events and guessing ahead)
                 net_state.gd (packing skaters and the puck into a snapshot and posing them from one)
                 net_pad.gd (a remote player's controls, as the host hears them)
                 join_code.gd (6-character Steam lobby codes, 8-char LAN codes and typed addresses)
                 steam_bridge.gd (GodotSteam init, lobbies, invites, Rich Presence and Achievements)
addons/          godotsteam/ (GodotSteam 4.24 GDExtension for macOS universal, Windows x64, Linux x64)
src/dev/         demo_pilot.gd, shot_recorder.gd, bench.gd, regression.gd, local_regression.gd, skills_regression.gd,
                 ai_regression.gd, locker_regression.gd, pond_regression.gd, arcade_regression.gd,
                 career_regression.gd, audio_regression.gd, animation_regression.gd, menu_ux_regression.gd,
                 announcer_regression.gd, render_scale_regression.gd, online_regression.gd,
                 steam_regression.gd, online_film.gd
tools/           generate_announcer.py (renders the announcers' lines with ElevenLabs; needs your own API key)
packaging/       the READ ME FIRST notes that go into the Mac, Windows and Linux packages
docs/            the player's manual, this page and the pictures in the README
shaders/         ice, snow, winter_sky, skate marks, shadows under the blades, rings on the ice,
                 arcade rings, lit windows on the skyline, the northern lights, skater_skin,
                 skater_eye, skater_hair, dynamic skater_cloth and skater_gear
art/blender/     skater.blend, head.json and the scripts that build textures and export GLBs
art/textures/    generated PBR maps for facial skin, hair strands and pro-knit hockey jerseys
art/models/      skater.glb and spectator.glb (what the game loads)
audio/           outdoor CC0 hockey Foley WAVs (CREDITS.md), organ/UI cues and build_audio.py,
                 crowd, organ-sting, countdown, buzzer and chime cues from build_broadcast_audio.py
audio/announcer/ manifest.json (every line the announcers can say) and the rendered clips
```

The rink, goals, spectators and everything on the banks of the six ponds are built in Godot. Outdoor hockey Foley, ice, wood-box, snowbank, skate, wind, crowd and horn effects are curated CC0 recordings documented in `audio/CREDITS.md`; `organ.wav`, `tick.wav` and `power.wav` come from `audio/build_audio.py`. The loop settings live in the WAV import files, and Settings volume sliders (`ON-ICE SFX`, `LAKE AMBIENCE`, `CLUBHOUSE MUSIC`, `ANNOUNCERS`) and gamepad layout save alongside locker settings.

Large binary files (`.blend`, `.glb`, `.png`, audio and others listed in `.gitattributes`) are stored with Git LFS.

## Testing tools

Import once after a fresh checkout. The regression suites drive keyboard and simulated gamepad input, exercise the buzzer, replays and pause, and use controlled scores to test the bracket. The local suite also checks joining, switching, camera framing, controller replacement and co-op rounds. The skills suite covers the drills, puck physics, controls, roles, give-and-go and defense. The AI suite sets up situations and checks what the computer does: team shape, late-game plans, pass selection, shot blocks and skating around the goal. The pond suite builds all six ponds and checks the menu row, the saved choice, the opening shot and where each cup round is played. The arcade suite checks the rules row, the heat meter, big hits, each special and the double for a long shot, and that a Pond Rules game has none of it. The career suite plays a club through seasons, playoffs, promotion and relegation, builds and deletes clubs in the Team Builder, earns trophies and checks what they unlock, and reads it all back from a save. A nonzero exit or missing `REGRESSION failures=0` indicates failure.

```
godot --headless --path . --import
godot --headless --fixed-fps 60 --path . --script src/dev/regression.gd --quit-after 2800
godot --headless --fixed-fps 60 --path . --script src/dev/local_regression.gd --quit-after 1900
godot --headless --fixed-fps 60 --path . --script src/dev/skills_regression.gd --quit-after 2800
godot --headless --fixed-fps 60 --path . --script src/dev/ai_regression.gd --quit-after 9000
godot --headless --fixed-fps 60 --path . --script src/dev/locker_regression.gd --quit-after 8000
godot --headless --fixed-fps 60 --path . --script src/dev/pond_regression.gd --quit-after 9000
godot --headless --fixed-fps 60 --path . --script src/dev/arcade_regression.gd --quit-after 12000
godot --headless --fixed-fps 60 --path . --script src/dev/career_regression.gd --quit-after 9000
godot --headless --fixed-fps 60 --path . --script src/dev/audio_regression.gd --quit-after 6000
godot --headless --fixed-fps 60 --path . --script src/dev/animation_regression.gd --quit-after 9000
godot --headless --fixed-fps 60 --path . --script src/dev/menu_ux_regression.gd --quit-after 9000
godot --headless --fixed-fps 60 --path . --script src/dev/announcer_regression.gd --quit-after 6000
godot --headless --path . --script src/dev/render_scale_regression.gd
```

The last one needs no game: it drives the picture-size governor (`src/rink/render_scale.gd`) with pretend graphics chips and checks that each settles on a steady frame rate without hunting (`RENDER SCALE REGRESSION failures=0`).

`online_regression.gd` runs in real time, so leave `--fixed-fps` off. It tests lobby, puck drop, remote controls, leaving, joining a game under way, coming back to one, goals, replays, host pause, rematch and a slow/lossy link (`ONLINE failures=0`). `steam_regression.gd` checks GodotSteam GDExtension registration, `SteamBridge` safe offline fallback, room-code & invite guards, open lobbies and their listing, and all 14 trophy-to-achievement IDs (`STEAM REGRESSION failures=0`).

Steam itself is never running in the suites. `steam_regression.gd` holds a pretend one, the inner class `Stand`, which answers the bridge's lobby calls from memory and delivers each answer on the next `run_callbacks()`, as Steam does. `SteamBridge.stand_in(double)` attaches it and `stand_in(null)` puts it away; a bridge on a stand-in never makes a network connection. The menu suite uses the same `Stand` for the Find a Game screens. It lives in a `*regression.gd` file so the export filter keeps it out of the builds. What this cannot show is a real lobby on Steam's servers: hosting, listing and joining between two Steam accounts still needs trying by hand.

```
godot --headless --path . --script src/dev/online_regression.gd
godot --headless --path . --script src/dev/steam_regression.gd
```

The suites, the demo and the simulator always use the stock looks and start on Lake Nokomis, so they never read or change your saved locker.

Other useful commands follow.

```
# Computer plays computer for 180 seconds as fast as the machine allows, then prints
# every goal, the final score, and counts of shots, passes and steals, with a line
# per team that adds saucers, one-timers, dekes, blocks and checks.
godot --headless --fixed-fps 60 --path . -- --sim=180

# Pick the clubs by their order in the manual's table (0 Loons to 7 Iron) and the skill
# of both sides or each side. --seed makes a game repeatable.
godot --headless --fixed-fps 60 --path . -- --sim=180 --home=4 --away=3 --skill=0.94
godot --headless --fixed-fps 60 --path . -- --sim=180 --home-skill=0.18 --away-skill=0.6 --seed=7

# The same by arcade rules. The team lines add big hits, knockdowns and specials.
# Works with --game too.
godot --headless --fixed-fps 60 --path . -- --sim=180 --arcade

# Free Skate routine: chase the puck, score, hockey stop, carve, brake. Prints speed
# and state four times a second.
godot --headless --fixed-fps 60 --path . -- --demo

# Skip the menu and go straight into a 4-on-4 game.
godot --path . -- --game

# Watch an AI exhibition with stock settings and no locker writes.
# Use --always-up to attack up or --end-view for the fixed home end. Omit --cinematic for Balanced.
godot --path . -- --exhibition --pond=0 --home=0 --away=2 --seed=23 --cinematic

# Record with game sound and allow the mixer to shut down after the clip.
godot --path . --resolution 1600x900 --fixed-fps 30 --write-movie /tmp/pond.avi -- --exhibition --away=2 --seed=23 --cinematic --clip-seconds=17

# The pond is normally drawn with as many pixels as the graphics chip can keep
# smooth, or the share picked on the Resolution slider in Settings. Hold it at
# a fixed share of the window instead (1 = every pixel) to compare speeds or
# looks; this also leaves the frame rate uncapped. Movie captures, --shots and
# the suites always use 1.
godot --path . --print-fps -- --exhibition --render-scale=0.5

# Run the Settings benchmark as the game opens, print the figures and quit.
godot --path . -- --benchmark

# Behave as on a Steam Deck on any computer: pad prompts from the start, Steam's
# keyboard asked for on typed rows, and a new save's handheld defaults.
godot --path . -- --deck

# Start on a pond without changing the saved one: 0 Nokomis, 1 Isles, 2 Gull,
# 3 Bemidji, 4 Duluth, 5 Gunflint. Works with --game, --demo and --sim too.
godot --path . -- --game --pond=4
```

To try online play with two windows on one machine, host in one and join in the other. `--host` and `--join=` skip the menus, and the `--net-` options make the connection worse on purpose: milliseconds of delay each way, milliseconds of random extra delay, and the share of packets thrown away.

```
godot --path . -- --host --no-steam
godot --path . -- --join=127.0.0.1 --no-steam --net-lag=60 --net-jitter=15 --net-loss=0.02
```

Use `--no-steam` to test the LAN/ENet fallback even while Steam is open, `--steam-app-id=<id>` to override the App ID, and `--no-predict` to see a guest's skater strictly as the host sees it. See [docs/STEAM.md](STEAM.md) for Steamworks setup, testing with Spacewar (`480`), achievements and cloud saves.

Add `--shots=/some/folder` to any windowed run to save a screenshot every second, and `--closeup` with `--demo` to put the camera beside the skater for a look at the model.

### Measuring speed

`src/dev/bench.gd` times a stretch of play and prints one line of JSON starting `BENCH`: frame time (mean, median, 95th and 99th percentile), graphics time, draw calls, triangles and video memory. Every option is listed at the top of the file.

```
# Time 20 seconds of an exhibition at 1920x1080 on a named preset
# (lite, performance, balanced or cinematic; --graphics= works with --exhibition).
godot --path . --disable-vsync -- --exhibition --seed=23 --pond=0 --graphics=balanced \
    --render-scale=1 --bench=20 --bench-window=1920x1080

# What one part of the picture costs: the same run with it switched off.
godot --path . --disable-vsync -- --exhibition --seed=23 --graphics=balanced \
    --render-scale=1 --bench=20 --bench-window=1920x1080 --bench-off=ssr

# The same frames of the same game as pictures, to compare before and after a change.
godot --path . --fixed-fps 60 --disable-vsync -- --exhibition --seed=23 --graphics=balanced \
    --render-scale=1 --bench=1 --bench-window=1920x1080 --bench-shots=/tmp/before --bench-off=particles,hud
```

With `--fixed-fps 60` and a seed, two runs of one build draw the same frames, apart from snowflakes, breath and what the announcers say, which `--bench-off=particles,hud` hides. The freeze on a big hit is timed on the real clock, so two builds that draw at different speeds drift apart after the first one; compare frames from before it.

### The Lite preset and the renderer

Performance, Balanced and Cinematic are drawn by Godot's Forward+ renderer. **Lite** is the Performance picture drawn by its Mobile renderer, which costs about half as much a pixel and has no screen-space reflections, ambient occlusion, volumetric fog or subsurface scattering. The engine picks its renderer before any of the game runs, so the choice travels in a file: `project.godot` names `user://renderer.cfg` as its settings override, `Locker.leave_renderer()` writes that file when the saved preset is Lite and deletes it for any other, and the change takes effect the next time the game starts. `Scenery.drawn_quality()` is the preset on screen until then. To try it without touching a save:

```
godot --path . --rendering-method mobile -- --exhibition --graphics=lite
```

A shader that asks for something only Forward+ has can be fenced with `#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS`, as `shaders/skater_skin.gdshader` does for skin scattering.
