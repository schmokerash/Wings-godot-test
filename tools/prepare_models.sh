#!/usr/bin/env bash
# Copy the HD models (landmarks, scattered buildings) and make them ready for Godot:
# dequantize (the HD models use KHR_mesh_quantization, which Godot's glTF importer does not support),
# then slim them for the phone (base colour map only, at most 1024 px) with tools/slim_model.mjs.
# The plane, pilot and O Corvo's bust keep their full materials.
# Usage: tools/prepare_models.sh /path/to/asas-de-pedal-hd /path/to/a/folder/with/node_modules
#   (that folder needs: npm i @gltf-transform/core @gltf-transform/extensions @gltf-transform/functions meshoptimizer sharp;
#    ES modules resolve packages from the script's own folder, so the slimming script is copied there)
set -euo pipefail
HD="${1:?path to asas-de-pedal-hd}"
NM="${2:?folder with node_modules for gltf-transform}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cp "$ROOT/tools/slim_model.mjs" "$NM/slim_model.mjs"
OUT="$ROOT/assets/models"
mkdir -p "$OUT"
for m in libelula pilot corvo_bust; do
  [ -f "$OUT/$m.glb" ] || npx --yes @gltf-transform/cli dequantize "$HD/models/$m.glb" "$OUT/$m.glb"
done
for m in liberty ellis clinton woolworth gbr_meshy \
         eiffel notredame sacrecoeur arc parliament bigben stpauls towerbridge rialto campanile basilica \
         belem castelo lacerda fort farol teatro pyramid sphinx citadel luz martinelli palace sfrancisco \
         haussmann lisbon_house church mosque cairo_house cristo copacabana gondola_m vaporetto_m; do
  tmp="$(mktemp --suffix=.glb)"
  npx --yes @gltf-transform/cli dequantize "$HD/models/$m.glb" "$tmp" >/dev/null
  node "$NM/slim_model.mjs" "$tmp" "$OUT/$m.glb"
  rm -f "$tmp"
done
