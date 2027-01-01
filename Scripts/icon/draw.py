#!/usr/bin/env python3
"""Draws the app's icon. Needs Pillow, numpy and Playwright's Chromium:  python3 Scripts/icon/draw.py

It writes
  Resources/AppIcon.icon   the layers, for macOS 26 and later (compile.sh turns them into Assets.car on a Mac)
  Resources/AppIcon.icns   the finished picture in the shape macOS 14 and 15 know
  Resources/AppIcon.png    the same one, large
Everything is drawn on a square of 1024 × 1024, which is the whole icon without the room around it."""
import base64, io, json, pathlib, struct, subprocess, tempfile
import numpy as np
from PIL import Image

home = pathlib.Path(__file__).resolve().parents[2] / 'Resources'
layers = home / 'AppIcon.icon' / 'Assets'
SVG = '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n%s\n</svg>\n'

# The island, and what's in it: a cover, a title, and the sound.
island = SVG % '''  <defs><linearGradient id="a" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1b1b1d"/><stop offset="1" stop-color="#030304"/></linearGradient></defs>
  <rect x="146" y="214" width="732" height="252" rx="126" fill="url(#a)"/>'''
cover = SVG % '''  <defs><linearGradient id="a" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ff9457"/><stop offset="0.5" stop-color="#f29c8b"/><stop offset="1" stop-color="#d3b2e0"/></linearGradient></defs>
  <rect x="200" y="262" width="156" height="156" rx="42" fill="url(#a)"/>'''
words = SVG % '''  <rect x="404" y="297" width="190" height="28" rx="14" fill="#ffffff"/>
  <rect x="404" y="351" width="126" height="24" rx="12" fill="#ffffff" fill-opacity="0.62"/>'''
bars = [(634, 62), (670, 110), (706, 76), (742, 132), (778, 84)]
sound = SVG % '\n'.join(f'  <rect x="{x}" y="{340 - h / 2:g}" width="22" height="{h}" rx="11" fill="#7cf7ad"/>' for x, h in bars)

