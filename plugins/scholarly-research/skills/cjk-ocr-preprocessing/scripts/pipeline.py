"""Run the preparation pipeline over one volume: read VOLUME_DIR/volume.yaml,
take each page image from VOLUME_DIR/raw/ (as written by extract.bash or
import.py), and write its page bundles under VOLUME_DIR/pages/.

    uv run python pipeline.py VOLUME_DIR/volume.yaml [--pages 1-12,57]
        [--params KEY=VALUE ...] [--out DIR]

--params overrides the effective parameters of every page processed, and
--out writes the bundles elsewhere, which is how a calibration variant runs
without touching the volume's own bundles.
"""

import argparse
import hashlib
import json
import re
import subprocess
import sys
from collections.abc import Iterable
from dataclasses import dataclass, field
from datetime import UTC, datetime
from importlib.metadata import version
from pathlib import Path
from typing import Any

import cv2
import numpy as np
import yaml
from cv2.typing import MatLike

import prep

HERE = Path(__file__).resolve().parent

CLASSES = ("traditional_print", "manuscript", "modern_handwritten")

DEFAULTS: dict[str, dict[str, Any]] = {
    "traditional_print": {
        "red.a_min": 150, "red.b_min": 135, "red.l_min": 60,
        "gray_mode": "best",
        "skew.max_angle": 3.0, "skew.step": 0.1,
        "spread.min_ratio": 1.2,
        "denoise.strength": 5,
        "background.kernel_factor": 0.5,
        "stretch.low_pct": 0.5,
        "show_through.white_point": None,
        "sauvola.window_factor": 1.5, "sauvola.k": 0.2,
        "rules.length_factor": 3.0,
        "despeckle.factor": 0.06,
        "char_height_px": None,
    },
}
DEFAULTS["manuscript"] = DEFAULTS["traditional_print"] | {
    "denoise.strength": 4, "sauvola.k": 0.15, "despeckle.factor": 0.05,
}
DEFAULTS["modern_handwritten"] = DEFAULTS["traditional_print"] | {
    "denoise.strength": 3, "show_through.white_point": 215,
    "sauvola.window_factor": 2.0, "sauvola.k": 0.15,
    "rules.length_factor": None, "despeckle.factor": 0.04,
}

LOW_RESOLUTION_PX = 30
RED_OVERLAP_MAX = 0.15
LARGE_SKEW_DEG = 2.0
CROP_RATIO = (0.40, 0.97)
INK_COVERAGE = (0.03, 0.35)
# Resolution given to images whose files carry none. It sets only the
# physical page size of the saved images and the assembled PDF.
UNKNOWN_DPI = 300
# Tesseract rejects resolutions below 70 and assumes 70 with a warning on
# every page. A PDF's placement scale can be lower (61 dpi seen), so bundles
# are saved at no less than this; pixels are unchanged.
MIN_DPI = 70
# Not a methodology flag: a connected ink blob this many character heights
# across in both directions is a photograph or drawing, not text, and the
# binarized derivative turns it into noise an engine may read as characters.
ILLUSTRATION_FACTOR = 5.0

# Kernel for the skew pre-pass, wider than the master's so that photographs
# are flattened along with the paper; the fallback height applies only when
# the raw page yields no estimate.
SKEW_KERNEL_FACTOR = 2.0
SKEW_CHAR_HEIGHT_PX = 20.0

DISTRIBUTIONS = {
    "opencv": "opencv-python-headless",
    "scikit-image": "scikit-image",
    "numpy": "numpy",
    "pillow": "pillow",
    "rapidfuzz": "rapidfuzz",
}

DIRECTION_AXIS = {"vertical_rtl": "vertical", "horizontal_ltr": "horizontal"}


@dataclass
class Page:
    number: int
    image: Path
    extraction: dict[str, Any]
    dpi: int
    dpi_known: bool = True


@dataclass
class Effective:
    cls: str
    spread: str
    direction: str
    red_separation: bool
    bilevel: bool
    params: dict[str, Any]

    def as_dict(self) -> dict[str, Any]:
        return {
            "class": self.cls, "spread": self.spread, "direction": self.direction,
            "red_separation": self.red_separation, "bilevel": self.bilevel,
            "params": self.params,
        }


@dataclass
class Bundle:
    flags: list[str] = field(default_factory=list[str])
    measurements: dict[str, Any] = field(default_factory=dict[str, Any])
    stages: list[dict[str, str]] = field(default_factory=list[dict[str, str]])

    def stage(self, name: str) -> None:
        self.stages.append({"stage": name, "at": datetime.now(UTC).isoformat()})


