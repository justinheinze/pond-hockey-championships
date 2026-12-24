# Steamworks Setup Guide

Warming House Hockey integrates Steamworks via **GodotSteam 4.24 GDExtension** (`addons/godotsteam/`, MIT-licensed, Steamworks SDK 1.65) using standard official Godot 4.8 binaries.

## Packaging: Steam vs. Standalone builds

`Package.command` builds both Mac and Windows packages from the same codebase:

- **Steam builds** (`./Package.command`): exports `macOS` and `Windows` presets with GodotSteam + Steamworks binaries bundled. Launching through Steam unlocks **Online Play**, **Invite Friends**, **Rich Presence**, **Achievements**, and **Cloud Saves**.
- **Standalone zips** (`./Package.command --standalone`): exports `macOS Standalone` and `Windows Standalone` presets with the `standalone` feature tag and **no Steam binaries**. Solo modes, **Local Play**, and **LAN Play** all work; **Online Play** appears grayed out as **STEAM ONLY**.

## Local testing (before registering an App ID)

1. Install and sign in to the Steam desktop client.
2. Create a local `steam_appid.txt` file in the project root containing `480` (Valve's free Spacewar test App ID; ignored by `.gitignore` and excluded by `export_presets.cfg`).
3. Run the game from Godot or `./Play.command`.
   - `SteamBridge` automatically connects to Steam, initializes **Steam Datagram Relay (SDR)**, and uses Steam Lobbies + `SteamMultiplayerPeer` for Online Play.
   - Pass `--no-steam` to test the offline / ENet LAN fallback even while Steam is running.
   - Pass `--steam-app-id=<id>` to override the App ID on the command line.

## Moving to your real Steam App ID

Once you have a registered Steam Direct App ID:

1. Update `SteamBridge.DEFAULT_APP_ID` in `src/net/steam_bridge.gd` from `480` to your real App ID.
2. Delete any local `steam_appid.txt` (do not ship `steam_appid.txt` in Steam depots—Steam sets `SteamAppId` automatically on launch).

## Steamworks Partner Portal Checklist

### 1. Steam Datagram Relay (SDR) & Networking
- Under **App Admin → Networking**, confirm Steam Networking Sockets / SDR is enabled (enabled by default for P2P apps).
- No dedicated servers, public IPs, or router port forwarding are needed—all online matches route through `SteamMultiplayerPeer` over Valve's encrypted UDP relay backbone.

### 2. Steam Remote Play Together
- Under **App Admin → Application → Steam Remote Play**, enable **Remote Play Together**.
- Works automatically with the existing **Local Play** mode (2–4 players on one screen).

### 3. Steam Cloud Saves (Auto-Cloud)
All progress (skater looks, custom clubs, career, settings, and trophy records) lives in a single plain-text file: `locker.cfg`.

Configure Auto-Cloud root overrides for `locker.cfg`:

| OS | Root | Subdirectory | Pattern |
| :--- | :--- | :--- | :--- |
| **Windows** | `WinAppDataRoaming` | `Godot/app_userdata/Warming House Hockey` | `locker.cfg` |
| **macOS** | `MacAppSupport` | `Godot/app_userdata/Warming House Hockey` | `locker.cfg` |
| **Linux / SteamOS** | `LinuxXdgDataHome` | `godot/app_userdata/Warming House Hockey` | `locker.cfg` |

### 4. Steam Achievements (14 trophies)
Each trophy in `src/game/trophies.gd` maps 1-to-1 to a Steam Achievement API name and syncs automatically on startup and after every eligible match:

| API Name | Display Title | Requirement |
| :--- | :--- | :--- |
| `ACH_FIRST_WIN` | First Win | Win a game |
| `ACH_REGULAR` | Regular | Win 10 games |
| `ACH_FIFTY_GOALS` | Fifty Goals | Score 50 goals |
| `ACH_SHUTOUT` | Shutout | Win without letting one in |
| `ACH_SUDDEN_DEATH` | Sudden Death | Win a game in overtime |
| `ACH_POND_HOPPER` | Pond Hopper | Win on all six ponds |
| `ACH_CUP_WINNER` | Cup Winner | Win the Warming House Cup |
| `ACH_GIANT_KILLER` | Giant Killer | Beat an All-Star team |
| `ACH_BRUISER` | Bruiser | Land 25 big hits in Arcade |
| `ACH_LONG_RANGE` | Long Range | Score 5 long-shot doubles in Arcade |
| `ACH_SHOWTIME` | Showtime | Use 10 specials in Arcade |
| `ACH_PARK_CHAMPS` | Park Champs | Win the Park League final |
| `ACH_CITY_CHAMPS` | City Champs | Win the City League final |
| `ACH_STATE_CHAMPS` | State Champs | Win the State League final |

### 5. Steam Rich Presence
`SteamBridge` sets the `status` key directly (e.g. `"Online Lobby (2/4) — Lake Nokomis"`, `"Online 4-on-4 — Lake Nokomis"`, `"Career (City League) — Gull Lake"`) along with `steam_player_group`, `steam_player_group_size`, and `connect` (`+connect_lobby <id>`) so friends see a live **Join Game** button while your lobby is open.