def glow(grain=0.0):
    """The colours of the wallpaper below it: soft, and see-through, so they also lie well on a darker ground."""
    y, x = np.mgrid[0:512, 0:512].astype(float) * 2 + 1
    def spot(cx, cy, rx, ry, colour, strength):
        a = np.exp(-(((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2) / 2) * strength
        return np.array(colour, float)[None, None, :] / 255, a
    colour, alpha = np.zeros((512, 512, 3)), np.zeros((512, 512))
    for c, a in [spot(512, 470, 560, 170, (46, 22, 82), 0.55), spot(520, 1010, 330, 130, (140, 62, 168), 0.42), spot(304, 770, 158, 188, (233, 100, 94), 0.72), spot(742, 704, 196, 186, (62, 130, 245), 0.84)]:
        out = a + alpha * (1 - a)
        colour = np.where(out[..., None] > 1e-6, (c * a[..., None] + colour * (alpha * (1 - a))[..., None]) / np.maximum(out, 1e-6)[..., None], c)
        alpha = out
    # (Half the size is plenty for something so soft. A little grain: without it a finished picture shows rings.)
    flat = np.dstack([colour, alpha]) * 255 + np.random.default_rng(7).uniform(-0.5, 0.5, (512, 512, 4)) * grain
    return Image.fromarray(np.clip(np.round(flat), 0, 255).astype('uint8'), 'RGBA')

# The ground gets darker down to its middle, and stays like that: there the colours glow.
top, bottom = (68, 66, 103), (55, 31, 95)

def write_layers():
    layers.mkdir(parents=True, exist_ok=True)
    for name, text in dict(Island=island, Cover=cover, Words=words, Sound=sound).items(): (layers / f'{name}.svg').write_text(text)
    glow().save(layers / 'Glow.png', optimize=True)
    rgb = lambda c: 'srgb:' + ','.join(f'{v / 255:.5f}' for v in c) + ',1.00000'
    def group(name, *pictures, shadow='none', strength=0.5, glass=True, hidden=False):
        made = []
        for picture in pictures:
            layer = {'glass': glass, 'image-name': picture, 'name': picture.split('.')[0]}
            if picture == 'Glow.png': layer['position'] = {'scale': 2, 'translation-in-points': [0, 0]}
            # (Dark icons: macOS would give white things the colour of the ground.)
            if picture == 'Words.svg': layer['fill-specializations'] = [{'appearance': 'dark', 'value': {'solid': 'srgb:1.00000,1.00000,1.00000,1.00000'}}]
            # (In one colour only, or see-through, the soft colours would be nothing but fog.)
            if hidden: layer['hidden-specializations'] = [{'value': False}, {'appearance': 'tinted', 'value': True}]
            made.append(layer)
        return {'layers': made, 'name': name, 'shadow': {'kind': shadow, 'opacity': strength}, 'specular': glass, 'translucency': {'enabled': False, 'value': 0.5}}
    about = {'fill': {'linear-gradient': [rgb(top), rgb(bottom)], 'orientation': {'start': {'x': 0.5, 'y': 0}, 'stop': {'x': 0.5, 'y': 0.52}}},
             # (From the top down.)
             'groups': [group('Inside', 'Sound.svg', 'Words.svg', 'Cover.svg'), group('Island', 'Island.svg', shadow='neutral', strength=0.6), group('Glow', 'Glow.png', glass=False, hidden=True)],
             'supported-platforms': {'squares': 'shared'}}
    (home / 'AppIcon.icon' / 'icon.json').write_text(json.dumps(about, indent=2) + '\n')

def squircle(x, y, side, r):
    """Apple's rounded square: its corners begin gently. (Each one is made of three curves.)"""
    k = [(1.528665, 0), (1.088493, 0), (0.868407, 0), (0.631494, 0.074911), (0.372824, 0.169060), (0.169060, 0.372824), (0.074911, 0.631494), (0, 0.868407), (0, 1.088493), (0, 1.528665)]
    # Around the square clockwise: where the corner lies, and whether its points run that way or back.
    corners = [(x + side, y, -1, 1, k), (x + side, y + side, -1, -1, k[::-1]), (x, y + side, 1, -1, k), (x, y, 1, 1, k[::-1])]
    path = ''
    for n, (cx, cy, dx, dy, points) in enumerate(corners):
        p = [f'{cx + dx * px * r:.3f} {cy + dy * py * r:.3f}' for px, py in points]
        path += f"{'L' if n else 'M'} {p[0]} C {p[1]} {p[2]} {p[3]} C {p[4]} {p[5]} {p[6]} C {p[7]} {p[8]} {p[9]} "
    return path + 'Z'

def finished(side=2048):
    """The picture for macOS 14 and 15: the shape, its shadow and the light on its edges drawn in."""
    inner = lambda svg: svg.split('\n', 1)[1].rsplit('\n', 2)[0]
    picture = io.BytesIO(); glow(grain=1).save(picture, 'PNG')
    shape = squircle(100, 100, 824, 185.4)
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs><clipPath id="shape"><path d="{shape}"/></clipPath>
<linearGradient id="ground" x1="0" y1="0" x2="0" y2="0.52"><stop offset="0" stop-color="rgb{top}"/><stop offset="1" stop-color="rgb{bottom}"/></linearGradient>
<linearGradient id="edge" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="0.26"/><stop offset="0.35" stop-color="#fff" stop-opacity="0.07"/><stop offset="1" stop-color="#fff" stop-opacity="0.10"/></linearGradient>
<linearGradient id="rim" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="0.30"/><stop offset="0.5" stop-color="#fff" stop-opacity="0.05"/><stop offset="1" stop-color="#fff" stop-opacity="0.12"/></linearGradient>
<filter id="below" color-interpolation-filters="sRGB" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="12" stdDeviation="14" flood-color="#000" flood-opacity="0.5"/></filter>
<filter id="lift" color-interpolation-filters="sRGB" x="-20%" y="-60%" width="140%" height="240%"><feDropShadow dx="0" dy="16" stdDeviation="26" flood-color="#000" flood-opacity="0.55"/></filter></defs>
<path d="{shape}" fill="#2c1c50" filter="url(#below)"/>
<g clip-path="url(#shape)"><g transform="translate(100 100) scale({824 / 1024})">
<rect width="1024" height="1024" fill="url(#ground)"/><image width="1024" height="1024" href="data:image/png;base64,{base64.b64encode(picture.getvalue()).decode()}"/>
<g filter="url(#lift)">{inner(island).replace('id="a"', 'id="i"').replace('url(#a)', 'url(#i)')}</g><rect x="147.5" y="215.5" width="729" height="249" rx="124.5" fill="none" stroke="url(#rim)" stroke-width="3"/>
{inner(cover).replace('id="a"', 'id="c"').replace('url(#a)', 'url(#c)')}{inner(words)}{inner(sound)}</g>
<path d="{shape}" fill="none" stroke="url(#edge)" stroke-width="5"/></g></svg>'''
    folder = pathlib.Path(tempfile.mkdtemp()); (folder / 'a.html').write_text(f'<body style="margin:0;background:transparent">{svg}</body>')
    (folder / 'a.cjs').write_text(f'''const {{ chromium }} = require('playwright'); (async () => {{ const b = await chromium.launch(); const p = await b.newPage({{ viewport: {{ width: 1024, height: 1024 }}, deviceScaleFactor: {side // 1024} }});
await p.goto('file://{folder}/a.html'); await p.screenshot({{ path: '{folder}/a.png', omitBackground: true }}); await b.close(); }})();''')
    subprocess.run(['node', str(folder / 'a.cjs')], check=True)
    image = Image.open(folder / 'a.png').convert('RGBA'); image.load()
    return image

def write_icns(image):
    def small(side):
        # (Weighted by how solid each place is, or the edges get dark.)
        flat = np.asarray(image, float); flat[..., :3] *= flat[..., 3:] / 255
        parts = [np.asarray(Image.fromarray(flat[..., i].astype('float32'), 'F').resize((side, side), Image.BOX if side > 200 else Image.HAMMING)) for i in range(4)]
        a = np.clip(parts[3], 0, 255); rgb = [np.clip(np.where(a > 0, p * 255 / np.maximum(a, 1e-3), 0), 0, 255) for p in parts[:3]]
        out = io.BytesIO(); result = Image.fromarray(np.round(np.dstack(rgb + [a])).astype('uint8'), 'RGBA'); result.save(out, 'PNG', optimize=True)
        return result, out.getvalue()
    done = {side: small(side) for side in (32, 64, 128, 256, 512, 1024)}
    kinds = [(b'ic11', 32), (b'ic12', 64), (b'ic07', 128), (b'ic13', 256), (b'ic08', 256), (b'ic14', 512), (b'ic09', 512), (b'ic10', 1024)]
    body = b''.join(k + struct.pack('>I', len(done[s][1]) + 8) + done[s][1] for k, s in kinds)
    (home / 'AppIcon.icns').write_bytes(b'icns' + struct.pack('>I', len(body) + 8) + body)
    done[1024][0].save(home / 'AppIcon.png', optimize=True)

write_layers(); write_icns(finished()); print('drawn')