def parse_pages(spec: str) -> set[int]:
    pages: set[int] = set()
    for part in str(spec).split(","):
        m = re.fullmatch(r"\s*(\d+)\s*(?:-\s*(\d+)\s*)?", part)
        if m is None:
            raise ValueError(f"bad page range: {part!r}")
        lo = int(m.group(1))
        hi = int(m.group(2) or lo)
        pages.update(range(lo, hi + 1))
    return pages


def parse_params(pairs: list[str]) -> dict[str, Any]:
    """KEY=VALUE pairs, each value read as YAML so that numbers stay numbers."""
    params: dict[str, Any] = {}
    for pair in pairs:
        key, sep, value = pair.partition("=")
        if not sep or not key:
            raise ValueError(f"bad --params entry: {pair!r}, expected KEY=VALUE")
        params[key] = yaml.safe_load(value)
    return params


def load_config(path: Path) -> dict[str, Any]:
    config: dict[str, Any] = yaml.safe_load(path.read_text(encoding="utf-8"))
    missing = [k for k in ("volume", "source", "class") if k not in config]
    if missing:
        raise ValueError(f"{path}: missing required keys: {', '.join(missing)}")
    for entry in [config, *config.get("overrides", [])]:
        if "class" in entry and entry["class"] not in CLASSES:
            raise ValueError(f"{path}: unknown class {entry['class']!r}")
    return config


def effective(config: dict[str, Any], page: int, extra: dict[str, Any] | None = None) -> Effective:
    """Volume keys, then every override covering the page in file order, so
    later overrides win, then `extra`. A class override also switches the
    class defaults."""
    merged: dict[str, Any] = {k: v for k, v in config.items() if k != "overrides"}
    params: dict[str, Any] = dict(config.get("params") or {})
    overrides: list[dict[str, Any]] = config.get("overrides") or []
    for entry in overrides:
        if page in parse_pages(entry["pages"]):
            merged |= {k: v for k, v in entry.items() if k not in ("pages", "params")}
            params |= entry.get("params") or {}
    params |= extra or {}
    cls = merged["class"]
    unknown = set(params) - set(DEFAULTS[cls])
    if unknown:
        raise ValueError(f"page {page}: unknown params: {', '.join(sorted(unknown))}")
    direction = merged.get("direction")
    if direction is None:
        direction = "auto" if cls == "modern_handwritten" else "vertical_rtl"
    return Effective(
        cls=cls,
        spread=merged.get("spread", "auto"),
        direction=direction,
        red_separation=bool(merged.get("red_separation", True)),
        bilevel=bool(merged.get("bilevel", False)),
        params=DEFAULTS[cls] | params,
    )


def read_inventory(raw: Path, volume: str) -> list[Page]:
    """Pages from import.py's inventory.json, or from extract.bash's output:
    images.tsv is `pdfimages -list`, and fallback.txt lists the pages
    rasterized instead."""
    inventory = raw / "inventory.json"
    if inventory.is_file():
        entries: list[dict[str, Any]] = json.loads(inventory.read_text(encoding="utf-8"))["pages"]
        return [
            Page(
                e["page"], raw / e["file"],
                {"tool": "import", "source_file": e["source_file"], "frame": e["frame"],
                 "source_sha256": e["source_sha256"], "dpi": e["dpi"]},
                e["dpi"] or UNKNOWN_DPI, e["dpi"] is not None,
            )
            for e in entries
        ]
    table = raw / "images.tsv"
    if not table.is_file():
        raise ValueError(f"neither {inventory} nor {table} found; run import.py or extract.bash first")
    fallback = {int(x) for x in (raw / "fallback.txt").read_text().split()}
    rows: dict[int, dict[str, Any]] = {}
    for line in table.read_text().splitlines()[2:]:
        c = line.split()
        rows[int(c[0])] = {
            "tool": "pdfimages", "image": int(c[1]), "enc": c[8], "bpc": int(c[7]),
            "x_ppi": int(c[12]), "y_ppi": int(c[13]),
        }
    pages: list[Page] = []
    for image in sorted(raw.glob(f"{volume}-[0-9][0-9][0-9]-*")):
        number = int(image.name.split("-")[-2])
        if number in fallback:
            extraction: dict[str, Any] = {"tool": "pdftoppm", "dpi": 400}
            dpi = 400
        else:
            extraction = rows[number]
            dpi = extraction["x_ppi"]
        pages.append(Page(number, image, extraction, dpi))
    return pages


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def tool_versions() -> dict[str, str]:
    poppler = subprocess.run(["pdfimages", "-v"], capture_output=True, text=True, check=False)
    return {
        **{name: version(dist) for name, dist in DISTRIBUTIONS.items()},
        "poppler": poppler.stderr.split("\n", 1)[0].removeprefix("pdfimages version "),
    }


