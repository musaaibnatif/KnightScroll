#!/usr/bin/env python3
"""Verify the iOS art, sound and font contracts, optionally against a simulator product."""
from argparse import ArgumentParser
from array import array
from pathlib import Path
import plistlib
import re
import sys
import wave
from zipfile import ZipFile

from fontTools.ttLib import TTFont
from PIL import Image

IOS = Path(__file__).resolve().parents[1]
APP = IOS / 'KnightScrollApp'
ASSETS = APP / 'GameAssets'


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def check_images():
    catalog = APP / 'Assets.xcassets'
    images = list(ASSETS.glob('*.png')) + list(catalog.rglob('*.png'))
    for path in images:
        with Image.open(path) as image:
            image.load()
            require(image.convert('RGBA').getchannel('A').getbbox() is not None, path)
            if path.parent.name == 'AppIcon.appiconset':
                require(image.size == (1024, 1024) and image.mode == 'RGB', path)
    sheets = {
        'castle': (512, 384, 1), 'CyanShip': (32, 32, 3), 'glint': (32, 32, 9),
        'spark': (32, 32, 7), 'fireball': (26, 26, 3),
        **{name: (960, 360, 1) for name in ['sky', 'parallax_far', 'parallax_mid', 'parallax_near']},
    }
    for name, (width, height, count) in sheets.items():
        with Image.open(ASSETS / (name + '.png')) as sheet:
            require(sheet.size == (width * count, height), name)
            alpha = sheet.convert('RGBA').getchannel('A')
            for index in range(count):
                cell = (index * width, 0, (index + 1) * width, height)
                require(alpha.crop(cell).getbbox() is not None, f'{name} frame {index}')
    print(f'{len(images)} PNGs decoded. HUD, icon, effects and scenery checked.')


def check_sounds():
    for name in ('hit', 'hurt', 'swish', 'guard', 'loot', 'magic', 'watchfire'):
        with wave.open(str(ASSETS / (name + '.wav'))) as clip:
            require(clip.getsampwidth() == 2 and clip.getframerate() == 44100, name)
            require(clip.getnchannels() in (1, 2), name)
            samples = array('h', clip.readframes(clip.getnframes()))
            if sys.byteorder == 'big':
                samples.byteswap()
            require(len(samples) == clip.getnframes() * clip.getnchannels(), name)
            require(samples and max(samples) > 0 > min(samples), name)
            require(min(samples) > -32768 and max(samples) < 32767, f'{name} reaches full scale')
    print('7 audio cues decoded with no silent or full-scale tracks.')


def check_font():
    font_path = ASSETS / 'Broken Console Bold.ttf'
    with TTFont(font_path) as font:
        require(font['name'].getDebugName(6) == 'BrokenConsole-Bold', 'Unexpected PostScript name')
        supported = set(map(chr, font.getBestCmap()))
    for directory in (APP, IOS / 'Sources/KnightScrollCore'):
        for path in directory.glob('*.swift'):
            for number, line in enumerate(path.read_text().splitlines(), start=1):
                if line.lstrip().startswith('//'):
                    continue
                for literal in re.findall(r'"([^"]*)"', line):
                    missing = {ch for ch in literal if not ch.isascii() and ch not in supported}
                    require(not missing, f'{path.name} at line {number} needs glyphs {missing}')
    print('Broken Console Bold name and non-ASCII string literals checked.')


def check_bundle(archive):
    with ZipFile(archive) as bundle:
        require(bundle.testzip() is None, archive)
        root = 'KnightScroll.app/'
        info = plistlib.loads(bundle.read(root + 'Info.plist'))
        require(info['CFBundleIdentifier'] == 'com.knightscroll.game', 'Wrong app')
        require(info['CADisableMinimumFrameDurationOnPhone'] is True, 'Missing ProMotion opt-in')
        require(info['UIAppFonts'] == ['GameAssets/Broken Console Bold.ttf'], 'Wrong font')
        files = [p for p in ASSETS.iterdir() if p.is_file() and not p.name.startswith('.')]
        for path in files:
            require(path.read_bytes() == bundle.read(root + 'GameAssets/' + path.name), path)
        print(f'All {len(files)} bundled game assets match the source.')


if __name__ == '__main__':
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('--simulator-zip', type=Path)
    args = parser.parse_args()
    check_images()
    check_sounds()
    check_font()
    if args.simulator_zip:
        check_bundle(args.simulator_zip)
