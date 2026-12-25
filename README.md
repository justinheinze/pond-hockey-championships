# Warming House Hockey

Arcade 4-on-4 hockey on six frozen Minnesota lakes, from a Minneapolis park to the Gunflint Trail. No goalies, no offsides, no icing: wooden boxes for goals, snowbanks for boards and a crowd in toques along the shore. Play solo, share a screen with up to three friends, play over your local network, or play online over Steam.

Standalone Mac, Windows and Linux downloads include the full solo game, **Local Play**, and **LAN Play** with no account or sign-in. Internet **Online Play** (Steam Lobbies, friend invites, and Valve's SDR relay) is part of the **Steam** version.

**[Download the latest version](https://github.com/justinheinze/warming-house-hockey/releases/latest)**

![A game on Lake Nokomis: the Loons and the Gales chase the puck in front of the warming house](docs/images/gameplay.jpg)

## Download and install

Get the zip for your computer from the **[latest release](https://github.com/justinheinze/warming-house-hockey/releases/latest)**, under **Assets**. Each zip has a short **READ ME FIRST** note with these same steps.

### Mac

1. Download the file ending in **`-Mac.zip`** and double-click it to unzip it. Safari may do that for you.
2. Drag **Warming House Hockey** to Applications, or anywhere you like.
3. Double-click it. The first time, macOS says it was downloaded from the internet and asks whether you are sure. Click **Open**.

The app is signed and notarized by Apple, so there is nothing to change in System Settings. It needs macOS 13 or newer on an Apple silicon Mac, or macOS 11 or newer on an Intel Mac.

### Windows

1. Download the file ending in **`-Windows.zip`**.
2. Right-click the zip and choose **Extract All**. Do not run the game from inside the zip.
3. Double-click **Warming House Hockey**. The first time, Windows shows a blue "Windows protected your PC" box, because the program is not signed. Click **More info**, then **Run anyway**.

It needs 64-bit Windows 10 or 11 and a graphics card from roughly the last eight years with up-to-date drivers.

If it does not start or something looks wrong, please [open an issue](https://github.com/justinheinze/warming-house-hockey/issues).

### Linux and Steam Deck

1. Download the file ending in **`-Linux.tar.gz`** and unpack it: `tar -xzf Warming-House-Hockey-*-Linux.tar.gz`.
2. Run **`WarmingHouseHockey.x86_64`** from the unpacked folder (on a Steam Deck, add it as a Non-Steam Game from Desktop Mode).

It needs 64-bit Linux with a Vulkan driver (Mesa or NVIDIA). To run from source in Godot 4.8 instead, see [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#run-from-source).

### Updating

Download the new zip and replace the old copy. Your skater, career, clubs and trophies are kept in a separate folder and carry over.

Versions before 0.16 went by a different name. If you have one, delete the old app after you install this one: your save is carried over the first time the new one starts.

## What is in the game

- **4-on-4 Game.** Pick two of the eight clubs, a pond and Rookie, Pro or All-Star, and drop the puck.
- **Warming House Cup.** An eight-team knockout that travels across the lakes.
- **Career.** Seven-game seasons and playoffs, with promotion from the Park League to the City League to the State League, and relegation if it goes badly.
- **Local Play.** Two to four people on one screen, on any mix of gamepads and keyboards, against each other or together against the computer.
- **LAN Play.** Two to four people on the same Wi-Fi or wired network (or by IP address), available in both standalone and Steam builds.
- **Online Play (Steam).** Two to four people over the internet via Steam Lobbies, friend invites, open game browser, join-in-progress, 6-character room codes, and Valve's Steam Datagram Relay (SDR). Mac, Windows and Linux play together.
- **Practice.** Free Skate, five skill drills, and a Field Guide to every control.
- **Locker Room, Team Builder and Trophy Case.** Dress your skater, make up to four clubs of your own, and win fourteen trophies that unlock gear.
- **Pond Rules or Arcade.** Arcade adds big hits, a heat meter, fire trails and a special move for each of the six skater roles.
- **A broadcast booth.** Dave and Gordy call the game: an introduction for the mode, the pond and the clubs, goal calls, the last minute, overtime and a recap, with what they say shown on screen. They have their own volume slider in Settings.

Eight clubs each play their own way when the computer runs them: the Gales rush, the Pines trap, the Iron hit.

![The six ponds: Lake Nokomis, Lake of the Isles, Gull Lake, Lake Bemidji, Duluth Harbor and Gunflint Lake](docs/images/six-ponds.jpg)

The hockey is the same on every pond. The place, the light, the weather and what you hear are not.

## How to play

Use a keyboard, a mouse or any gamepad. Menus work with all three. These are the basics:

| Action | Gamepad | Keyboard |
|---|---|---|
| Skate and aim | Left stick or D-pad | WASD or arrows |
| Hustle | RT or RB | Shift |
| Stop | LT or B | Ctrl or C |
| Shoot | Hold X, then release | Hold Space, then release |
| Pass, or switch skater without the puck | A | E |
| Deke | Right stick left or right | J or L |
| Poke check without the puck | X | Space |
| Flip the puck | Y | F |
| Pause | Start | Esc or P |
| Help | | H |

Choose **Settings → Camera → Always Up** to attack toward the top of the screen on either team. Shared screens follow Player 1. Broadcast keeps Home attacking right and End Ice keeps Home attacking up. Aim low at the red strips above the two openings in each wooden box. The white ring marks your skater and turns mint when you have the puck.

Everything else is in the game under **Practice**, **Field Guide**, and in [the manual](docs/MANUAL.md): saucer and bank passes, give-and-gos, one-timers, slap shots, dekes, the six skater roles, the Skill Stick gamepad layout, two players on one keyboard, and the Arcade specials.

## Play online with friends

- **Steam version (Online Play):** Full internet multiplayer over **Steam Lobbies** and Valve's **Steam Datagram Relay (SDR)** — no port forwarding, IP privacy, Steam **Invite Friends** / **Join Game**, and 6-character room codes (`K7M-4NP`). Choose **Play**, **Online Play**, **Host a Game** (or **Join with a Code**).
- **Standalone Mac, Windows & Linux downloads (Local & LAN):** Full solo game, **Local Play** (2–4 players on one screen), and **LAN Play** (same Wi-Fi/wired network auto-discovery or direct IP). **Online Play** is shown as **STEAM ONLY** in standalone builds.

Everybody needs the same version of the game. Mac, Windows and Linux play together. See [docs/STEAM.md](docs/STEAM.md) for Steamworks setup, achievements, cloud saves, and building standalone vs. Steam packages.

There is more in the manual under [Online Play](docs/MANUAL.md#online-play).

## More

- [The manual](docs/MANUAL.md): every mode, control, club, pond and trophy.
- [Steamworks setup](docs/STEAM.md): Steam testing, achievements, cloud saves, and Steam vs. standalone builds.
- [Working on the game](docs/DEVELOPMENT.md): running from source, tuning, the skater model, the test suites and building the downloads.
- Found a bug or have an idea? [Open an issue](https://github.com/justinheinze/warming-house-hockey/issues).

## License

Warming House Hockey is an independent game. Its clubs, cup and leagues are made up, and it is not affiliated with or endorsed by any real tournament, league or team.

The game and its source are under the [MIT License](LICENSE). The outdoor hockey sounds are public-domain (CC0) field recordings, and the announcers' voices are synthesized with ElevenLabs; both are credited in [audio/CREDITS.md](audio/CREDITS.md). The [head and neck mesh](art/blender/HEAD-CREDITS.md) is adapted from MakeHuman assets released under CC0. The interface uses [Archivo](art/fonts/archivo/OFL.txt) and the jerseys use [Barlow Condensed](art/fonts/OFL.txt), both under the SIL Open Font License. Made with [Godot 4.8](https://godotengine.org/) and [GodotSteam](addons/godotsteam/license.md), both MIT licensed.
