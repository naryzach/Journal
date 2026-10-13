"""Builds a zip of Markdown notes (front matter, tags, moods, two journals, a few pictures) to test Journal's import, calendar,
insights, search and "on this day". Usage: python make_seed.py out.zip"""
import random
import struct
import sys
import zipfile
import zlib
from datetime import date, datetime, timedelta

random.seed(42)
out = sys.argv[1] if len(sys.argv) > 1 else "seed.zip"

WORDS = """walk coffee morning rain sun lake mountain train work meeting dinner friend sister call project idea tired happy calm
anxious grateful slow busy quiet city river book read wrote ran cooked baked garden dog cat music song movie late early cold warm
wind snow bread soup tea window light evening night weekend trip plan decide forgot remember laughed worried hopeful proud""".split()
TAGS = ["gratitude", "work", "family", "outdoors", "health", "ideas", "travel", "reading", "cooking", "friends"]
TITLES = ["", "", "", "A slow morning", "Long day", "Notes to self", "What I noticed", "Small wins", "Rainy Tuesday", "Quiet evening", "On the train"]


def sentence():
    n = random.randint(6, 14)
    s = " ".join(random.choice(WORDS) for _ in range(n))
    return s.capitalize() + random.choice([".", ".", ".", "!", "..."])


def body():
    paras = []
    for _ in range(random.randint(1, 4)):
        paras.append(" ".join(sentence() for _ in range(random.randint(2, 5))))
    text = "\n\n".join(paras)
    if random.random() < 0.25:
        text += "\n\n## Highlights\n" + "\n".join("- " + sentence() for _ in range(random.randint(2, 4)))
    if random.random() < 0.15:
        text += "\n\n- [ ] " + sentence() + "\n- [x] " + sentence()
    if random.random() < 0.2:
        text = "**" + sentence() + "** " + text
    return text


def png(w, h, rgb):
    """A small gradient PNG, built by hand so no imaging library is needed."""
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            f = (x / w * 0.5 + y / h * 0.5)
            raw += bytes((int(rgb[0] * (0.5 + f / 2)), int(rgb[1] * (0.5 + f / 2)), int(rgb[2] * (0.5 + f / 2))))
    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + chunk(b"IEND", b"")


start = date(2026, 5, 20)
end = date(2026, 10, 12)
days = []
d = start
while d <= end:
    # a gap in July, a long streak in September, otherwise most days
    skip = (date(2026, 7, 3) <= d <= date(2026, 7, 16)) or (random.random() < 0.28 and not (date(2026, 9, 1) <= d <= date(2026, 9, 24)))
    if not skip:
        days.append(d)
    d += timedelta(days=1)

with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    n = 0
    imgs = 0
    for d in days:
        for k in range(1 if random.random() > 0.15 else 2):
            hour = random.choice([7, 8, 9, 12, 18, 20, 21, 22, 23])
            when = datetime(d.year, d.month, d.day, hour, random.randint(0, 59))
            mood = random.choice([0, 3, 3, 4, 4, 4, 5, 2, 1]) if random.random() < 0.8 else 0
            tags = random.sample(TAGS, random.randint(0, 3))
            journal = "Work" if "work" in tags and random.random() < 0.6 else "Journal"
            title = random.choice(TITLES)
            text = body()
            fm = ['---', f'title: "{title}"', f'date: {when.strftime("%Y-%m-%dT%H:%M:%S")}-07:00', 'timezone: America/Los_Angeles', f'journal: "{journal}"']
            if tags:
                fm.append("tags: [" + ", ".join(tags) + "]")
            if mood:
                fm.append(f"mood: {mood}")
            if random.random() < 0.06:
                fm.append("starred: true")
            if random.random() < 0.1:
                fm.append('place: "Seattle, Washington"')
            fm.append("---")
            if random.random() < 0.07 and imgs < 6:
                imgs += 1
                name = f"img{imgs}.png"
                z.writestr("attachments/" + name, png(900, 600, random.choice([(200, 120, 90), (80, 150, 130), (90, 120, 200), (200, 170, 70)])))
                text += f"\n\n![](attachments/{name})"
            fname = when.strftime("%Y-%m-%d-%H%M") + f"-{n}.md"
            z.writestr(fname, "\n".join(fm) + "\n\n" + (f"# {title}\n\n" if title else "") + text + "\n")
            n += 1
    # one from a year ago today, for the "On this day" card
    z.writestr("2025-10-13-0800-last-year.md", '---\ntitle: "Last October"\ndate: 2025-10-13T08:00:00-07:00\ntimezone: America/Los_Angeles\nmood: 4\ntags: [family]\n---\n\nA year ago today: leaves everywhere, and a long walk to the water with the dog.\n')
    n += 1
print(f"wrote {out}: {n} notes, {imgs} pictures, {len(days)} days")
