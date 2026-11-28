#!/usr/bin/env python3
"""Normalize original actor frames and generate matching masks. Requires Pillow."""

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


def opaque_runs(texture):
    alpha = texture.getchannel('A')
    pixels = alpha.load()
    for y in range(HEIGHT):
        x = 0
        while x < WIDTH:
            if pixels[x, y] <= ALPHA_THRESHOLD:
                x += 1
                continue
            start = x
            while x < WIDTH and pixels[x, y] > ALPHA_THRESHOLD:
                x += 1
            yield [y, start, x]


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
    manifest = {
        'version': 1,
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
        print(f'Verified {len(textures)} actor frames and matching masks.')
        return
    ASSETS.mkdir(parents=True, exist_ok=True)
    for name, texture in textures.items():
        texture.save(ASSETS / name, optimize=True)
    MANIFEST.write_text(manifest, encoding='utf-8')
    print(f'Generated {len(textures)} actor frames and matching masks.')


if __name__ == '__main__':
    main()
