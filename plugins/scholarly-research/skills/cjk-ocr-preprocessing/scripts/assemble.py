"""Assemble a volume's page bundles into one PDF: the grayscale masters in
reading order, each page labelled by its source page.

    uv run python assemble.py VOLUME_DIR/volume.yaml [--ocr [--lang L] [--psm N]]
        [--scans] [--title T] [--allow-missing]

On request only:
  --ocr    add an invisible OCR text layer (Tesseract through OCRmyPDF) in the
           volume's ocr_lang, and write the text as <volume>.txt
  --scans  after every page flagged `illustration`, add its untouched raw
           image, since the master flattens photographs

A source page with no master (as after `char_height_unknown`) would be left out
of the PDF, so the script fails and lists such pages unless --allow-missing is
given; the summary and manifest then name them.

Writes VOLUME_DIR/pdf/<volume>.pdf and a manifest of which image each PDF page
shows as <volume>.json.
"""

import argparse
import json
import subprocess
import sys
import tempfile
from collections.abc import Iterable, Iterator
from contextlib import ExitStack
from dataclasses import dataclass
from importlib.metadata import version
from pathlib import Path
from typing import Any

import img2pdf  # pyright: ignore[reportMissingTypeStubs]
import ocrmypdf
import pikepdf

from pipeline import load_config, read_inventory, sha256

DEFAULT_LANG = "chi_tra_vert"


@dataclass(frozen=True)
class Entry:
    page: int
    label: str
    image: Path
    kind: str  # "master" or "scan"
    dpi: int


def read_json(path: Path) -> dict[str, Any]:
    data: dict[str, Any] = json.loads(path.read_text(encoding="utf-8"))
    return data


def plan(volume_dir: Path, scans: bool) -> list[Entry]:
    """Masters in source page order, then reading order within a page; with
    `scans`, a spread's halves share one raw image, so its scan follows the
    last half."""
    bundles: list[tuple[int, int, str, Path, bool, Path, int]] = []
    for bundle in (volume_dir / "pages").iterdir():
        master = bundle / "master.tif"
        if not master.is_file():
            continue
        layout = read_json(bundle / "layout.json")
        flags: list[str] = read_json(bundle / "qa.json")["flags"]
        provenance = read_json(bundle / "provenance.json")
        raw = volume_dir / "raw" / provenance["source_image"]
        dpi = int(provenance["dpi"])
        bundles.append((
            layout["page"], layout["reading_order"], layout["position"],
            master, "illustration" in flags, raw, dpi,
        ))
    if not bundles:
        raise ValueError(f"no bundles with a master under {volume_dir / 'pages'}")
    bundles.sort(key=lambda b: (b[0], b[1]))

    entries: list[Entry] = []
    for i, (page, _, position, master, _, raw, dpi) in enumerate(bundles):
        label = str(page) if position == "s" else f"{page}{position}"
        entries.append(Entry(page, label, master, "master", dpi))
        last_of_page = i + 1 == len(bundles) or bundles[i + 1][0] != page
        if scans and last_of_page and any(b[4] for b in bundles if b[0] == page):
            entries.append(Entry(page, f"{page} scan", raw, "scan", dpi))
    return entries


def missing_pages(volume_dir: Path, volume: str, entries: list[Entry]) -> list[int]:
    """Source pages from raw/ with no master among the entries."""
    have = {e.page for e in entries if e.kind == "master"}
    return sorted(p.number for p in read_inventory(volume_dir / "raw", volume) if p.number not in have)


def images_pdf(paths: list[Path], out: Path, dpi: int | None = None) -> None:
    """img2pdf embeds JPEG as-is and stores TIFF losslessly. Page size follows
    each image's own DPI unless one is given, which a raw image needs: its
    embedded density is the scanner's claim, not the scale its master was
    saved at, and the scan page must match its master."""
    options: dict[str, Any] = {}
    if dpi:
        options["layout_fun"] = img2pdf.get_fixed_dpi_layout_fun((dpi, dpi))  # pyright: ignore[reportUnknownMemberType]
    data: bytes | None = img2pdf.convert([str(p) for p in paths], **options)  # pyright: ignore[reportUnknownMemberType]
    if data is None:
        raise ValueError(f"img2pdf produced nothing from {len(paths)} images")
    out.write_bytes(data)


def tesseract_version() -> str:
    result = subprocess.run(["tesseract", "--version"], capture_output=True, text=True, check=False)
    return result.stdout.split("\n", 1)[0].removeprefix("tesseract ")


def ocr_layer(masters_pdf: Path, ocr_pdf: Path, sidecar: Path, lang: str, psm: int | None) -> None:
    """Optimization level 1 is lossless, and plain PDF output avoids the
    Ghostscript pass that PDF/A conversion makes over the images."""
    options: dict[str, Any] = {"tesseract_pagesegmode": psm} if psm is not None else {}
    # ocr() replaces sys.stderr and leaves it replaced, swallowing every
    # later message of this script
    stderr = sys.stderr
    try:
        # ocrmypdf's signature leaves PathLike and **kwargs unparameterized
        ocrmypdf.ocr(  # pyright: ignore[reportUnknownMemberType]
            masters_pdf, ocr_pdf,
            language=[lang], output_type="pdf", optimize=1,
            sidecar=sidecar, progress_bar=False, **options,
        )
    finally:
        sys.stderr = stderr


