#!/usr/bin/env python3
"""Build masks for the original actors and read-only creature strips. Requires Pillow."""

import argparse
import hashlib
import json
from pathlib import Path

from PIL import Image, ImageChops


REPOSITORY = Path(__file__).resolve().parents[2]
ASSETS = REPOSITORY / 'ios' / 'KnightScrollApp' / 'GameAssets'
MANIFEST = ASSETS / 'ActorFrames.json'
WIDTH, HEIGHT = 144, 96
ANCHOR_X, ANCHOR_Y = 72, 86
ALPHA_THRESHOLD = 127

# The knight uses one aligned source canvas. The skeleton's trimmed sheets
# use a different horizontal origin for each action. All share the foot row.
ACTORS = {
    'knight': ('Player', {'idle': 55, 'run': 55, 'jump': 55, 'attack': 55, 'hit': 55, 'death': 55}),
    'skeleton': ('Skeleton', {'idle': 9, 'run': 9, 'attack': 12, 'hit': 15, 'death': 20, 'react': 9}),
}

# Native cell dimensions, horizontal frame count and SHA-256 of the original
# downloads in GREYWATCH_ASSETS.md. The projectile uses a separate hit test.
STRIPS = {
    'hell-hound-idle.png': (64, 32, 6, '76d188c231b5504b0cf9f824103ba7bef0e4159a06785935ca1b0977a2e102b3'),
    'hell-hound-run.png': (67, 32, 5, '5b5a19ccacf56f60409297bafc55d7ecda390444c41bca64fc9433ebed58d271'),
    'hell-hound-jump.png': (65, 48, 6, '4aabb5529b9db490189e7edc03c8aee807eb31435895bbe5333a81f42cf8bf44'),
    'fire-skull.png': (96, 112, 8, 'b3cd720ecd0e54c22f37b5ce032bd1bb68f6e81ea05053d103aea5d54d667139'),
    'wizard.png': (81, 66, 15, '5d1518d5f1547143380fb281e3c436d0b196bb4bf2a4bd732cd0dc6d6ed5bee1'),
    'enemy-death.png': (81, 66, 9, '8926d23a37b7d0f8dce0c50cde630eac5ec455b3d9d6b042ec973fe7339984b5'),
    'fireball.png': (26, 26, 3, 'dc47957c269410e168d6f9c0df8c04e6673884302a3fbb0051da90371e3c6d9e'),
}


def normalize(source, source_anchor_x):
    with Image.open(source) as image:
        rgba = image.convert('RGBA')
    visible = rgba.getchannel('A').getbbox()
    if visible is None:
        raise ValueError(f'Empty frame: {source}')
    left, top, right, bottom = visible
    x = ANCHOR_X + left - source_anchor_x
    y = ANCHOR_Y + top - rgba.height
    if not (0 <= x <= WIDTH - (right - left) and 0 <= y <= HEIGHT - (bottom - top)):
        raise ValueError(f'Frame does not fit its normalized canvas: {source}')
    canvas = Image.new('RGBA', (WIDTH, HEIGHT))
    canvas.paste(rgba.crop(visible), (x, y))
    return canvas


def opaque_runs(texture, width=WIDTH, origin=0):
    alpha = texture.getchannel('A')
    pixels = alpha.load()
    for y in range(texture.height):
        x = 0
        while x < width:
            if pixels[origin + x, y] <= ALPHA_THRESHOLD:
                x += 1
                continue
            start = x
            while x < width and pixels[origin + x, y] > ALPHA_THRESHOLD:
                x += 1
            yield [y, start, x]


