"""Survey a volume's raw pages before classifying it: write a contact sheet of
every page to VOLUME_DIR/survey/contact.png, and one row of measurements per
page to VOLUME_DIR/survey/survey.tsv and stdout, the evidence for volume.yaml's
class, spread, direction and red separation.

    uv run python survey.py VOLUME_DIR

Columns: page, width and height, width/height ratio, colour by HSV saturation,
99.9th percentile of Lab a*, character height, skew and direction from an
unconstrained search, and the counts of long vertical and horizontal lines.
"""

import argparse
import sys
from collections.abc import Iterable
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

import prep
from pipeline import read_inventory, skew_input

THUMB = (200, 310)
COLUMNS = 10


def contact_sheet(images: list[Path], out: Path) -> None:
    w, h = THUMB
    rows = (len(images) + COLUMNS - 1) // COLUMNS
    sheet = Image.new("RGB", (w * COLUMNS, h * rows), "white")
    for i, path in enumerate(images):
        with Image.open(path) as img:
            thumb = img.convert("RGB")
            thumb.thumbnail((w - 4, h - 4))
            sheet.paste(thumb, ((i % COLUMNS) * w, (i // COLUMNS) * h))
    out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out)


def main(argv: Iterable[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("volume_dir", type=Path, help="VOLUME_DIR, with raw/ written by extract.bash or import.py")
    args = parser.parse_args(None if argv is None else list(argv))

    volume_dir: Path = args.volume_dir
    pages = read_inventory(volume_dir / "raw", volume_dir.resolve().name)
    if not pages:
        print(f"no pages in {volume_dir / 'raw'}", file=sys.stderr)
        return 1
    sheet = volume_dir / "survey" / "contact.png"
    contact_sheet([p.image for p in pages], sheet)

    rows = ["page\tsize\tratio\tcolour\ta_p999\tchar_h\tskew\tdirection\tv_lines\th_lines"]
    for page in pages:
        img = prep.load_image(page.image)
        colour = prep.is_colour(img)
        a999 = (
            float(np.percentile(cv2.cvtColor(img, cv2.COLOR_BGR2LAB)[..., 1], 99.9))
            if img.ndim == 3 else 128.0
        )
        gray = prep.to_gray(img) if img.ndim == 3 else img
        angle, direction = prep.estimate_skew(skew_input(gray))
        ink = prep.rough_ink(prep.rotate(gray, angle))
        v_lines, h_lines = prep.find_lines(ink, 0.5)
        h, w = gray.shape[:2]
        rows.append("\t".join([
            str(page.number), f"{w}x{h}", f"{w / h:.2f}", "yes" if colour else "no",
            f"{a999:.0f}", str(prep.estimate_char_height(ink)), f"{angle:.1f}", direction,
            str(len(v_lines)), str(len(h_lines)),
        ]))
    table = sheet.with_name("survey.tsv")
    table.write_text("\n".join(rows) + "\n", encoding="utf-8")
    print("\n".join(rows))
    print(f"{len(pages)} pages; contact sheet at {sheet}, table at {table}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