def pipeline_version() -> str:
    h = hashlib.sha256()
    for name in ("prep.py", "pipeline.py", "extract.bash", "import.py"):
        h.update((HERE / name).read_bytes())
    return h.hexdigest()[:12]


def write_json(path: Path, data: Any) -> None:
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def illustration_boxes(ink: MatLike, char_h: float) -> list[prep.BBox]:
    n, _, stats, _ = cv2.connectedComponentsWithStats(ink, connectivity=8)
    big = ILLUSTRATION_FACTOR * char_h
    boxes: list[prep.BBox] = []
    for i in range(1, n):
        x, y, w, h = (int(v) for v in stats[i, :4])
        if w > big and h > big:
            boxes.append((x, y, x + w, y + h))
    return boxes


def illustration_area(ink: MatLike, char_h: float) -> float:
    return sum((x1 - x0) * (y1 - y0) for x0, y0, x1, y1 in illustration_boxes(ink, char_h)) / ink.size


def skew_input(gray: MatLike) -> MatLike:
    """The page with its background flattened, for the skew search only. On a
    raw page the scan shadow along the binding edge and the paper's shading
    fall on the ink side of the global Otsu threshold, and on pages with
    photographs they outweigh the text columns in the projection profile."""
    char_h = prep.estimate_char_height(prep.rough_ink(gray)) or SKEW_CHAR_HEIGHT_PX
    return prep.normalize_background(gray, kernel=char_h * SKEW_KERNEL_FACTOR)


def char_height(ink: MatLike, configured: float | None) -> float | None:
    if configured is not None:
        return float(configured)
    h = prep.estimate_char_height(ink)
    if h is None or h < 5 or h > min(ink.shape) / 4:
        return None
    return h


def split(
    gray: MatLike, eff: Effective, bundle: Bundle
) -> tuple[list[tuple[str, int, int]], str, tuple[int, int] | None]:
    """Return the halves as (position, x0, x1) in reading order, the split
    kind, and the 版心 line pair for a leaf."""
    w = gray.shape[1]
    if eff.spread == "single" or not prep.is_spread(gray, eff.params["spread.min_ratio"]):
        return [("s", 0, w)], "none", None
    x, kind, banxin = prep.find_split(gray)
    if kind == "midline":
        bundle.flags.append("split_midline_fallback")
    if eff.spread in ("leaf", "opening") and kind != eff.spread:
        bundle.flags.append("split_kind_mismatch")
    halves = [("r", x, w), ("l", 0, x)]
    if eff.direction == "horizontal_ltr":
        halves.reverse()
    return halves, kind, banxin


def half_leaf(kind: str, position: str) -> str | None:
    if kind == "leaf":
        return {"r": "front", "l": "back"}[position]
    if kind == "opening":
        return {"r": "back", "l": "front"}[position]
    return None