def assemble(
    entries: list[Entry], out: Path, title: str, ocr: tuple[str, int | None] | None
) -> None:
    """`ocr` is the language and page segmentation mode, or None for no text
    layer. OCR runs before the scans go in, so the layer covers each page once."""
    masters = [e for e in entries if e.kind == "master"]
    scans = [e for e in entries if e.kind == "scan"]
    with tempfile.TemporaryDirectory(dir=out.parent) as tmp:
        masters_pdf = Path(tmp) / "masters.pdf"
        images_pdf([e.image for e in masters], masters_pdf)
        base_pdf = masters_pdf
        if ocr is not None:
            base_pdf = Path(tmp) / "ocr.pdf"
            ocr_layer(masters_pdf, base_pdf, out.with_suffix(".txt"), *ocr)
        scan_pdfs: list[Path] = []
        for n, scan in enumerate(scans):
            scan_pdfs.append(Path(tmp) / f"scan-{n}.pdf")
            images_pdf([scan.image], scan_pdfs[-1], scan.dpi)

        with pikepdf.open(base_pdf) as base, pikepdf.new() as pdf, ExitStack() as stack:
            scan_pages: list[pikepdf.Page] = [
                stack.enter_context(pikepdf.open(path)).pages[0] for path in scan_pdfs
            ]
            sources: dict[str, Iterator[pikepdf.Page]] = {
                "master": iter(base.pages), "scan": iter(scan_pages),
            }
            for entry in entries:
                pdf.pages.append(next(sources[entry.kind]))
            nums: list[Any] = []
            for i, entry in enumerate(entries):
                nums += [i, pikepdf.Dictionary(P=pikepdf.String(entry.label))]
            pdf.Root.PageLabels = pdf.make_indirect(pikepdf.Dictionary(Nums=pikepdf.Array(nums)))
            pdf.docinfo["/Title"] = title
            pdf.save(out)


def main(argv: Iterable[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("config", type=Path, help="VOLUME_DIR/volume.yaml")
    parser.add_argument("--ocr", action="store_true", help="add an OCR text layer and write its text")
    parser.add_argument("--lang", help=f"with --ocr: Tesseract language (default: the volume's ocr_lang, else {DEFAULT_LANG})")
    parser.add_argument("--psm", type=int, help="with --ocr: Tesseract page segmentation mode (default: Tesseract's)")
    parser.add_argument("--scans", action="store_true", help="add the raw image after every page flagged illustration")
    parser.add_argument("--title", help="PDF title (default: the volume identifier)")
    parser.add_argument("--allow-missing", action="store_true", help="assemble even when pages have no master")
    args = parser.parse_args(None if argv is None else list(argv))
    if not args.ocr and (args.lang or args.psm is not None):
        parser.error("--lang and --psm apply only with --ocr")

    config = load_config(args.config)
    volume_dir: Path = args.config.parent
    lang: str = args.lang or config.get("ocr_lang") or DEFAULT_LANG
    title: str = args.title or config["volume"]
    out_dir = volume_dir / "pdf"
    out_dir.mkdir(exist_ok=True)
    out = out_dir / f"{config['volume']}.pdf"

    entries = plan(volume_dir, args.scans)
    missing = missing_pages(volume_dir, config["volume"], entries)
    if missing and not args.allow_missing:
        pages = ", ".join(map(str, missing))
        print(f"pages without a master, which the PDF would leave out: {pages}", file=sys.stderr)
        return 1
    assemble(entries, out, title, (lang, args.psm) if args.ocr else None)
    sidecar = out.with_suffix(".txt")
    if not args.ocr:
        # a text file left by an earlier --ocr run would describe another PDF
        sidecar.unlink(missing_ok=True)

    with pikepdf.open(out) as pdf:
        if len(pdf.pages) != len(entries):
            print(f"{out}: {len(pdf.pages)} pages, expected {len(entries)}", file=sys.stderr)
            return 1
    manifest = {
        "pdf": out.name,
        "pdf_sha256": sha256(out),
        "ocr": {"lang": lang, "psm": args.psm, "tesseract": tesseract_version()} if args.ocr else None,
        "scans": args.scans,
        "tool_versions": {name: version(name) for name in ("img2pdf", "ocrmypdf", "pikepdf")},
        "missing_pages": missing,
        "pages": [
            {"pdf_page": i, "label": e.label, "kind": e.kind, "image": str(e.image.relative_to(volume_dir))}
            for i, e in enumerate(entries, start=1)
        ],
    }
    out.with_suffix(".json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    scans = sum(e.kind == "scan" for e in entries)
    left_out = f"; left out, without a master: {', '.join(map(str, missing))}" if missing else ""
    print(f"{out}: {len(entries)} pages, {len(entries) - scans} masters and {scans} scans{left_out}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
