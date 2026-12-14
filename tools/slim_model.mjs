// Slim a dequantized HD model for the phone: keep only the base colour map (at most 1024 px, JPEG) and
// simplify the mesh to about <tris> triangles (meshoptimizer), so a city's landmarks and its dozens of
// scattered model buildings stay light. Usage: node tools/slim_model.mjs in.glb out.glb [tris]
// Needs @gltf-transform/core, extensions, functions, meshoptimizer and sharp (npm i in any folder, set NODE_PATH).
import { NodeIO } from '@gltf-transform/core';
import { ALL_EXTENSIONS } from '@gltf-transform/extensions';
import { textureCompress, prune, weld, simplify, dedup } from '@gltf-transform/functions';
import { MeshoptSimplifier } from 'meshoptimizer';
import sharp from 'sharp';
const [, , inp, out, trisArg] = process.argv;
const target = Number(trisArg || 0);
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS);
const doc = await io.read(inp);
for (const m of doc.getRoot().listMaterials()) {
  m.setNormalTexture(null); m.setMetallicRoughnessTexture(null); m.setOcclusionTexture(null); m.setEmissiveTexture(null);
  m.setMetallicFactor(0); m.setRoughnessFactor(0.9);
}
let tris = 0;
for (const me of doc.getRoot().listMeshes()) for (const p of me.listPrimitives()) { const i = p.getIndices(); tris += i ? i.getCount() / 3 : p.getAttribute('POSITION').getCount() / 3; }
const steps = [dedup(), prune()];
if (target && tris > target) {
  await MeshoptSimplifier.ready;
  steps.push(weld(), simplify({ simplifier: MeshoptSimplifier, ratio: target / tris, error: 0.02 }));
}
steps.push(textureCompress({ encoder: sharp, targetFormat: 'jpeg', resize: [1024, 1024], quality: 85 }), prune());
await doc.transform(...steps);
let after = 0;
for (const me of doc.getRoot().listMeshes()) for (const p of me.listPrimitives()) { const i = p.getIndices(); after += i ? i.getCount() / 3 : p.getAttribute('POSITION').getCount() / 3; }
await io.write(out, doc);
console.log(inp.split('/').pop(), Math.round(tris / 1000) + 'k ->', Math.round(after / 1000) + 'k tris');