def process_page(
    page: Page, config: dict[str, Any], out: Path, common: dict[str, Any],
    extra: dict[str, Any] | None = None,
) -> list[tuple[str, list[str]]]:
    eff = effective(config, page.number, extra)
    p = eff.params
    dpi = max(page.dpi, MIN_DPI)
    shared = Bundle()
    shared.stage("load")
    img = prep.load_image(page.image)
    bilevel_source = prep.is_bilevel(img)
    if bilevel_source:
        shared.flags.append("bilevel_source")
    if page.extraction["tool"] == "pdftoppm":
        shared.flags.append("extraction_fallback")
    if not page.dpi_known:
        shared.flags.append("dpi_unknown")

    red: MatLike | None = None
    if not bilevel_source and eff.red_separation and prep.is_colour(img):
        img, red, overlap = prep.separate_red(img, p["red.a_min"], p["red.b_min"], p["red.l_min"])
        shared.stage("separate_red")
        shared.measurements["red_overlap"] = overlap
        if overlap > RED_OVERLAP_MAX:
            shared.flags.append("red_overlap")

    if img.ndim == 3:
        gray = prep.to_gray(img, "luminance" if bilevel_source else p["gray_mode"])
    else:
        gray = img
    shared.stage("to_gray")

    declared = DIRECTION_AXIS.get(eff.direction, "auto")
    flat = skew_input(gray)
    _, detected = prep.estimate_skew(flat, "auto", p["skew.max_angle"], p["skew.step"])
    shared.measurements["detected_direction"] = detected
    if declared != "auto" and detected != declared:
        shared.flags.append("direction_mismatch")
    # skew.max_angle 0 turns deskewing off, for straight scans whose drawings
    # or photographs the search locks onto instead of the text
    deskew = p["skew.max_angle"] > 0
    if deskew:
        angle, axis = prep.estimate_skew(flat, declared, p["skew.max_angle"], p["skew.step"])
        angle = round(angle, 2)
        if abs(angle) > LARGE_SKEW_DEG or abs(angle) >= p["skew.max_angle"] - p["skew.step"]:
            shared.flags.append("large_skew")
        gray = prep.rotate(gray, angle)
        if red is not None:
            red = prep.rotate(red, angle, border_value=255)
        shared.stage("deskew")
    else:
        angle, axis = 0.0, declared if declared != "auto" else detected
    direction = eff.direction if declared != "auto" else f"{axis}_{'rtl' if axis == 'vertical' else 'ltr'}"

    halves, kind, banxin = split(gray, eff, shared)
    banxin_box: list[int] | None = None
    if kind == "leaf" and banxin is not None:
        frame = prep.frame_bbox(prep.rough_ink(gray))
        y0, y1 = (frame[1], frame[3]) if frame else (0, gray.shape[0])
        banxin_box = [banxin[0], y0, banxin[1], y1]
    shared.stage("split")

    results: list[tuple[str, list[str]]] = []
    for order, (position, hx0, hx1) in enumerate(halves, start=1):
        b = Bundle(list(shared.flags), dict(shared.measurements), list(shared.stages))
        bundle_dir = out / f"{page.number:03d}-{position}"
        bundle_dir.mkdir(parents=True, exist_ok=True)

        half = gray[:, hx0:hx1]
        ink = prep.rough_ink(half)
        frame = prep.frame_bbox(ink)
        box = frame or prep.content_bbox(ink) or (0, 0, half.shape[1], half.shape[0])
        if frame is None and eff.cls == "traditional_print":
            b.flags.append("no_frame")
        x0, y0, x1, y1 = box
        if red is not None:
            # seals often sit outside the text block; widen the shared crop so
            # red.png keeps them whole and stays in the master's coordinates
            red_box = prep.content_bbox(np.where(red[:, hx0:hx1] < 128, 255, 0).astype(np.uint8))
            if red_box is not None:
                x0, y0 = min(x0, red_box[0]), min(y0, red_box[1])
                x1, y1 = max(x1, red_box[2]), max(y1, red_box[3])
        ratio = (x1 - x0) * (y1 - y0) / (half.shape[0] * half.shape[1])
        b.measurements["crop_ratio"] = round(ratio, 3)
        if not CROP_RATIO[0] <= ratio <= CROP_RATIO[1]:
            b.flags.append("crop_ratio")
        half = half[y0:y1, x0:x1]
        red_half = red[:, hx0:hx1][y0:y1, x0:x1] if red is not None else None
        ink = prep.rough_ink(half)
        rules_x, rules_y = prep.find_lines(ink, min_len_ratio=0.5)
        b.stage("crop")

        char_h = char_height(ink, p["char_height_px"])
        b.measurements["char_height_px"] = char_h
        if char_h is None:
            b.flags.append("char_height_unknown")
        else:
            if char_h < LOW_RESOLUTION_PX:
                b.flags.append("low_resolution")
            illus = illustration_area(ink, char_h)
            b.measurements["illustration_area"] = round(illus, 3)
            if illus > 0:
                b.flags.append("illustration")

        if position in ("r", "s") and banxin_box is not None:
            bx0, by0, bx1, by1 = banxin_box
            prep.save_gray(bundle_dir / "banxin.tif", gray[by0:by1, bx0:bx1], dpi)
        if red_half is not None:
            cv2.imwrite(str(bundle_dir / "red.png"), red_half)

        scale = 1.0
        if bilevel_source:
            bw = np.where(half > 127, 255, 0).astype(np.uint8)
        elif char_h is not None:
            g = prep.denoise(half, p["denoise.strength"])
            g = prep.normalize_background(g, kernel=char_h * p["background.kernel_factor"])
            master = prep.stretch(g, p["stretch.low_pct"])
            b.stage("master")
            if eff.cls == "modern_handwritten" and p["show_through.white_point"] is not None:
                master = prep.suppress_show_through(master, p["show_through.white_point"])
                b.stage("suppress_show_through")
            prep.save_gray(bundle_dir / "master.tif", master, dpi)
            bw = None
            if eff.bilevel:
                if char_h < LOW_RESOLUTION_PX:
                    scale = 2.0
                    master = cv2.resize(master, None, fx=scale, fy=scale, interpolation=cv2.INTER_CUBIC)
                bw = prep.binarize(master, char_h * scale, p["sauvola.window_factor"], p["sauvola.k"])
                b.stage("binarize")
        else:
            bw = None

        if bw is not None and char_h is not None:
            if eff.cls != "modern_handwritten" and (rules_x or rules_y):
                bw, _ = prep.remove_rules(bw, char_h * scale, p["rules.length_factor"])
                b.stage("remove_rules")
            bw = prep.despeckle(bw, char_h * scale, p["despeckle.factor"])
            b.stage("despeckle")
            coverage = float((bw == 0).mean())
            b.measurements["ink_coverage"] = round(coverage, 4)
            if not INK_COVERAGE[0] <= coverage <= INK_COVERAGE[1]:
                b.flags.append("ink_coverage")
            prep.save_bilevel(bundle_dir / "bilevel.tif", bw, round(dpi * scale))

        hx = hx0 + x0
        write_json(bundle_dir / "layout.json", {
            "page": page.number,
            "position": position,
            "reading_order": order,
            "half_leaf": half_leaf(kind, position),
            "class": eff.cls,
            "split_kind": kind,
            "direction": direction,
            "skew_deg": angle,
            "deskew": deskew,
            "crop_box": [hx, y0, hx0 + x1, y1],
            "banxin_box": banxin_box,
            "rules_x": rules_x,
            "rules_y": rules_y,
            "char_height_px": char_h,
            "scale": scale,
        })
        eff_dict = eff.as_dict()
        write_json(bundle_dir / "provenance.json", common | {
            "source_page": page.number,
            "source_image": page.image.name,
            "extraction": page.extraction,
            "dpi": dpi,
            "dpi_source": page.dpi,
            "config_hash": hashlib.sha256(
                json.dumps(eff_dict, sort_keys=True).encode()).hexdigest()[:12],
            "params": eff.params,
            "stages": b.stages,
            "manual_steps": [],
        })
        # class_mismatch is not evaluated: prep.py has no automatic classifier yet
        write_json(bundle_dir / "qa.json", {"flags": b.flags, "measurements": b.measurements})
        results.append((bundle_dir.name, b.flags))
    return results


