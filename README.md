# Scalebound Isles

Raise glowing low-poly dragons on a walled farm, breed new ones, then fly top-down over sky islands and sneak loot out of rival camps.

**Play:** https://subtoferalsloth11.github.io/scalebound-isles/ (best on a phone held upright; mouse and keyboard work too)

## Controls
- **Farm:** drag to look around, pinch or scroll to zoom, tap anything.
- **Care:** drag food to the mouth, rub to scratch, drag the sponge, flick the ball.
- **Flying:** left thumb steers. Tap loot to grab it, flick to dive, hold and drag to paint a line of breath. Keyboard: WASD, Space, 1-3.

## Development
Godot 4.7 (Compatibility renderer).
- `modelz build tools/models/dragons.py` and `tools/models/props.py` rebuild the models
- `python3 tools/icons.py` rebuilds the icons; `tools/sfx/build.sh` rebuilds the sounds in SoundCraft
- `godot --path . res://tests/shoot_portraits.tscn` rebuilds the portraits
- `godot --path . res://tests/play.tscn -- run=start|farm|trip|defend` plays the game and checks it
- `tools/build_web.sh --deploy` exports and publishes to GitHub Pages
