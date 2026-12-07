"""Packs the Mac app icon's PNG sizes into apps/windows/resources/fieldwork.ico.

Windows reads PNG-compressed icon images (Vista and later), so the PNGs are stored as they are.
Run after scripts/generate-app-icon.sh changes the Mac icon:  python scripts/generate-windows-icon.py
"""
import pathlib
import struct

root = pathlib.Path(__file__).resolve().parent.parent
source = root / "apps/macos/Fieldwork/Assets.xcassets/AppIcon.appiconset"
target = root / "apps/windows/resources/fieldwork.ico"
sizes = [16, 32, 64, 128, 256]

images = [(size, (source / f"icon-{size}.png").read_bytes()) for size in sizes]
offset = 6 + 16 * len(images)
header = struct.pack("<HHH", 0, 1, len(images))
entries = b""
for size, data in images:
    # Width and height 0 mean 256; 32 bits per pixel.
    entries += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(data), offset)
    offset += len(data)
target.write_bytes(header + entries + b"".join(data for _, data in images))
print(f"Wrote {target.relative_to(root)} with {', '.join(map(str, sizes))} px")
