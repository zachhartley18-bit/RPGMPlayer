# RPGM Player (RPG Maker MV/MZ)

## Build (from Windows)
1. Create a GitHub repo and push this whole folder, including the hidden `.github` folder.
2. Actions tab > "Build unsigned IPA" > download the `RPGMPlayer-ipa` artifact.
3. Unzip it and install the IPA with TrollStore, or sign it with Feather.

## Use
- Import menu: game zip, game folder (open it, then tap Open) or a `.js` add-on.
- You can also paste a folder or zip into `Games` in the Files app.
- Add-ons: toggle on before starting a game. They load after the game's own plugins,
  apply to every game, and use default parameters. `examples/FastWalk.js` is a test one.

## Not handled
- Plugins needing Node/NW.js (`require('fs')`).
- XP, VX, VX Ace, 2000/2003 games.
