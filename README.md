# Malacor's Merry Devilsaur Tracker

<img src="Media/HolidayOrc.png" width="128" alt="A happy orc in a Santa hat, with a dreidel and a candy cane">

A World of Warcraft: Forever addon (Interface 16001). When a living Devilsaur comes into range in Un'Goro Crater, a happy orc pops up and a goblin says hello.

It spots Devilsaurs, Ironhide Devilsaurs, Tyrant Devilsaurs and King Mosh, and only runs in Un'Goro.

## Install

1. Download `MalacorsMerryDevilsaurTracker-<version>.zip` from [Releases](../../releases).
2. Unzip it into `World of Warcraft\_forever_\Interface\AddOns`, so you have `AddOns\MalacorsMerryDevilsaurTracker\MalacorsMerryDevilsaurTracker.toc`.
3. Restart the game.

Keep enemy nameplates on. The addon needs them to notice Devilsaurs on its own.

## Your own Devilsaur key

Right-click the minimap button to open Options, click the key button, then press the key you want. That key targets the closest Devilsaur and stars it, in or out of combat, anywhere in Un'Goro. It's a normal key binding, so you can also set it under Options > Keybindings in the game menu.

## TAB (off by default)

TAB can do this too, but it's experimental and doesn't work reliably yet, so it's off unless you turn it on in Options or with `/merry tab`.

When it's on, with a Devilsaur around, the first TAB press targets the closest one and marks it with a star. Then TAB goes back to whatever you have it bound to, until a new Devilsaur appears or a minute has passed. Your saved key bindings are never changed.

In combat this works for one press, if the Devilsaur was spotted before the fight started and TAB has its default binding.

## Commands

Everything here is also in Options.

| Command | What it does |
|---|---|
| `/merry` | Status and help |
| `/merry options` | Open Options, like right-clicking the minimap button |
| `/merry test` | Show the alert (`/merry test mosh` for King Mosh) |
| `/merry sounds` | Listen to the goblin lines; add a number to pick one |
| `/merry move` | Move the orc, and again to lock it |
| `/merry mute` | Turn the sound on or off |
| `/merry tab` | Turn TAB targeting on or off (starts off) |
| `/merry debug` | Details for a bug report |

## License

[GNU General Public License v3](LICENSE). The bundled libraries in `Libs` keep their own terms; see `Libs/NOTICE.txt`.
