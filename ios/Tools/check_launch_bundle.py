#!/usr/bin/env python3
"""Check the actual built game with only Python's standard library."""
import argparse
from pathlib import Path
import plistlib

GAME = Path(__file__).resolve().parents[1] / "KnightScrollApp"


def check(app):
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if info.get("UIAppFonts") != ["GameAssets/Broken Console Bold.ttf"]:
        raise ValueError("Missing Broken Console Bold registration")
    if any(k.startswith("GAD") or k in ("SKAdNetworkItems", "KnightScrollRewardedUnitID") for k in info):
        raise ValueError("The player app contains AdQA configuration")
    for path in app.rglob("*"):
        if path.name.startswith(("GoogleMobileAds", "UserMessagingPlatform", "GoogleUserMessagingPlatform")):
            raise ValueError(f"AdQA dependency packaged in {path}")
    name = info["CFBundleExecutable"]
    for binary in [app / name, *app.glob("*.debug.dylib")]:
        data = binary.read_bytes()
        for token in (b"GoogleMobileAds", b"UserMessagingPlatform", b"GADMobileAds",
                      b"CoreTelephony.framework", b"CTTelephonyNetworkInfo", b"statusBarOrientation"):
            if token in data:
                raise ValueError(f"{binary.name} references {token!r}")
    assets = [p for p in (GAME / "GameAssets").iterdir() if p.is_file() and not p.name.startswith(".")]
    for path in assets:
        if (app / "GameAssets" / path.name).read_bytes() != path.read_bytes():
            raise ValueError(f"GameAssets/{path.name} differs from source")
    print(f"Checked {name} for ad SDKs and legacy APIs. All {len(assets)} game assets match.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, help="Path to KnightScroll.app")
    check(parser.parse_args().app)
