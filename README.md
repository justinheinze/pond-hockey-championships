# Warming House Hockey

Arcade 4-on-4 hockey on six frozen Minnesota lakes, from a Minneapolis park to the Gunflint Trail. No goalies, no offsides, no icing: wooden boxes for goals, snowbanks for boards and a crowd in toques along the shore. Play solo, share a screen with up to three friends, or play online with each of you on your own computer.

Free for Mac and Windows. No account and no sign-in.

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

The Windows version is new and has not been tested on a real Windows PC yet. If it does not start or something looks wrong, please [open an issue](https://github.com/justinheinze/warming-house-hockey/issues).

### Linux, or running from source

There is no Linux download, but the game runs from this repository in Godot 4.8. See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#run-from-source).

### Updating

Download the new zip and replace the old copy. Your skater, career, clubs and trophies are kept in a separate folder and carry over.

Versions before 0.16 went by a different name. If you have one, delete the old app after you install this one: your save is carried over the first time the new one starts.

## What is in the game

- **4-on-4 Game.** Pick two of the eight clubs, a pond and Rookie, Pro or All-Star, and drop the puck.
- **Warming House Cup.** An eight-team knockout that travels across the lakes.
- **Career.** Seven-game seasons and playoffs, with promotion from the Park League to the City League to the State League, and relegation if it goes badly.
- **Local Play.** Two to four people on one screen, on any mix of gamepads and keyboards, against each other or together against the computer.
- **Online Play.** Two to four people, each on their own computer. Mac and Windows play together.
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

No accounts, no port forwarding and no router setup. One person hosts and gets a short room code, and friends type it in to join.

- **To host:** choose **Play**, **Online Play**, **Host a Game**. The lobby shows a 6-character room code such as `K7M-4NP` and the word **ONLINE**. Read the code out, or select **Copy Code** and paste it into a message. When your friends appear in the lobby, select **Drop the Puck**.
- **To join:** choose **Play**, **Online Play**, **Join with a Code**, type or paste the code and select **Connect**.

Everybody needs the same version of the game. Mac and Windows play together. If macOS or Windows asks whether the game may use the network the first time you play online, allow it.

### How it connects

A small room service, run for this game on Cloudflare, hands out the room codes and introduces everybody's computers to each other. Nobody opens a port on their router.

- **Direct when it can.** The host and each friend connect straight to each other, so there is no extra lag. That friend's lobby shows **DIRECT**.
- **Relay when it can't.** Some connections block a direct link: many mobile hotspots, and some apartment, campus and office networks. A friend on one of those is moved onto the room service's relay after a couple of seconds and plays in the same game. Their lobby shows **RELAY**.
- **Same network.** A game hosted on your own Wi-Fi or wired network shows up in the Online Play list by itself, with no code. If the room service cannot be reached, the host's lobby says **LOCAL ONLY** and this still works.

The room service has no accounts. While a room is open it sees the players' internet addresses, which is how it introduces them, and it carries the game traffic of anyone on the relay. It keeps nothing once the room closes, and a room closes itself after four hours. To find the direct link, the game also asks public address-lookup (STUN) servers run by Cloudflare and Google what your internet address is. The room service's source is in [server/](server/), with steps for running your own.

There is more in the manual under [Online Play](docs/MANUAL.md#online-play).

## More

- [The manual](docs/MANUAL.md): every mode, control, club, pond and trophy.
- [Working on the game](docs/DEVELOPMENT.md): running from source, tuning, the skater model, the test suites and building the downloads.
- Found a bug or have an idea? [Open an issue](https://github.com/justinheinze/warming-house-hockey/issues).

## License

Warming House Hockey is an independent game. Its clubs, cup and leagues are made up, and it is not affiliated with or endorsed by any real tournament, league or team.

The game and its source are under the [MIT License](LICENSE). The outdoor hockey sounds are public-domain (CC0) field recordings, and the announcers' voices are synthesized with ElevenLabs; both are credited in [audio/CREDITS.md](audio/CREDITS.md). The [head and neck mesh](art/blender/HEAD-CREDITS.md) is adapted from MakeHuman assets released under CC0. The interface uses [Archivo](art/fonts/archivo/OFL.txt) and the jerseys use [Barlow Condensed](art/fonts/OFL.txt), both under the SIL Open Font License. Made with [Godot 4.8](https://godotengine.org/), which is also MIT licensed.
