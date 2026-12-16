---
name: cjk-ocr-preprocessing
description: >
  Prepare a scanned Chinese or Japanese book for OCR: extract its page images,
  classify the volume, clean every page into a grayscale master with QA flags,
  and reassemble the masters into a PDF, with an OCR text layer or the original
  scans of illustrated pages on request. Use when asked to preprocess, clean up
  or OCR a scanned CJK book from a PDF or a directory of page images; to rerun
  a volume after changing its configuration; to rebuild its PDF; or to
  calibrate its parameters against transcribed pages.
metadata:
  argument-hint: "SOURCE (a PDF or a directory of page images) [VOLUME]"
---

# CJK OCR preprocessing

```sh
AGENT_ARTIFACTS_DIR="${AGENT_ARTIFACTS_DIR:-$(pwd)/.local/data/agentartifacts}"
mkdir -p "${AGENT_ARTIFACTS_DIR}/cjk-ocr-preprocessing" && echo "${AGENT_ARTIFACTS_DIR}/cjk-ocr-preprocessing"
```

Run this once when the run opens, and use the printed directory for every path
below.

The unit of work is a **volume**: one book, from one PDF or one directory of
page images, taken through the pipeline as a whole and configured once in its
`volume.yaml`. Everything a run writes lives in the volume's directory:

```sh
VOLUME_DIR="${AGENT_ARTIFACTS_DIR}/cjk-ocr-preprocessing/${VOLUME}"
```

Its name carries no timestamp, because rerunning a volume means finding the same
directory again. Everything in it can be regenerated from the source except
`volume.yaml` and `calibration/truth/`, which hold decisions and transcriptions.
The source stays where the caller keeps it and is never modified.

Earlier versions of this skill kept volumes in `.local/tmp/<volume>`. When the
user names a volume that is only there, point `VOLUME_DIR` at it and offer to
move it.

The why of every stage, and every table (classes, bundle layout, config keys,
defaults, flags, provenance), is in
[references/methodology.md](references/methodology.md). What to change when a
page looks wrong is in [references/tuning.md](references/tuning.md).

`SKILL_DIR` below is this file's directory. Every Python script runs in the
environment its lock pins, from the caller's project root:

```sh
uv run --project "${SKILL_DIR}/scripts" python "${SKILL_DIR}/scripts/${SCRIPT}" ...
```

## Where to start

- A new source: step 1 onwards.
- A volume whose `volume.yaml` changed: step 7, rerunning the affected pages.
- A volume whose PDF needs rebuilding, with a text layer or scans say: step 9.
- Calibration against transcribed pages: step 8, after step 7.

## Steps

### 1. Prepare the environment

Sync the pinned environment with `uv sync --project "${SKILL_DIR}/scripts"`.
Check for poppler (`pdfinfo`, `pdfimages`, `pdftoppm`, `pdftotext`) and
Tesseract with the language data the user or argument names, or else both
`chi_tra_vert` (vertical traditional Chinese) and `jpn_vert` (vertical
Japanese); step 5 re-checks the one chosen. When anything is missing, give the
user the exact install from [references/install.md](references/install.md) and
wait for it.

Use the installed tool versions even when they differ from those in the
methodology's [Status](references/methodology.md#status), and note the
difference for step 10.

**Done when:** `uv sync` exits 0, `command -v` finds every poppler tool,
`tesseract` and `uv`, and `tesseract --list-langs` lists those languages.

### 2. Name the volume

Take the volume name from the argument, or derive it from the source's file
name without its extension: lowercase, with every run of characters other
than letters and digits replaced by one hyphen, so `a-b.c d.pdf` names the
volume `a-b-c-d`. When `${VOLUME_DIR}/raw/` already exists, this is
not a new source: ask whether to continue that volume from step 7 or 9, or to
pick another name. The scripts never overwrite `raw/`.

**Done when:** `VOLUME_DIR` is named, and is either new or confirmed as a
continuation.

### 3. Inspect the source

For a PDF, run `pdfinfo`, `pdfimages -list` and `pdftotext -f 1 -l 5`. Look for
one `image` row per page, the `bpc` and `enc` columns, `x-ppi`, the `Producer`
line, and any text layer. When the PDF was assembled in an authoring tool, not
written by a scanner (a `Producer` such as LibreOffice), `x-ppi` is only the
scale the images were placed at; judge resolution from character height alone.
When `x-ppi` and `y-ppi` differ, the PDF displays its images stretched; the
pipeline keeps each image's own proportions, which are the scan's.

For a directory, list its image files and their formats.

**Done when:** you can state the page count, images per page, encodings,
whether pages are already bilevel, the producer, and whether a text layer
exists.

### 4. Bring the pages in

For a PDF:

```sh
"${SKILL_DIR}/scripts/extract.bash" "${VOLUME_DIR}" "${SOURCE_PDF}"
```

For a directory of images, run `import.py "${SOURCE_DIR}" "${VOLUME_DIR}"`. It
numbers pages by filename, comparing digits as numbers, and prints the order;
show it to the user and have them confirm it before going on.

