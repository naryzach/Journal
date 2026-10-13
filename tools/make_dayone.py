"""Builds a small Day One style export zip (Journal.json + photos/ + audios/) to test Journal's Day One importer.
Usage: python make_dayone.py out.zip"""
import hashlib
import json
import struct
import sys
import zipfile
import zlib


def png(w, h, rgb):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            raw += bytes(rgb)
    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(bytes(raw))) + chunk(b"IEND", b"")


out = sys.argv[1] if len(sys.argv) > 1 else "dayone.zip"
photo = png(640, 480, (200, 90, 60))
md5 = hashlib.md5(photo).hexdigest()
audio = b"\x00\x00\x00\x18ftypM4A \x00\x00\x00\x00M4A mp42isom" + b"\x00" * 200
amd5 = hashlib.md5(audio).hexdigest()

entries = [
    {
        "uuid": "A1B2C3D4E5F60718293A4B5C6D7E8F90",
        "creationDate": "2024-06-14T16:20:00Z", "modifiedDate": "2024-06-14T17:00:00Z", "timeZone": "America/Los_Angeles",
        "text": "# Summit day\n\n![](dayone-moment://PHOTO1)\n\nWe left the car at 5am and reached the top by noon\\. The view was **unreal**\\.\n\n- water\n- snacks",
        "tags": ["Hiking", "Mountains"], "starred": True,
        "location": {"placeName": "Mount Si", "localityName": "North Bend", "latitude": 47.49, "longitude": -121.72},
        "weather": {"conditionsDescription": "Clear", "temperatureCelsius": 18.4},
        "photos": [{"identifier": "PHOTO1", "md5": md5, "type": "png"}],
    },
    {
        "uuid": "0F1E2D3C4B5A69788796A5B4C3D2E1F0",
        "creationDate": "2023-12-31T23:10:00Z", "timeZone": "Europe/London",
        "text": "Looking back on the year.\n\nA voice memo too.",
        "tags": [], "audios": [{"identifier": "AUDIO1", "md5": amd5, "format": "m4a", "duration": 7.5}],
    },
    {"uuid": "11223344556677889900AABBCCDDEEFF", "creationDate": "2022-02-02T08:00:00Z", "text": "Just a short one."},
]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("Dayone Test.json", json.dumps({"metadata": {"version": "1.0"}, "entries": entries}))
    z.writestr(f"photos/{md5}.png", photo)
    z.writestr(f"audios/{amd5}.m4a", audio)
print(f"wrote {out}: {len(entries)} entries")