def creature_frames():
    strips = {}
    for name, (width, height, count, digest) in STRIPS.items():
        source = ASSETS / name
        if hashlib.sha256(source.read_bytes()).hexdigest() != digest:
            raise ValueError(f'Expected the original sprite strip: {source}')
        with Image.open(source) as image:
            if image.size != (width * count, height):
                raise ValueError(f'Invalid strip size: {source}')
            if name == 'fireball.png':
                continue
            texture = image.convert('RGBA')
            frames = []
            for index in range(count):
                rows = list(opaque_runs(texture, width, index * width))
                if not rows:
                    # The final cell of the explosion animation is fully transparent.
                    continue
                anchor_y = 106 if name == 'fire-skull.png' else height
                if name == 'hell-hound-jump.png':
                    # Physics supplies the arc. Remove the varying bottom margin
                    # from the pivot so a jump isn't applied twice.
                    anchor_y = rows[-1][0] + 1
                frames.append({
                    'texture': name,
                    'strip': {'index': index, 'count': count, 'width': width, 'height': height,
                              'anchorX': width // 2, 'anchorY': anchor_y},
                    'runs': rows,
                })
            strips[name] = frames
    death = strips['enemy-death.png'][2:8]
    return {
        'hound': {'idle': strips['hell-hound-idle.png'], 'run': strips['hell-hound-run.png'],
                  'attack': strips['hell-hound-jump.png'], 'death': death},
        'skull': {'idle': strips['fire-skull.png'], 'death': death},
        'mage': {'idle': strips['wizard.png'][:5], 'attack': strips['wizard.png'][5:], 'death': death},
    }


def manifest_and_textures():
    actors = {}
    textures = {}
    for actor, (folder, groups) in ACTORS.items():
        poses = {}
        for action, source_anchor_x in groups.items():
            directory = REPOSITORY / 'img' / folder / action
            sources = sorted(directory.glob('*.png'), key=lambda path: int(path.stem))
            if not sources or [int(path.stem) for path in sources] != list(range(len(sources))):
                raise ValueError(f'Expected zero-based, contiguous PNG frame names in {directory}')
            frames = []
            for source in sources:
                texture = normalize(source, source_anchor_x)
                name = f'{actor}_{action}_{source.stem}.png'
                textures[name] = texture
                frames.append({
                    'texture': name,
                    'source': source.relative_to(REPOSITORY).as_posix(),
                    'sourceSHA256': hashlib.sha256(source.read_bytes()).hexdigest(),
                    'runs': list(opaque_runs(texture)),
                })
            poses[action] = frames
        actors[actor] = poses
    actors.update(creature_frames())
    manifest = {
        'version': 2,
        'width': WIDTH,
        'height': HEIGHT,
        'anchorX': ANCHOR_X,
        'anchorY': ANCHOR_Y,
        'alphaThreshold': ALPHA_THRESHOLD,
        'actors': actors,
    }
    return json.dumps(manifest, separators=(',', ':')) + '\n', textures


def check_frames(manifest, textures):
    if not MANIFEST.exists() or MANIFEST.read_text(encoding='utf-8') != manifest:
        raise SystemExit(f'Stale manifest: {MANIFEST}')
    actual = {path.name for actor in ACTORS for path in ASSETS.glob(f'{actor}_*.png')}
    if actual != set(textures):
        raise SystemExit(f'Unexpected or missing actor assets: {sorted(actual ^ set(textures))}')
    for name, expected in textures.items():
        with Image.open(ASSETS / name) as actual_texture:
            if actual_texture.mode != 'RGBA' or actual_texture.size != expected.size:
                raise SystemExit(f'Wrong texture mode or dimensions: {name}')
            if ImageChops.difference(expected, actual_texture).getbbox(alpha_only=False):
                raise SystemExit(f'Stale texture: {name}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='Verify without rewriting assets.')
    args = parser.parse_args()
    manifest, textures = manifest_and_textures()
    if args.check:
        check_frames(manifest, textures)
        print(f'Verified {len(textures)} original actor frames, {len(STRIPS)} strips and matching masks.')
        return
    ASSETS.mkdir(parents=True, exist_ok=True)
    for name, texture in textures.items():
        texture.save(ASSETS / name, optimize=True)
    MANIFEST.write_text(manifest, encoding='utf-8')
    print(f'Generated {len(textures)} actor frames and masks. Verified {len(STRIPS)} strips.')


if __name__ == '__main__':
    main()
