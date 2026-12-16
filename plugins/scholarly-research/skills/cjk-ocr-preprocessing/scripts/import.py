"""Bring image-format sources (TIFF, JPEG, JPEG 2000, PNG) into a volume: copy
each page image unchanged into VOLUME_DIR/raw/ as <volume>-PPP-src.<ext>, split
multi-page TIFFs into one file per page, and write raw/inventory.json with each
page's source file, hash and resolution.

    uv run python import.py SOURCE_DIR VOLUME_DIR

Pages are numbered in the order of the files' names, comparing runs of digits
as numbers, so 2.tif comes before 10.tif. Check that order before running the
pipeline: it is printed, one page per line.
"""

import argparse
import hashlib
import json
import re
import shutil
import sys
from collections.abc import Iterable
from pathlib import Path
from typing import Any

from PIL import Image

EXTENSIONS = {".tif", ".tiff", ".jpg", ".jpeg", ".jp2", ".j2k", ".png"}
# Pillow's names for the TIFF compressions it writes back without loss
LOSSLESS_TIFF = {"raw", "tiff_lzw", "tiff_adobe_deflate", "tiff_deflate", "packbits", "group4"}


def natural_key(path: Path) -> list[int | str]:
    return [int(part) if part.isdigit() else part.lower() for part in re.split(r"(\d+)", path.name)]


def dpi_of(img: Image.Image) -> int | None:
    dpi: Any = img.info.get("dpi")
    if not dpi or not dpi[0] or float(dpi[0]) <= 1:
        return None
    return round(float(dpi[0]))


def save_frame(img: Image.Image, out: Path, dpi: int | None) -> None:
    """A TIFF frame is re-encoded, since Pillow cannot copy one frame's bytes,
    so keep its compression when that is lossless and use LZW otherwise;
    Group 4 applies only to bilevel frames."""
    compression = str(img.info.get("compression", "tiff_lzw"))
    if compression not in LOSSLESS_TIFF or (compression == "group4" and img.mode != "1"):
        compression = "tiff_lzw"
    options: dict[str, Any] = {"compression": compression}
    if dpi is not None:
        options["dpi"] = (dpi, dpi)
    img.save(out, **options)


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main(argv: Iterable[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("source", type=Path, help="directory of page images")
    parser.add_argument("volume_dir", type=Path, help="VOLUME_DIR; the volume is named after it")
    args = parser.parse_args(None if argv is None else list(argv))

    source: Path = args.source.resolve()
    volume_dir: Path = args.volume_dir
    volume = volume_dir.resolve().name
    raw = volume_dir / "raw"
    if raw.is_dir() and any(raw.iterdir()):
        print(f"{raw} is not empty; raw images are never overwritten", file=sys.stderr)
        return 1
    files = sorted((f for f in source.iterdir() if f.suffix.lower() in EXTENSIONS), key=natural_key)
    if not files:
        print(f"no {', '.join(sorted(EXTENSIONS))} files in {source}", file=sys.stderr)
        return 1
    raw.mkdir(parents=True, exist_ok=True)

    pages: list[dict[str, Any]] = []
    for f in files:
        digest = sha256(f)
        with Image.open(f) as img:
            frames: int = getattr(img, "n_frames", 1)
            for frame in range(frames):
                img.seek(frame)
                number = len(pages) + 1
                dpi = dpi_of(img)
                if frames == 1:
                    out = raw / f"{volume}-{number:03d}-src{f.suffix.lower()}"
                    shutil.copyfile(f, out)
                else:
                    out = raw / f"{volume}-{number:03d}-src.tif"
                    save_frame(img, out, dpi)
                pages.append({
                    "page": number, "file": out.name, "source_file": f.name,
                    "frame": frame if frames > 1 else None,
                    "source_sha256": digest, "dpi": dpi,
                })
                print(f"{number}\t{f.name}" + (f"\tframe {frame + 1}" if frames > 1 else ""))

    (raw / "inventory.json").write_text(
        json.dumps({"source": str(source), "pages": pages}, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    unknown = sum(p["dpi"] is None for p in pages)
    print(f"{len(pages)} pages from {len(files)} files; {unknown} without a resolution", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