**Done when:** `raw/` holds one image per page, the script's summary matches
the page count from step 3, and for images the user has confirmed the order.

### 5. Survey and classify

Run `survey.py "${VOLUME_DIR}"`. It writes a contact sheet and
`survey/survey.tsv`; summarize the table by column (counts of `ratio`,
`colour`, `direction`, the spread of `char_h`, pages at or above `red.a_min` in
`a_p999`) rather than reading it row by row. Look at the contact sheet, and
open 10 to 20 pages spread across the volume at full size. Then decide, from
[How the physical book shapes the pipeline](references/methodology.md#how-the-physical-book-shapes-the-pipeline):

- **class**: a book in another script or language keeps the class its geometry
  and ink fit; only `ocr_lang` changes. Modern letterpress without frames is
  closest to `traditional_print`.
- **spread**: `single` when every image is one page (ratio below 1.2).
- **direction**: declare it whenever the text runs one way. The survey's
  unconstrained `direction` column misreads some vertical pages as horizontal.
- **red_separation**: from the `a_p999` column, never from `colour`. When no
  page reaches `red.a_min` (150), set it to `false`. When only a few do (a
  colophon's seals, a stamped title page), set it to `false` with an override
  `red_separation: true` for those pages. When many do, leave it on.
- **overrides**: any key for any page range. A `class` override needs a class
  that describes those pages; a page no class fits, such as a photographed
  cover, keeps the volume's class and is left to its flags.
- **bilevel**: `true` when calibration is planned or an engine is known to want
  bilevel input.
- **ocr_lang**: the Tesseract language for the text layer. Confirm
  `tesseract --list-langs` lists it.

For a `modern_handwritten` or `manuscript` volume, tell the user now that
Tesseract reads handwriting as noise: a text layer from step 9's `--ocr` would
be a placeholder until a handwriting-capable engine is calibrated.

Write `${VOLUME_DIR}/volume.yaml` with each decision's reason as a comment
beside it, and `source:` as an absolute path. The schema is in
[Volume configuration file](references/methodology.md#volume-configuration-file).

**Done when:** every key in `volume.yaml` carries its reason, and
`pipeline.py` loads it on a one-page run without error.

### 6. Pilot

Run `pipeline.py "${VOLUME_DIR}/volume.yaml" --pages "${PILOT_PAGES}"` on three
to five pages chosen to span the volume: a plain text page, and a page each of
whatever else it has (seals, photographs, small commentary, calligraphy, a
cover). Look at each master, and bilevel if produced, beside its raw image.
When one looks wrong, find the symptom in
[references/tuning.md](references/tuning.md), change `volume.yaml`, and rerun.

Photographs flattened to faint outlines in the master are expected; the master
is an OCR input, and step 9 can put the raw image beside it.

**Done when:** every pilot master looks right beside its raw image, or the
change that fixes it is in `volume.yaml`.

### 7. Run the volume and review the flags

Run `pipeline.py "${VOLUME_DIR}/volume.yaml"`, then count the flags by group:

```sh
jq -r '.flags[]' "${VOLUME_DIR}"/pages/*/qa.json | sort | uniq -c | sort -rn
```

One flag across many pages usually means a wrong volume setting: fix it in
`volume.yaml` and rerun the affected pages with `--pages`. Two groups are
always fixed, never accepted:

- `char_height_unknown`: the page gets no master, and step 9 cannot include
  it. Measure the page's glyphs and set `char_height_px` in a one-page
  override; for a page with no text of its own, the volume's median height.
- `large_skew`: look at the raw page against a vertical grid first. When it is
  straight, the search locked onto non-text lines (drawings, photographs), and
  the page gets `skew.max_angle: 0`, which turns deskewing off. When it is
  tilted past the search or photographed at an angle, correct it in ScanTailor
  Advanced.

A group that describes the source rather than a setting is accepted with its
reason: `low_resolution` on a low-resolution scan, `no_frame` on a book
printed without frames, `crop_ratio` on sparse pages or from dark scan edges,
`ink_coverage` on covers and tables of contents, `direction_mismatch` where
the text visibly runs as declared, `illustration` on pages with photographs or
drawings. Record each accepted group, with its count and reason, in a comment
block at the end of `volume.yaml`.

For a single page, add a one-page override. Geometry the pipeline cannot fix
(curved pages, photographed perspective) goes to ScanTailor Advanced, and its
output is recorded under `manual_steps` in the page's `provenance.json`.

`class_mismatch` never appears: `prep.py` has no classifier yet.

**Done when:** every flag group is fixed and rerun, or accepted with its
reason recorded in `volume.yaml`; no `char_height_unknown` or `large_skew` is
left; and the number of `master.tif` files under `pages/` equals the page count
from step 3, since a rerun with a changed setting can create a page without
one.

### 8. Calibrate against ground truth

Calibration needs pages transcribed by a person. Never write the truth
yourself, not even as a draft to be corrected: a transcription by the agent is
not ground truth.

1. With the user, choose 10 to 20 pages that span the volume's range, and have
   them transcribe or correct each into
   `${VOLUME_DIR}/calibration/truth/<PPP>-<position>.txt`, one line per column
   in reading order, and decide the normalization policy (variant forms,
   punctuation, whitespace). Tell them the truth files cannot be regenerated
   and that the default directory is usually ignored by git, so they keep their
   own copy.
2. Set `bilevel: true` when a variant touches the derivative's parameters.
3. Run each variant into its own directory, changing one or two parameters at
   a time:

   ```sh
   uv run --project "${SKILL_DIR}/scripts" python "${SKILL_DIR}/scripts/pipeline.py" \
     "${VOLUME_DIR}/volume.yaml" --pages "${CALIBRATION_PAGES}" \
     --params sauvola.k=0.15 --out "${VOLUME_DIR}/calibration/runs/${RUN_ID}/pages"
   ```

4. OCR every calibration page of every variant, and of the raw image as the
   no-preprocessing baseline, with the target engine (Tesseract:
   `tesseract "${IMAGE}" stdout -l "${OCR_LANG}"`). Score each against its
   truth with `prep.cer`, after applying the normalization policy to both, and
   append `run-id, variant, page, engine, CER` to
   `${VOLUME_DIR}/calibration/results.csv`.
5. Take the variant with the lowest mean CER, and look at its worst page. When
   the baseline wins for an engine, that engine gets the raw image.

Without truth, a smoke test is all there is: OCR one page's raw image and
master, and its bilevel when produced, and report what each read, as a smoke
test, never as CER.

**Done when:** `results.csv` holds a row for every variant, page and engine,
the baseline included, and the winning parameters are in `volume.yaml` under
`params` with `calibration_run` set; or, without truth, the smoke test is
reported as one.

### 9. Assemble the PDF

Run `assemble.py "${VOLUME_DIR}/volume.yaml"`. It writes
`${VOLUME_DIR}/pdf/${VOLUME}.pdf`, the masters in reading order labelled by
source page (`21`), and a `.json` manifest of the image each PDF page shows. It
fails, listing them, when a source page has no master; fix those in step 7.

Two additions run only when the user asks for them; offer each when it
applies:

- `--ocr`: an invisible text layer from Tesseract in `ocr_lang` (or `--lang`,
  with `--psm` to change page segmentation), and its text as `.txt`. Offer it
  for printed volumes; for handwritten ones, say first that the layer will be
  noise (step 5). A warning that no installed font covers the detected text
  means the layer cannot be drawn when highlighted, though it stays
  searchable and copyable.
- `--scans`: after every page flagged `illustration`, its untouched raw image,
  labelled `21 scan`, laid out at its master's resolution. Offer it when the
  volume has photographs or drawings, since the master flattens them. Scans
  keep their JPEG bytes but not an ICC colour profile the source PDF attached
  to them, so they show as `rgb` where the source said `icc`. The text layer,
  when there is one, covers the masters only.

Then check it:

```sh
PDF="${VOLUME_DIR}/pdf/${VOLUME}.pdf"
MANIFEST="${VOLUME_DIR}/pdf/${VOLUME}.json"
qpdf --check "${PDF}"
pdfimages -list "${PDF}"
# with --ocr: the text of a master page
pdftotext -f 1 -l 1 "${PDF}" - | head
# with --scans: a scan page carries no text, and renders at its master's scale
SCAN_PAGE=$(jq -r '[.pages[] | select(.kind=="scan")][0].pdf_page' "${MANIFEST}")
MASTER_PAGE=$((SCAN_PAGE - 1))
pdftotext -f "${SCAN_PAGE}" -l "${SCAN_PAGE}" "${PDF}" - | wc -c
pdftoppm -png -r 50 -f "${MASTER_PAGE}" -l "${SCAN_PAGE}" "${PDF}" "${VOLUME_DIR}/survey/check"
```

**Done when:** `qpdf --check` reports no errors; the page count equals the
script's summary; `pdfimages -list` shows every master as `gray image`; with
`--ocr`, a master page extracts text; and with `--scans`, each scan is in its
source encoding at its master's `x-ppi`, a scan page extracts no text, and a
master and its scan rendered side by side show the same page at the same
scale.

### 10. Report

Give the paths of the PDF, its manifest, and its text when `--ocr` ran; which
of `--ocr` and `--scans` it was built with; the classification and its
reasons; each flag group with its count and whether it was fixed or accepted;
calibration results or the smoke test, and for a handwritten volume that the
text layer is a placeholder; and anything this volume exercised
that the methodology's [Status](references/methodology.md#status) lists as
untested or that ran on different tool versions, so the user can decide
whether to update it.

**Done when:** every flag group from step 7 appears in the report, and so does
every stage this volume ran for the first time on real material.

## Changing the scripts

Run ruff, ty and strict pyright as
[references/install.md](references/install.md) gives them, and `shellcheck`
and `shfmt --indent 4` on `extract.bash`. Then rerun a small volume end to end
and compare its flags, skews and masters with the last run.
