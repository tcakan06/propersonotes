"""Test dosyalarını üretir: python3 tool/make_fixtures.py test/fixtures
Pillow ve ffmpeg gerekir."""
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw
from PIL.PngImagePlugin import PngInfo

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)

img = Image.new("RGB", (96, 64), (30, 120, 200))
d = ImageDraw.Draw(img)
d.rectangle([10, 10, 50, 40], fill=(250, 200, 0))
d.text((55, 20), "Hi", fill=(255, 255, 255))

exif = Image.Exif()
exif[0x010F] = "Samsung"
exif[0x0110] = "SM-S918B"
exif[0x0131] = "S918BXXU1AWBD"
exif[0x0112] = 6  # 90 derece dönük
exif[0x8825] = {1: "N", 2: (41.0, 0.0, 29.52), 3: "E", 4: (28.0, 58.0, 42.24)}
exif[0x8769] = {0x9003: "2026:11:30 14:05:11", 0xA431: "R5CW12345XY"}
xmp = b'<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF/></x:xmpmeta>'

img.save(out / "foto.jpg", exif=exif, comment=b"gizli yorum", xmp=xmp, quality=90)
img.save(out / "foto_progressive.jpg", exif=exif, progressive=True, quality=85)
# Sonuna ek veri (hareketli fotoğraf gibi)
data = (out / "foto.jpg").read_bytes() + b"MotionPhoto_Data" + b"\x00" * 64
(out / "foto_trailer.jpg").write_bytes(data)

info = PngInfo()
info.add_text("Author", "Ali Veli")
info.add_text("parameters", "prompt: secret stuff", zip=True)
info.add_itxt("Description", "Türkçe açıklama")
img.save(out / "resim.png", pnginfo=info, exif=exif)

img.save(out / "resim.webp", exif=exif, xmp=xmp, lossless=True)

subprocess.run([
    "ffmpeg", "-y", "-loglevel", "error",
    "-f", "lavfi", "-i", "testsrc=size=64x64:rate=10:duration=1",
    "-f", "lavfi", "-i", "sine=frequency=440:duration=1",
    "-c:v", "libx264", "-preset", "ultrafast", "-c:a", "aac", "-shortest",
    "-metadata", "location=+41.0082+028.9784/",
    "-metadata", "creation_time=2026-11-30T14:05:11Z",
    "-metadata", "make=samsung", "-metadata", "model=SM-S918B",
    str(out / "video.mp4"),
], check=True)
subprocess.run([
    "ffmpeg", "-y", "-loglevel", "error",
    "-f", "lavfi", "-i", "testsrc=size=64x64:rate=10:duration=1",
    "-c:v", "libx264", "-preset", "ultrafast",
    "-movflags", "use_metadata_tags",
    "-metadata", "com.apple.quicktime.location.ISO6709=+41.0082+028.9784+012.000/",
    "-metadata", "com.apple.quicktime.make=Apple",
    "-metadata", "com.apple.quicktime.model=iPhone 16 Pro",
    "-metadata", "creation_time=2026-11-30T14:05:11Z",
    str(out / "video_apple.mov"),
], check=True)
print("ok")