def main(argv: Iterable[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("config", type=Path, help="VOLUME_DIR/volume.yaml")
    parser.add_argument("--pages", help="page ranges to process, e.g. 1-12,57 (default: all)")
    parser.add_argument(
        "--params", nargs="+", default=[], metavar="KEY=VALUE",
        help="parameter overrides for every page, e.g. sauvola.k=0.15",
    )
    parser.add_argument("--out", type=Path, help="directory for the bundles (default: VOLUME_DIR/pages)")
    args = parser.parse_args(None if argv is None else list(argv))
    extra = parse_params(args.params)

    config = load_config(args.config)
    volume_dir: Path = args.config.parent
    pages = read_inventory(volume_dir / "raw", config["volume"])
    if args.pages:
        wanted = parse_pages(args.pages)
        pages = [pg for pg in pages if pg.number in wanted]
    source = Path(config["source"])
    common: dict[str, Any] = {
        "source_file": str(source),
        # an image directory has no single hash; each page's extraction carries its file's
        "source_sha256": sha256(source) if source.is_file() else None,
        "pipeline_version": pipeline_version(),
        "tool_versions": tool_versions(),
        "lock_sha256": sha256(HERE / "uv.lock"),
    }
    if extra:
        common["params_override"] = extra
    out: Path = args.out or volume_dir / "pages"
    done = 0
    try:
        for page in pages:
            for name, flags in process_page(page, config, out, common, extra):
                print(f"{name}\t{','.join(flags)}")
            done += 1
    finally:
        print(f"{done} of {len(pages)} pages processed", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
