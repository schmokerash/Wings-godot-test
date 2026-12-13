#!/usr/bin/env bash
# Copy the New York models from the HD repo and dequantize them for Godot
# (the HD models use KHR_mesh_quantization, which Godot's glTF importer does not support).
# Usage: tools/prepare_models.sh /path/to/asas-de-pedal-hd
set -euo pipefail
HD="${1:?path to asas-de-pedal-hd}"
OUT="$(cd "$(dirname "$0")/.." && pwd)/assets/models"
mkdir -p "$OUT"
for m in liberty ellis clinton woolworth gbr_meshy queensboro libelula pilot corvo_bust; do
  npx --yes @gltf-transform/cli dequantize "$HD/models/$m.glb" "$OUT/$m.glb"
done
