class_name Handheld
extends RefCounted
## Tells a Steam Deck from a desk. A Deck has a pad built in and no keys, a
## small 1280 x 800 screen and, on the OLED one, 90 refreshes a second, so a
## few things start out differently there (see Match._ready): the menus show
## pad buttons before anything is pressed, Steam's keyboard comes up for a row
## that is typed in, and a new save aims for the screen's own rate.

## Stands in for the real answer in the tests and with --deck: -1 asks.
static var forced := -1


## True on a Steam Deck. Steam says so in the environment of every game it
## launches there, and again through Steamworks once that is up.
static func deck(steam: SteamBridge = null) -> bool:
	if forced >= 0:
		return forced == 1
	if OS.get_environment("SteamDeck") == "1":
		return true
	return steam != null and steam.on_deck()


## What a save nobody has played on starts with on a handheld. Auto holds an
## even share of the refresh rate at or under 75, which on a 90 Hz Deck is 45
## frames a second; asking for the screen's rate gets 90 where the Deck keeps
## up and the same even step down where it does not. The HUD goes a size up
## because seven inches is a small screen to read a caption on.
static func settle(locker: Locker) -> void:
	locker.frame_rate = RenderScale.SCREEN
	locker.large_hud = true
