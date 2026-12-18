# Pond Hockey Championships

Arcade 4-on-4 on six frozen Minnesota lakes, from a Minneapolis park to the Gunflint Trail. Play solo, share the screen with up to three friends, or play online with each of you on your own computer. Home attacks right and Away attacks left.

## Play on Mac

Double-click **Play.command** in Finder with Godot 4.8 installed. The launcher imports a fresh checkout, tries normal sound, then retries silently if startup stalls for about ten seconds. This Mac has occasionally stalled in CoreAudio before the scene loads. Use `./Play.command --silent` to skip the wait.

You can also import `project.godot` in Godot and press Play, or run `godot --path .` from this folder. Use `godot --path . --audio-driver Dummy` for silent play.

## Send it to friends

Friends do not need Godot. Double-click **Package.command** (or run `./Package.command`) to build a Mac app and a Windows program. Each is zipped with a short **READ ME FIRST** note, and both zips land in `build/dist`:

```
build/dist/Pond-Hockey-Championships-0.12.0-Mac.zip        Apple silicon and Intel
build/dist/Pond-Hockey-Championships-0.12.0-Windows.zip    64-bit Windows 10 and 11
```

Send a zip any way you like: AirDrop, a shared drive, a download link. Mac and Windows copies play online together, and everybody needs a copy from the same build.

The first build on a machine needs Godot's export templates: in Godot choose **Editor**, **Manage Export Templates**, **Download and Install**. The script says so if they are missing.

A plain run signs the Mac app for nobody in particular, and a friend's Mac then refuses it until they open **System Settings**, **Privacy & Security** and click **Open Anyway**. To spare them that, sign it with an Apple Developer ID and have Apple notarize it. Name the certificate and a notarytool keychain profile (made once with `xcrun notarytool store-credentials`):

```
POND_SIGN_IDENTITY='Developer ID Application' POND_NOTARY_PROFILE=my-profile ./Package.command
```

This sends the app to Apple and waits a few minutes for the answer. A notarized app opens with a double-click and one **Open**. The right note for either case goes into the zip.

The Windows program is not signed. On the blue "Windows protected your PC" box a friend clicks **More info**, then **Run anyway**, once.

What goes into the builds is set in `export_presets.cfg`: everything except the Blender sources, the `build` folder and the test suites. The version number in the file names comes from `application/short_version` in that file. The wording of the notes is in `packaging/`.

## Pick a game

Navigate menus with **mouse** (hover, click rows, click `‹`/`›` arrows, click directly on volume bars, click tabs, click `‹ BACK` or right-click to go back), **WASD / Arrow keys**, or **gamepad left stick / D-pad**. Switch tabs with **Q / E**, **LB / RB** or by clicking a tab. Confirm with **Enter**, **Space**, **A** or left-click; go back with **Esc**, **Backspace**, **B** or right-click. Escape on the title screen exits the game.

The main menu groups everything into five clean entries:

