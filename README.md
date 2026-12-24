# Malacor's Merry Devilsaur Tracker

<img src="Media/HappyOrc.png" width="128" alt="A happy orc">

A World of Warcraft: Forever addon (Interface 16001). When a living Devilsaur comes into range in Un'Goro Crater, a happy orc pops up and a goblin says hello.

It spots Devilsaurs, Ironhide Devilsaurs, Tyrant Devilsaurs and King Mosh, and only runs in Un'Goro.

## Install

1. Download `MalacorsMerryDevilsaurTracker-<version>.zip` from [Releases](../../releases).
2. Unzip it into `World of Warcraft\_forever_\Interface\AddOns`, so you have `AddOns\MalacorsMerryDevilsaurTracker\MalacorsMerryDevilsaurTracker.toc`.
3. Restart the game.

Keep enemy nameplates on. The addon needs them to notice Devilsaurs on its own.

## TAB

With a Devilsaur around, the first TAB press targets the closest one and marks it with a star. Then TAB goes back to whatever you have it bound to, until a new Devilsaur appears or a minute has passed. Your saved key bindings are never changed.

In combat this works for one press, if the Devilsaur was spotted before the fight started and TAB has its default binding.

## Commands

| Command | What it does |
|---|---|
| `/merry` | Status and help |
| `/merry test` | Show the alert (`/merry test mosh` for King Mosh) |
| `/merry sounds` | Listen to the goblin lines; add a number to pick one |
| `/merry move` | Move the orc, and again to lock it |
| `/merry mute` | Turn the sound on or off |
| `/merry tab` | Turn TAB targeting on or off |
| `/merry debug` | Details for a bug report |
