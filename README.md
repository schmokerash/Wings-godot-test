# Wings over Brasil: Godot test (Nova York)

A single test level that rebuilds the HD edition's **New York** flight in **Godot 4.8**, to compare
with the three.js version in `asas-de-pedal-hd`. Same map, same flight loop, same landmarks, same
cadence-to-altitude flight model, rings and scoring.

## What's in the level

- **Terrain and water** from the HD game's own map data (the signed-distance coastline, 12.6 × 15.1 km),
  with paving and park textures and a reflective harbour
- **The 31 km flight loop**: from the harbour past Liberty and Ellis Island, Castle Clinton, under the
  Brooklyn, Manhattan, Williamsburg and Queensboro bridges, across by Central Park and back down the Hudson
- **Landmarks** (the HD Meshy models at their real positions and sizes): Statue of Liberty, Ellis Island,
  Castle Clinton, Woolworth Building, the three East River bridges and Queensboro, plus the liner at the piers
- **The streets**: 3,400 detailed buildings (Manhattan towers and Art Deco setbacks, Brooklyn and Jersey
  brick rows, waterfront warehouses), 16,000 distant blocks, 70 finger piers, trees and park trees, using
  the HD street generator with the same random seed
- **Flight**: cadence sets altitude above the loop (low cadence = bottom of the sky, high = top), golden
  rings ask for a cadence, perfect / combo scoring, warm-up and cool-down, splash-down landing and results
- **Sky, fog, sun shadows, glow**, soft clouds; **Graphics: HD or Fast** in the menu
- **Music**: Nova York Rag, Speakeasy on Second Avenue, Skyline Stomp
- **FPS counter** bottom right (press F to hide on desktop) for comparing with the HD build

## Cadence sensor

On Android the `CadenceBLE` plugin (`android/plugin`, Java) scans for Bluetooth LE sensors, connects to
the Cycling Speed and Cadence service and sends the cadence to the game, parsed the same way as the HD
game's `onCSC()`. It asks for Bluetooth permission the first time you tap **Find sensor**, remembers the
sensor, and reconnects to it automatically on the next launch.

On desktop (or without a sensor) use **↑ / ↓** (or W / S), or the on-screen **− / +** buttons.

## Getting the APK

Every push runs `.github/workflows/build-apk.yml`. It downloads Godot 4.8 and its export templates,
builds the BLE plugin against the template's `godot-lib`, and exports a debug APK. Open the finished run
in the Actions tab and download **wings-godot-ny-debug-apk**.

The app ID is `com.pedalpower.wingsgodotny`, so it installs alongside both Asas de Pedal apps.
`debug.keystore` signs every build with the same key so updates install over the old one.

## Opening in the editor

Open the folder in Godot 4.8 and press Play. The first import takes a minute (models and textures).

## How the level data is made

The levels are baked from the HD repo so the phone doesn't generate a city at startup:

```
python3 tools/bake_city.py all ../asas-de-pedal-hd/game.html      # data/<city>_level.json / _terrain.bin / _prims.bin
python3 tools/bake_city.py paris                                  # or one city
tools/prepare_models.sh ../asas-de-pedal-hd <folder-with-node_modules>   # landmark models, dequantized and slimmed
python3 tools/make_facade_arrays.py                               # facade / roof texture arrays from art_src/textures
python3 tools/make_sfx.py                                         # ring / miss / engine sounds
```

`bake_city.py` is a port of the HD `makeCity()` and `REAL.STYLE`: the Catmull-Rom loop, the flight floor over
the land and bridges, the relief (plateaus, serra ramps, hills, peaks, valleys), the take-off and landing fields,
landmarks at their real addresses, each city's streets, the forest / fields / desert beyond the towns, palms,
port wharves and boats. New York adds the Godot edition's own waterfront (bulkhead, finger piers),
Central Park and the steel Queensboro Bridge. The city is written as ready-made MultiMesh buffers and the
terrain as a height grid with RGBA8 colours (the phone works out positions and normals).

The HD models use `KHR_mesh_quantization`, which Godot's importer doesn't read, so `prepare_models.sh`
dequantizes them with gltf-transform and `tools/slim_model.mjs` keeps only their colour map at 1024 px
(the plane, pilot and O Corvo keep their full materials). Music is OGG Vorbis (quality 0) from the HD MP3s.

## Files

- `scripts/game.gd`: flight model, ring schedule, scoring, camera, audio
- `scripts/level.gd`: builds the level from the baked data; `path_at()` / `base_at()` for the loop
- `scripts/hud.gd`: menu, flight HUD, pause and results
- `scripts/cadence.gd`: autoload for sensor input, simulated cadence and settings
- `scripts/prims.gd`: unit meshes for the city pieces
- `shaders/`: buildings (world-space facades and roofs, ported from the HD `cityMat`), terrain, water
- `addons/cadence_ble/`: adds the plugin's AAR to Android exports
- `android/plugin/`: the BLE plugin source

## Testing aid

```
godot --path . -- --fly --at=170 --shot=/tmp/brooklyn.png --wait=3
```

`--fly` starts a flight with simulated cadence, `--at` jumps that many seconds in, and `--shot` saves a
screenshot and quits.