- **Play** — **4-on-4 Game** (pick two teams, pond, Rookie/Pro/All-Star difficulty, and Pond Rules or [Arcade](#arcade)), **Nokomis Cup** (travelling eight-team knockout bracket across the lakes), **Career** (multi-season promotion/relegation leagues — see [Career](#career)), **Local Play** (two to four players on any mix of gamepads and keyboards), and **Online Play** (two to four players, each on their own computer — see [Online Play](#online-play)).
- **Practice** — **Free Skate** (open ice with shot speed and instant puck reset), **Skills & Drills** (five drills, six roles and two controller layouts), and the five-tab **Field Guide**.
- **Clubhouse** — **Locker Room** (tabbed skater customization — see [Locker Room](#locker-room)), **Team Builder** (up to four custom clubs), and **Trophy Case** (14 unlockable prizes).
- **Settings** — pick the active **Pond** (updates the lake scenery live behind the menu — see [The six ponds](#the-six-ponds)), adjust **On-Ice SFX**, **Lake Ambience** and **Clubhouse Music** volumes, and choose the saved **Gamepad** layout (`Classic` or `Skill Stick`). Also available from the pause menu.
- **Quit** — exits the game.

A game from the menus opens with a few seconds of the camera taking in the pond before the face-off. Press Enter or A to cut it short. Restarts and rematches go straight to the puck drop.

## The six ponds

Every pond has the same rink, ice and rules, so the hockey plays the same everywhere. What changes is the place, the light, the weather and what you hear.

| Pond | Where | What it is like |
|---|---|---|
| Lake Nokomis | Minneapolis | Golden hour at the pond hockey festival: tents, fire pits, the warming house and light flurries. |
| Lake of the Isles | Minneapolis | A night game under floodlights, with candles in ice along the boards, houses on the shore and the skyline behind the trees. |
| Gull Lake | Brainerd | A clear, bright noon in the middle of an ice fishing village: fish houses, trucks, sleds and a bait shop. The lake ice booms now and then. |
| Lake Bemidji | Bemidji | Heavy snow among the birches, with Paul Bunyan and Babe the Blue Ox watching from the bank. |
| Duluth Harbor | Duluth | Dawn on Lake Superior beside the pier: the Aerial Lift Bridge, the lighthouse, sea smoke off open water, and a laker that sounds its horn. |
| Gunflint Lake | Gunflint Trail | Black ice in the wilderness at night, lit by the moon, lanterns and the northern lights. A small crowd, so it is quiet. |

The pond you pick is used for 4-on-4, Free Skate, Skills, the Locker Room and Local Play, and is remembered between sessions. Cup games are played where the bracket says, and the menu returns to your pond afterwards.

## Locker Room

Open **Clubhouse -> Locker Room**. Your skater stands at centre ice and turns slowly while you change things—click and drag on the left side of the screen anytime to spin the skater manually. Settings are grouped into three tabs (**Player**, **Look**, **Gear**); switch tabs with clicks, **Q / E**, or **LB / RB**. Every change is saved as you make it. **Esc**, **B**, right-click or **Done** returns to the Clubhouse.

| Row | Choices |
|---|---|
| Player | P1 to P4. P1 is also your skater in solo games. In Local Play each person gets the look of their player number. |
| Jersey | Try your gear on with any club's jersey. This also sets your team for the next game. |
| Number | 0 to 99. A computer teammate with the same number takes another. |
| Shoots | Right or left. This is the side you carry the puck on, so it changes how the game plays, not only how it looks. |
| Headwear | Toque, beanie, helmet, ball cap, trapper, ear band or no hat |
| Hat colour | The club's colours or one of eleven of your own, and one to win |
| Hair, hair colour | Short, flow or shaved, in six colours |
| Face | Clean, mustache or beard |
| Skin | Six tones |
| Eyewear | None or shades |
| Under the jersey | Nothing, or a hoodie in grey, black, navy or cream, and two to win |
| Gloves | Brown leather, black, navy, white, red or the club's colours, and two to win |
| Stick | Wood, carbon, white, gold, retro blue or the club's colours, and three to win |
| Tape | Black, white, pink or the club's colour, and two to win |
| Skates | Black, white, vintage brown or blackout, and two to win |

**Surprise Me** deals a random look and keeps your number and shooting side. Apart from **Shoots**, nothing here changes how your skater plays; that is what roles are for.

The gear "to win" is unlocked by trophies and stays out of the lists until you have it. See [Trophy Case](#trophy-case).

Each club wears one of four jersey designs (classic, yoke, hoops, clean) in its own colours, with its initial on the chest. Computer skaters get a look of their own that stays the same from game to game, so you can learn who is who.

Looks, the pond you picked, your career, your clubs and your trophies are kept in a small text file, `locker.cfg`, in the game's user folder (on a Mac: `~/Library/Application Support/Godot/app_userdata/Pond Hockey Championships/`). Delete it to start over.

## Career

Pick **Play -> Career**, choose a club and Pond Rules or Arcade, and start in the Park League. The career is for one player.

- **A season** is seven games, one against each of the other seven clubs, on a tour of the six ponds. You play your own games. The other three games each week get quick results. A win is 2 points and an overtime loss is 1.
- **The standings** come up after every game, with that week's results beside them. Enter plays the next game. Esc goes back to the career menu.
- **The playoffs** are for the top four: first plays fourth and second plays third in the semifinals, then the final on Lake Nokomis. If you finish fifth or lower, they are played without you.
- **Going up**: reach the final and you start next season a league higher. The Park League plays at Rookie, the City League at Pro and the State League at All-Star.
- **Going down**: finish seventh or eighth in the City or State League and you drop one. Nobody drops out of the Park League.
- **Saving**: the career is saved after every game. Leaving a game from the pause menu costs nothing; that game is still to play. **New Career** on the career menu erases it (it asks twice) and keeps your trophies and clubs.

### Team Builder

Make up to four clubs of your own. The builder opens on a new club that the game has made up; **Keep This Team** keeps it and **Another Idea** deals a different one. Your skater from the Locker Room models the jersey while you change it.

| Row | Choices |
|---|---|
| Team | Step through your clubs, and a new one while there is room |
| Name | Type up to ten characters, or use left and right for ideas. Two clubs cannot share a name |
| Town | One of eighteen Minnesota towns |
| Sweater, Stripe | Eighteen colours each. They cannot be the same |
| Design | Classic, yoke, hoops or clean, and two more to win |
| Style | How the computer runs the club: one of the eight styles in [The eight clubs](#the-eight-clubs) |
| Skater 1 to 4 | The role of each skater in the lineup |

**Surprise Me** changes the colours, design, style and lineup and keeps the name and town. **Delete Team** asks twice, and refuses while your career is with that club. A club you have made appears after the stock eight in every team list: 4-on-4, the Nokomis Cup, Local Play, the Locker Room's jersey row and a new career. In the cup and in a career it takes the place of one of the eight.

### Trophy Case

Fourteen trophies, each of which unlocks one thing. The Trophy Case shows how far along each one is. Games count when a person, or people on the same team, play the computer. A game between two people counts for nothing.

| Trophy | How | Unlocks |
|---|---|---|
| First Win | Win a game | Candy cane stick |
| Regular | Win 10 games | Gold gloves |
| Fifty Goals | Score 50 goals | Red hot stick |
| Shutout | Win without letting one in | Ice blue skates |
| Sudden Death | Win a game in overtime | Gold tape |
| Pond Hopper | Win on all six ponds | Teal hat |
| Cup Winner | Win the Nokomis Cup | Throwback jersey design |
| Giant Killer | Beat an All-Star team | Red hoodie |
| Bruiser | Land 25 big hits in Arcade | Purple gloves |
| Long Range | Score 5 long-shot doubles in Arcade | Neon stick |
| Showtime | Use 10 specials in Arcade | Neon tape |
| Park Champs | Win the Park League final | Forest hoodie |
| City Champs | Win the City League final | Captain jersey design |
| State Champs | Win the State League final | Gold skates |

A new prize is named on the result screen of the game that won it. Gear goes into the Locker Room lists and jersey designs into the Team Builder.

## Local Play

1. Choose **Local Play**. Press **A** on each gamepad to join. For two players on one keyboard, press **1** for WASD and **2** for arrows. Mix any of these controls up to four players. Press **B** on a pad or repeat its keyboard join key to leave.
2. Choose **Home** or **Away** with the D-pad, A/D or left/right arrows. Each person moves their own player number. Use D-pad up/down, W/S or the up/down arrows to change your starting role.
3. Press **Start** or **Enter**. Pick teams and difficulty, then select **Drop the Puck**. For a co-op tournament, put everyone on **Home** and select **Play Nokomis Cup**. The bracket determines your opponents.

Follow your coloured ring and P1–P4 label. Passing to a friend keeps both of you on your skaters. An ordinary pass to a computer teammate gives the passer control of the receiver. Use a give-and-go to stay with the original skater and get the puck back. If a computer teammate picks up a loose puck, the nearest player on that side takes control. Switching skips skaters controlled by friends.

If a gamepad disconnects during play, the game pauses. Press **A** on a free pad or **1** or **2** for an unused keyboard layout, then select **Resume**. Players keep their controls through restarts, rematches and Cup rounds. Returning to the main menu clears the lineup.

### Shared keyboard

| Action | Join with 1 | Join with 2 |
|---|---|---|
| Skate and aim | WASD | Arrow keys |
| Hustle | Shift | Period |
| Stop | Ctrl or C | Slash |
| Charge and shoot, or poke check | Space | N |
| Pass or switch | E | M |
| Flip | F | Comma |
| Deke left or right | J or L | 7 or 9 |
| Quick shot | I | 8 |
| Power shot | Hold K, release and tap I | Hold 0, release and tap 8 |

Press **H** for help. **V** toggles sound when the arrow layout is in use. Otherwise use **M**. Some keyboards miss simultaneous key presses. If movement cuts out when both players shoot or turn, try a gamepad for one player.

## Online Play

Up to four people play one game, each on their own computer and each with one skater. One of you hosts and the rest join. There is no account, no sign-in and no server: the computers talk straight to each other. Everybody needs the same version of the game.

**To host:** choose **Play**, **Online Play**, **Host a Game**. The lobby shows a join code such as `8K2M-4QXT`. Read it out or select **Copy Code** and paste it into a message. Pick the clubs, pond, difficulty and rules, wait for your friends to show up on the right, then select **Drop the Puck**.

**To join:** choose **Play**, **Online Play**, **Join with a Code**, type the code (or paste it with Cmd+V / Ctrl+V) and select **Connect**. A game hosted on the same Wi-Fi or wired network shows up in the Online Play list by itself, with no code needed. An address works in place of a code as well: `192.168.1.20`, `my.host.name` or `203.0.113.7:24642`.

In the lobby everybody picks their own **Side** and **Role**. Two friends on one side play together against the computer or against the others. Empty spots are filled by the computer.

### When friends outside the house cannot connect

The game asks the host's router to open a port (UPnP). When that works the lobby says **Friends anywhere can join with this code**. When it does not, the lobby says **Works in this house** and names a port number. Then one of these is needed:

- Turn on UPnP in the router's settings and host again.
- Forward that UDP port (24642 unless the lobby says otherwise) to the host's computer in the router's settings.
- Let somebody else host. Only the host needs an open port.

Some internet providers put many homes behind one shared address (common on mobile and some fibre connections). A host on such a connection cannot be reached from outside whatever the router says. Hosting from a different connection is the fix.

Allow the game through the firewall if the Mac or Windows asks the first time you host.

### How an online game plays

- The host's computer runs the game. Your own skater answers your stick at once on your screen; everything else is shown a moment behind the host, and passes, shots and checks happen on the host's clock. A connection under about 80 ms feels close to playing on the couch. The lobby shows everybody's ping.
- The host's pause stops the game for everybody. Anybody else's pause key opens a small menu with **Leave Game** and does not stop play.
- Anybody may skip the opening shot or a goal replay.
- If a player leaves or loses their connection, the computer takes over their skater and the game goes on. If the host leaves, the game ends for everybody.
- Nobody can join a game that is under way. They can join again in the lobby after the final horn: the host chooses **Rematch** or **Back to Lobby**.
- Everybody skates in their own Locker Room look. Online games do not count toward the Trophy Case or the records.

## Classic gamepad and solo keyboard controls

| Action | Gamepad | Keyboard |
|---|---|---|
| Skate and aim | Left stick or D-pad | WASD or arrows |
| Hustle | RT or RB | Shift |
| Stop | LT or B | Ctrl or C |
| Shoot | Hold X, then release | Hold Space, then release |
| Stickhandle or deke | Right stick left or right | J or L |
| Quick shot | Flick right stick up | I |
| Power shot | Pull right stick down, then flick up | Hold K, release and quickly tap I |
| Pass with puck or switch without it | A | E |
| Flip the puck | Y | F |
| Poke check without puck | X or flick right stick up | Space or I |
| New puck in Free Skate | Back | R |
| Pause or resume | Start | Esc or P |
| Skip goal replay | A | Enter |
| Toggle sound, fullscreen or help | — | M, Tab or H |

In solo play the white ring marks your skater. It turns mint when you have the puck. Hold the stick to the side opposite your natural shooting side for a softer backhand. Charge reaches full power in 0.6 seconds. Let the right stick settle in neutral to cancel a windup.

Aim a pass with your movement direction or release the stick for an automatic target. In solo play, control transfers to the intended receiver, then follows whichever teammate gains possession. A pass counts as completed when its intended target collects it. Shots include flips and misses. Possession measures time carrying the puck. A fast shot leaves a short gold trail.

## Skills & Controls

Select **Start Drill** to practice on the pond you picked. **R** or **Back** resets the current attempt. Pause with **Esc** or **Start** for **Change Drill** or **Field Guide**. The guide is also in the regular pause menu. Use left and right to turn pages.

| Drill | Goal |
|---|---|
| Edge Course | Skate through six numbered gates in order. Gold marks the next gate. Beat your best lap in the current session. |
| Stickhandling | Carry the puck through the gates while holding it out to either side or performing a move. |
| Give & Go | Pass to the winger and shoot the return. Try a bank pass, then tap shoot as the puck comes back. |
| Pick a Pocket | Shoot into the marked opening on the right. Each hit switches the target. On a keyboard, try holding J for the far pocket and releasing it for the near one. |
| Defend the Rush | Win the puck or block the incoming shot. The attacker alternates sides. |

### Roles and movement

Your **starting role** applies to the first skater you control at a faceoff or in a drill. In Local Play each person can change it in the lobby. When you switch skaters you inherit the new skater's abilities.

| Role | Strength |
|---|---|
| Two-Way | Balanced skating, shooting, passing and defending |
| Sniper | Faster windup, harder shots and better aim |
| Playmaker | Longer leads on passes and a wider catch radius |
| Speedster | Acceleration, top speed and turning |
| Dangler | Faster hands, quicker move recovery and better control under pressure |
| Grinder | Stronger contact, longer poke reach and quicker stops |

Push from a standstill for a fast start. Turn at speed to cross over. The outer arc around your skater shows remaining burst energy. Ease off hustle to recover. In **Vision**, skate sideways or backward while facing the puck. With possession, face the attacking end and shoot while retreating. Skate alongside the carrier in Vision to steer them toward a bank. Shield with your body between a defender and the puck. Lean into a nearby opponent as you stop for light shoulder contact.

### Advanced controls

**Classic** is the default. Choose **Skill Stick** in Skills & Controls to change every pad for this session. Both layouts use the left stick for skating and aiming and the right stick (RS) for stickhandling and shots. L3 and R3 mean clicking the left and right sticks. The keyboard bindings stay the same.

| Action | Classic | Skill Stick | WASD | Arrows |
|---|---|---|---|---|
| Vision | L3 | LT | Q | U |
| Hustle | RT or RB | L3 | Shift | Period |
| Brake or bump | LT or B | B | C | Slash |
| Protect / block | R3 | A / Y | G | O |
| Poke | X | RB | Space | N |
| Lift stick | LB + X | X | Z + Space | B + N |
| Pass | A | RT | E | M |
| Switch without puck | A | A | E | M |
| Saucer | LB + RB | RB | T | Y |
| Bank | LB + RT | LB + RB | Z + T | B + Y |
| Give-and-go | LB + A | LB + A | Z + E | B + M |
| Flip | Y | LB + RT | F | Comma |
| Shoot | X | X | Space | N |
| Move modifier | LB | LB | Z | B |

Tap the modifier alone for a shoulder fake. For the following moves, hold the modifier and add the listed input. Return the stick to neutral between moves. Slow down before a difficult move. Hard cuts or contact can knock the puck loose.

| With modifier held | Both gamepads | WASD | Arrows |
|---|---|---|---|
| Toe drag | RS down | K | 0 |
| Through the legs | RS left | J | 7 |
| Spin-o-rama | RS right | L | 9 |
| Loose-puck deke | RS up | I | 8 |
| One-hand tuck | Y | F | Comma |
| Skate kick | B | C | Slash |
| Fake shot | X | Space | N |

**Passing.** Hold to load power and release to pass. Lead a moving teammate by aiming at them. A saucer clears sticks and a bank uses the nearer side wall. On a give-and-go, skate into space while a CPU teammate sends the puck back. A human teammate decides when to return it. Hard catches can bobble. Tap pass or shoot within 0.65 seconds before receiving an intended pass to make a one-touch pass or one-timer.

**Shooting.** Tap shoot for a snap shot, hold briefly for a wrist shot, or wind up past three-quarter power for a slap shot. Hold the puck on the off side for a backhand. Speed, lateral drift, contact and body position affect accuracy. The readout shows release speed and projected clearance at the nearest opening before any bounce or deflection. In solo play the balance percentage shows how settled the skater was at release.

## The eight clubs

Each club plays its own way when the computer runs it. Its computer skaters also come from the club's own lineup, so the Frost really are faster and the Iron really do hit harder. If you pick a club, your computer teammates play its style.

| Club | Style | What to expect |
|---|---|---|
| Loons (Minneapolis) | All-round | Balanced in everything. Nothing to pick on. |
| Walleyes (Brainerd) | The cycle | Lots of passes, give-and-gos, and they wait for a good look. |
| Frost (Duluth) | The rush | Two speedsters. Fast up the ice and quick to shoot. |
| Pines (Bemidji) | The trap | They don't chase in your end. A second skater sits in front of their goal, then they counter. |
| Ravens (Saint Paul) | Forecheck | Two skaters come at the puck in your end. Move it early. |
| Foxes (Rochester) | Danglers | They carry it and try to beat you with their hands rather than pass. |
| Drifters (Moorhead) | Tic-tac-toe | Pass first, shoot second. Saucers and one-timers. |
| Iron (Hibbing) | Heavy | Shoulder checks, the most blocked shots, hard shots from distance. |

### How the computer plays

- **Shape.** One skater is always home in front of the goal. With the puck, two get open (net-front, wide or high slot, depending on where the puck is) and one trails as the safe pass back. Without it, the nearest skater goes at the carrier and the rest stay goal-side of an opponent each.
- **The puck.** A carrier shoots when the look is good enough for their club, passes when a checker is closing or a teammate has a better look, and otherwise carries around defenders. Passes go along the ice when the lane is open, over a stick as a saucer, or off the snowbank. A teammate with a look at the goal is told to shoot first touch.
- **Without the puck.** Checkers poke, lift a stick that is winding up, or lean in. Defenders need a moment to read a pass before they react. A skater in the shooting lane may drop to block, so a straight wind-up from distance often hits somebody. Pass across or shoot quickly.
- **The scoreboard.** Trailing in the last 45 seconds (or by two in the last 80), nobody stays back and two go at the puck. Leading in the last 40, a second skater stays home and the carrier heads for a corner. Not in sudden death, and not on Rookie.

| Difficulty | What changes |
|---|---|
| Rookie | Slow to read a pass, a stride or two out of position, flat passes only, wild shots, rarely block. |
| Pro | Sound positions, saucer and bank passes, some one-timers and blocks, plays the scoreboard. |
| All-Star | Reads passes quickly, points sticks into passing lanes, blocks often, dekes and one-times more. |

## Pond rules

- No goalies, offsides or icing. Aim low at the red strips above the two openings in each wooden box.
- A puck flipped over a snowbank stops the clock. A replacement appears near the exit point and the other team has first pickup rights for 2.5 seconds.
- A goal in a match triggers a celebration, slow-motion replay and a center-ice drop. An overtime goal ends the game after the replay.
- The pause menu can restart the current game or return to the main menu. Returning to the main menu ends a cup run.

## Arcade

Set **Rules** to **Arcade** when setting up a 4-on-4 game, a Nokomis Cup or a Local Play game. The choice is remembered. Pond Rules games are not changed by any of this, and Free Skate, the drills and the game behind the menu are always played by Pond Rules.

- **Faster.** Everyone skates a little quicker, shoots about a tenth harder and barely tires. A shot that leaves the stick at 67 mph or more trails fire.
- **Big hits.** Stop & Bump reaches further, and with a run at them it puts the other skater flat on the ice and frees the puck. They slide, get up after a second or so, and can't be flattened again for a moment after that. The computer's skaters finish their checks too.
- **Heat.** Each team has a meter under its side of the scoreboard. Shots, completed passes, steals, big hits and goals fill it, it creeps up while the puck is live, and being scored on fills a third of it at once.
- **Specials.** With a full meter, press **LT + RT** together on a pad, **X** on the keyboard or **6** for the arrow-keys player. What happens depends on the role of the skater you are controlling, and the scoreboard names it when it is ready. On a team with no people the computer picks its moment. On a team with people, only people use it.
- **Long shots.** A goal shot from your own half counts double.
- A goal sets off fireworks over the net.

| Role | Special | What it does |
| --- | --- | --- |
| Two-Way | Cold Snap | Freezes every opponent within about 25 feet in a block of ice for a couple of seconds |
| Sniper | Cannon | The next shot within seven seconds leaves at half again full power, dead straight, and flattens anyone on the other team in its way |
| Playmaker | Rally | The whole team skates quicker and picks pucks up from further away for six seconds |
| Speedster | Jets | Four seconds flat out, bowling over anyone in the way |
| Dangler | Ghost | Five seconds when they can't be checked, stripped or knocked down |
| Grinder | Avalanche | A shockwave that throws everyone close on the other team onto the ice |

The numbers are constants at the top of `src/game/arcade.gd`: how fast the meter fills (`HEAT`, `TRICKLE`), how hard a check has to be (`FLATTEN`, `RUN_UP`), and the reach and length of each special.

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

**Career, clubs and trophies**: the season's length, the number of playoff places and the tour of the ponds are constants at the top of `src/game/career.gd`. The Team Builder's colours, name ideas and towns are lists in `src/game/custom_club.gd`. Each trophy is one line in `src/game/trophies.gd`: the record it watches, how high that has to get, and the choice it unlocks. To add a prize, add the choice to the end of its list in `src/skater/skater_look.gd` (or a design to `Team.KITS`), then add a trophy that names it.

**Ponds**: `src/rink/pond.gd` has each pond's sky, sun or moon, floodlights, fog, snowfall, ice colour and sounds as plain values, with the stock ones at the top of the file. What stands on the bank is in `src/rink/scenery.gd`, one `_dress_...()` function per pond, built from the props in `src/rink/landmarks.gd`. To add a pond, add it to `Pond.Id` and `COUNT`, give it values in `Pond.named()`, write its `_dress_...()` function and add it to the list in `Scenery.show_pond()`. The camera in a game sees only the far bank, out to about 30 metres behind the boards and 5 metres up, so put what matters there. Anything further back shows in the opening shot, replays and the Locker Room. At night, set `light_specular` to 0 on any light that faces the camera, or the ice mirrors it as a white blob.

**Club styles**: `src/ai/team_style.gd` has one line of seven dials (0 to 1) and a four-skater lineup per club: forecheck, passing, shooting, tempo, physical, flair and caution. Each dial is described at the top of the file. After a change, play the clubs against each other with the `--sim` command under Testing tools to see what it did.

## The skater model

The skater is modelled in Blender and lives in `art/blender/skater.blend`. The game loads the exported copy, `art/models/skater.glb`.

It is built the way N64-era characters were: separate rigid parts instead of one skinned mesh with a skeleton. There is no animation in the Blender file. The game poses the parts itself every frame, in `src/skater/skater_visual.gd`, from what the skater is doing: stride, lean, crouch, reach for the puck.

The file contains 28 objects.

- **15 moving parts** include `torso`, `head`, `thigh_L/R`, `shin_L/R`, `skate_L/R`, `upper_arm_L/R`, `forearm_L/R`, `glove_L/R` and `stick`.
- **13 pieces of gear** that ride on the head or torso. The game shows the ones a skater has chosen and hides the rest: `hat_toque`, `hat_beanie`, `hat_helmet`, `hat_cap`, `hat_trapper`, `hat_band`, `hair_top`, `hair_short`, `hair_flow`, `beard`, `mustache`, `shades`, `hood`.

The blade and shaft share a single mesh with a 53° lie. The stick pivots at the heel and mirrors for a left shot. Each glove turns independently of its cuff. The top hand holds the knob in the palm with the shaft passing between the thumb and index finger. The lower hand slides along the shaft and can let go during a sprint or tuck. If you move the finger pads or change the shaft length, update the grip points in `skater_visual.gd` too.

**To change how the skater looks**, open `skater.blend` in Blender, edit, save, then export:

```
blender --background art/blender/skater.blend --python art/blender/export_skater.py
```

Three things must stay as they are for the game to pick the model up:

- **Object names**, as listed above.
- **Each part's origin**, which sits on the joint it pivots at, and its length. They are listed at the top of `art/blender/build_skater.py`. Gear shares the origin of the part it is worn on.
- **Material names.** The game recolours a material by its name, and gives every skater their own copy. The club sets `jersey`, `yoke`, `band`, `hem`, `armband`, `cuff`, `collar` (the pieces of the jersey a stripe design can pick out), `sock`, `sock_stripe` and `pants_stripe`. The skater's look sets `skin`, `hair`, `toque`, `hat_trim`, `hood`, `glove`, `glove_trim`, `shaft`, `shaft_accent`, `blade`, `tape`, `grip`, `skate`, `holder` and `lace`. The rest (`pants`, `palm`, `eye`, `dark`, `lens`, `steel`) are used as they appear in Blender.

**To add a choice to the locker room**, edit `src/skater/skater_look.gd`. A new colour for something is one more entry in its list of names and its list of colours. A new piece of gear is a new object in the model, plus its name in `HEAD_GEAR` or `BODY_GEAR` and a line in `worn()` saying when it is on. Jersey designs are in `src/game/team.gd` (`KITS`, `KIT_TRIM` and which club wears which in `CLUB_KITS`).

`build_skater.py` is the script that generated the model. Running it rebuilds `skater.blend` from scratch and **overwrites any hand edits**, so use it only to start over. It bakes soft shading into the `Shading` vertex colours of each part. Keep that colour attribute active when editing in Blender so the exporter preserves the shading when the game applies club and locker colours.

## Project layout

```
scenes/          main.tscn (the game), skater.tscn, puck.tscn
src/game/        match.gd, team.gd, championship.gd, goal_replay.gd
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
                 landmarks.gd (cabins, fish houses, the lift bridge, Paul and Babe and the other props)
                 kit.gd (small helpers for building props out of boxes and cylinders)
src/camera/      broadcast_camera.gd
src/ui/          hud.gd (scoreboard and banners), field_guide.gd
                 clubhouse.gd (menus, bracket, standings, Team Builder and Trophy Case pages)
src/audio/       pond_audio.gd (music, ambience and effects)
src/net/         net_session.gd (hosting, joining, the lobby, snapshots, events and guessing ahead)
                 net_state.gd (packing skaters and the puck into a snapshot and posing them from one)
                 net_pad.gd (a remote player's controls, as the host hears them)
                 join_code.gd (an address as eight letters and digits)
src/dev/         demo_pilot.gd, shot_recorder.gd, regression.gd, local_regression.gd, skills_regression.gd,
                 ai_regression.gd, locker_regression.gd, pond_regression.gd, arcade_regression.gd,
                 career_regression.gd, audio_regression.gd, animation_regression.gd, menu_ux_regression.gd,
                 online_regression.gd, online_film.gd
packaging/       the READ ME FIRST notes that go to friends with the Mac and Windows builds
shaders/         ice, skate marks, shadows under the blades, rings on the ice, arcade rings,
                 lit windows on the skyline, the northern lights
art/blender/     skater.blend and the scripts that build and export it
art/models/      skater.glb (what the game loads)
audio/           outdoor CC0 hockey Foley WAVs (CREDITS.md), organ/UI cues and build_audio.py
```

The rink, goals, spectators and everything on the banks of the six ponds are built in Godot. Outdoor hockey Foley, ice, wood-box, snowbank, skate, wind, crowd and horn effects are curated CC0 recordings documented in `audio/CREDITS.md`; `organ.wav`, `tick.wav` and `power.wav` come from `audio/build_audio.py`. The loop settings live in the WAV import files, and Settings volume sliders (`ON-ICE SFX`, `LAKE AMBIENCE`, `CLUBHOUSE MUSIC`) and gamepad layout save alongside locker settings.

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
godot --headless --fixed-fps 60 --path . --script src/dev/menu_ux_regression.gd --quit-after 3000
```

The online suite is different: it runs in real time, so leave `--fixed-fps` off. It hosts a game and starts more copies of itself as guests on this machine, then checks the lobby, the puck drop, remote controls, a player leaving, a late joiner being turned away, a goal and its replay, the host's pause, the final horn, a rematch, the host leaving, and a second game over a simulated slow and lossy connection. It takes about two minutes and ends with `ONLINE failures=0`.

```
godot --headless --path . --script src/dev/online_regression.gd
```

The suites, the demo and the simulator always use the stock looks and start on Lake Nokomis, so they never read or change your saved locker.

Other useful commands follow.

```
# Computer plays computer for 180 seconds as fast as the machine allows, then prints
# every goal, the final score, and counts of shots, passes and steals, with a line
# per team that adds saucers, one-timers, dekes, blocks and checks.
godot --headless --fixed-fps 60 --path . -- --sim=180

# Pick the clubs by their order in the table above (0 Loons to 7 Iron) and the skill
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

# Start on a pond without changing the saved one: 0 Nokomis, 1 Isles, 2 Gull,
# 3 Bemidji, 4 Duluth, 5 Gunflint. Works with --game, --demo and --sim too.
godot --path . -- --game --pond=4
```

To try online play with two windows on one machine, host in one and join in the other. `--host` and `--join=` skip the menus, and the `--net-` options make the connection worse on purpose: milliseconds of delay each way, milliseconds of random extra delay, and the share of packets thrown away.

```
godot --path . -- --host --no-upnp
godot --path . -- --join=127.0.0.1 --net-lag=60 --net-jitter=15 --net-loss=0.02
```

`--no-upnp` leaves the router alone, and `--no-predict` shows a guest their own skater as the host sees it, for comparing.

Add `--shots=/some/folder` to any windowed run to save a screenshot every second, and `--closeup` with `--demo` to put the camera beside the skater for a look at the model.
