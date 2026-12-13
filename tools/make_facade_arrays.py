#!/usr/bin/env python3
"""Pack the facade and roof textures into two slice atlases for Godot's Texture2DArray importer.
Order and sizes come from data/facades.json. Run after adding or replacing a texture."""
import json, os
from PIL import Image
ROOT = os.path.join(os.path.dirname(__file__), '..')
T = os.path.join(ROOT, 'art_src', 'textures')
A = os.path.join(ROOT, 'assets', 'textures', 'arrays')
S = 1024
cfg = json.load(open(os.path.join(ROOT, 'data', 'facades.json')))

def pack(files, cols, out):
    rows = (len(files) + cols - 1) // cols
    sheet = Image.new('RGB', (cols * S, rows * S), (128, 128, 128))
    for i, f in enumerate(files):
        im = Image.open(os.path.join(T, f + '.jpg')).convert('RGB').resize((S, S), Image.LANCZOS)
        sheet.paste(im, ((i % cols) * S, (i // cols) * S))
    sheet.save(os.path.join(A, out), quality=90)
    return cols, rows

fc = pack(['fac_' + f['name'] for f in cfg['facades']], 5, 'facades.jpg')
rc = pack([r['file'] for r in cfg['roofs']], len(cfg['roofs']), 'roofs.jpg')
print('facades', fc, 'roofs', rc)
