# Image pre-processing for OCR of classical and early-modern Chinese books

## About this methodology

### What pre-processing can and cannot do

Pre-processing removes what is not text and fixes what is out of place: paper discolouration, uneven lighting, stains, seals, ruled lines, show-through from the reverse side, rotation, and the geometry of spreads and page frames. It turns a photograph of an object into an image of a text.

It cannot restore information that was lost before the file was created - for example, a page scanned too small, compressed into JPEG blocks, or thresholded to black and white by digitization, cannot be fixed by pre-processing. Text under an opaque seal will disappear, and inpainting will only paint something plausible over it.

The most important quality decisions for any OCR project are made at capture time. Mixed, unknown batches will contain pages where the best outcome of pre-processing is identifying them as not possible to improve further.

This is why the methodology measures rather than assumes. Every stage can make a page look cleaner to a human while making it read worse to a machine.

### One master, several derivatives

Older OCR advice says to binarize: convert every page to pure black and white. That advice comes from classic engines like Tesseract, which binarize internally with a global method.

Modern neural engines work differently. Cloud APIs (Google Cloud Vision, Baidu), PaddleOCR, handwriting-recognition models and vision-language models are trained on grayscale or color input. Stroke edges, ink density and faint joins all carry information for them. Aggressive binarization throws that away, and with faded ink or dense variant characters (异体字) it erases pixels that distinguish similar characters, e.g. 己 from 已 or 戊 from 戍.

For this reason, the pipeline produces a **cleaned grayscale master** as its canonical output. It is deskewed, cropped, background-normalized and freed of red ink and show-through, but not thresholded. Neural engines read it, and proofreaders compare against it. A **binarized derivative** is generated from the master only for engines that will make use of one. Running several engines, or switching engines later, costs nothing, because the expensive early stages are never repeated.

### Why extraction comes before everything else

A scanned PDF is a container of page images. There are two ways to extract them:

- **Extracting** the embedded images returns the scanner's original pixels at their native resolution and compression.
- **Rasterizing** renders the page at a chosen resolution. This resamples the image, which softens fine strokes, and at a higher resolution than the original it invents pixels that were never captured.

Extraction is therefore the default, and rasterization is the fallback for pages where extraction does not give one image per page (tiled pages, pages with masks, or vector content).

Resolution matters, but not as DPI. What an OCR engine utilizes is **pixels per character**. A 600 DPI scan of a large-format edition and a 300 DPI scan of a small pocket edition can carry the same information. Around 30–40 px of character height is usable for most engines. Below about 20 px, accuracy drops sharply. Interlinear commentary in small characters (小字, 双行夹注) is usually the first thing to fall below the threshold, so the pipeline measures character height on every page instead of trusting DPI metadata.

### Why color is handled first

Chinese books carry meaningful red: collectors' seals (印章), vermilion annotations (朱批), and red punctuation (圈点) added by later readers. These are three different kinds of content. Seals are noise for OCR, commentary is a separate text layer, and punctuation records a historical reader's segmentation of the text. In grayscale, red and black become similar mid-to-dark greys and can no longer be separated, so this decision has to be made while the image is still in color.

The pipeline separates red into its own layer, which is kept for study or separate OCR, and removes it from the main text by filling it with the surrounding paper color. It does this in the Lab color space rather than by hue. Yellowed paper sits close to red on the hue wheel, so hue thresholds catch paper noise and brown stroke edges. In Lab, the `a*` axis (green to red) separates red ink from yellow paper and brown foxing cleanly. The `b*` axis (blue to yellow) is also needed: purple aniline inks used in early mimeograph and hectograph printing are as high on `a*` as red, and only `b*` tells them apart. Without that second condition, the red-removal step would erase the main text of a purple-ink book.

Channel choice matters when converting to grayscale too. Yellowed paper reflects red and green light and absorbs blue, while black ink absorbs all three. The standard luminance formula mixes in the blue channel, where paper is darkest, and so gives away contrast. The red channel usually gives the widest gap between paper and ink on yellowed paper. The pipeline measures this per page rather than assuming it.

### How the physical book shapes the pipeline

The pipeline treats a volume as one of three document classes, because the physical object determines what the image contains.

**Traditional print (woodblock and movable type).** Each folio is printed on one side and folded in half at the centre column (版心), which carries the fish-tail (鱼尾), book title, juan number and folio number. Text sits inside a printed frame (边栏) and between column rules (界栏). Two kinds of spread image are common, and they are geometrically opposite:

- A **leaf image**, where a whole folio is scanned flat or unfolded, has the 版心 in the centre. The right half is the front half-leaf (前半叶, read first), and the left half is the back half-leaf (后半叶). The 版心 can be cropped as its own strip and OCR'd for citation data.
- An **opening**, a photograph of a bound volume lying open, has the binding gutter in the centre. In a thread-bound book the folds are at the outer edges, so each page shows only half of a 版心, split through its characters. The right page is the back half-leaf of one folio and the left page is the front half-leaf of the next. The 版心 strip is not reliably recoverable from openings.

The frame and rules help and hurt. Tesseract tends to read ruled lines as characters (一, 丨, 口) or to merge neighbouring columns across them, so rules are removed in the binarized derivative. Neural engines mostly cope with them, so rules stay in the master. Their positions are also the cheapest column segmentation to produce, so they are recorded as layout hints.

**Manuscripts (pre-modern handwritten).** No printed frame is guaranteed, although some manuscripts use ruled paper. Strokes vary in width and pressure, so binarization must be gentler, and rule removal only runs where rules are actually found.

**Modern handwritten reproductions (post-1930).** Mimeographs (油印本) and lithographic or offset reproductions of handwritten copy (石印, 影印手稿) break the assumptions above in four ways:

- They are printed on both sides of thin, acidic wood-pulp paper that browns heavily, so the reverse side shows through as faint mirrored text. Traditional folios are printed on one side only and rarely have this problem.
- Writing direction varies. Many are vertical right-to-left, horizontal left-to-right became common especially after the 1950s, and some volumes mix both.
- There are no frames or 版心. Pages are usually single, with Western page numbers.
- Mimeograph ink, pushed through a wax stencil, produces grainy, uneven strokes and blotchy fills. Strong denoising eats thin handwritten strokes, and small-window local thresholding breaks strokes into dots.

Show-through (light passing through thin paper) and bleed-through (ink physically soaking through) both appear as faint, mirrored text. With only one side of the leaf available, the pipeline can only separate it by intensity: after background normalization, recto ink is dark and show-through is mid-grey, so a white-point adjustment pushes the mid-grey to paper white. The risk is faint genuine strokes, which is why the white point is calibrated rather than guessed. A more accurate technique registers the mirrored reverse page onto the front and subtracts it, but it requires both sides paired and precisely aligned, and it is outside this methodology's default path.

Classification is per volume, because volumes are usually homogeneous and per-page classification is noisy. Real batches still contain mixed volumes, such as a modern reprint with a facsimile section, so the volume configuration can override the class for page ranges. The automatic classifier's opinion is logged on every page, and where it disagrees with the declared class the page is flagged. That is how undeclared mixed volumes surface.

### Why every parameter is measured, not eyeballed

Each stage has parameters: color thresholds, background kernel size, denoising strength, the show-through white point, the local-threshold window and sensitivity, and the minimum length of a ruled line. Defaults tuned on one collection quietly degrade another, and visual inspection is a poor judge. A binarized page that looks crisp can have thickened strokes that merge adjacent components of a character.

The methodology therefore tunes parameters by **character error rate (CER)** on a small hand-transcribed calibration set, per document class and per unusual volume, and always includes a **no-pre-processing baseline**. If pre-processing does not beat the baseline for a given engine, the correct decision is to skip it for that engine. That is a valid result, not a failure.

CER needs a decision about what counts as an error. Whether 黃 versus 黄, or two forms of the same 异体字, is an error depends on whether you are building a diplomatic transcription or a normalized reading text. Decide this once per project and apply the same normalization to ground truth and OCR output before measuring. Otherwise, parameter choices end up being optimized for a policy question rather than for image quality.

At batch scale nobody has ground truth, so automated per-page checks catch pages where something went wrong (a blown threshold, a failed split, a large skew) and route them to manual review.

### The pipeline at a glance

```mermaid
flowchart TD
    A[PDF or image files] --> B[Inspect and extract page images]
    B --> C[Classify volume, apply overrides]
    C --> D{Colour page?}
    D -- yes --> E[Separate red ink]
    D -- no --> F
    E --> F[Convert to grayscale]
    F --> G[Detect direction, deskew]
    G --> H{Spread?}
    H -- yes --> I[Split: leaf or opening]
    H -- no --> J
    I --> J[Crop to frame or content, extract 版心]
    J --> K[Normalize background and contrast, denoise]
    K --> L{Modern class?}
    L -- yes --> M[Suppress show-through]
    L -- no --> N
    M --> N[Grayscale master]
    N --> O[Binarize, remove rules, despeckle]
    O --> P[Binarized derivative]
    N --> Q[QA checks]
    P --> Q
    Q -- flagged --> R[Manual review]
```

Already-bilevel sources skip the color, normalization and binarization stages. They go through deskewing, splitting, cropping, rule removal and despeckling only, and they are flagged so nothing else is expected from them.

## Stages, files and settings

### Pipeline stages by document class

| Stage                                | Traditional print      | Manuscript               | Modern handwritten      | Already-bilevel source |
| ------------------------------------ | ---------------------- | ------------------------ | ----------------------- | ---------------------- |
| Inspect and extract                  | yes                    | yes                      | yes                     | yes                    |
| Red separation                       | color pages            | color pages              | color pages, if enabled | no                     |
| Grayscale conversion                 | yes                    | yes                      | yes                     | no                     |
| Direction detection                  | declared (vertical)    | declared (vertical)      | auto or declared        | auto or declared       |
| Deskew                               | yes                    | yes                      | yes                     | yes                    |
| Spread split                         | leaf or opening        | leaf or opening          | usually single          | per spread setting     |
| Frame crop                           | frame, else content    | content, frame if found  | content                 | frame, else content    |
| 版心 extraction                        | leaf spreads           | leaf spreads, if present | no                      | leaf spreads           |
| Background normalization and denoise | yes                    | yes                      | yes                     | no                     |
| Show-through suppression             | no                     | no                       | yes                     | no                     |
| Binarization                         | if any engine needs it | if any engine needs it   | if any engine needs it  | already bilevel        |
| Rule removal                         | yes                    | if rules found           | no                      | if rules found         |
| Despeckle                            | yes                    | yes                      | yes                     | yes                    |
| QA checks                            | yes                    | yes                      | yes                     | yes                    |

### Page bundle layout

```text
${AGENT_ARTIFACTS_DIR}/cjk-ocr-preprocessing/<volume>/
  volume.yaml
  raw/                         extracted or rasterized page images, never modified
    images.tsv                 `pdfimages -list` table (PDF sources)
    fallback.txt               pages rasterized instead of extracted (PDF sources)
    inventory.json             page, file, source file, hash, resolution (image sources)
  pages/<PPP>-<position>/      position: r, l, or s
    master.tif                 grayscale master
    bilevel.tif                binarized derivative (if produced)
    red.png                    red-ink layer (color pages only)
    banxin.tif                 版心 strip (leaf spreads, one per spread, stored with the r half)
    layout.json                geometry and layout hints
    provenance.json            inputs, parameters, versions
    qa.json                    flags and measurements
  pdf/
    <volume>.pdf               masters; a text layer with --ocr, raw pages after illustrated ones with --scans
    <volume>.txt               OCR text (with --ocr)
    <volume>.json              page manifest, OCR settings, tool versions
  calibration/
    truth/<PPP>-<position>.txt
    runs/<run-id>/             per-variant outputs and OCR text
    results.csv                run-id, variant, page, engine, CER
```

`layout.json` fields:

| Field                | Type                                            | Description                                                     |
| -------------------- | ----------------------------------------------- | --------------------------------------------------------------- |
| `page`               | int                                             | Page number from the source                                     |
| `position`           | `r` \| `l` \| `s`                               | Position in the source image                                    |
| `reading_order`      | int                                             | Order within the source image, 1-based                          |
| `half_leaf`          | `front` \| `back` \| `null`                     | Traditional half-leaf, where known                              |
| `class`              | string                                          | Effective document class for this page                          |
| `split_kind`         | `leaf` \| `opening` \| `midline` \| `none`      | How the spread was split                                        |
| `direction`          | `vertical_rtl` \| `horizontal_ltr` \| `unknown` | Effective writing direction                                     |
| `skew_deg`           | float                                           | Rotation applied                                                |
| `crop_box`           | [x0, y0, x1, y1]                                | Crop in deskewed source coordinates                             |
| `banxin_box`         | [x0, y0, x1, y1] \| `null`                      | 版心 crop in deskewed spread coordinates                          |
| `rules_x`, `rules_y` | int[]                                           | Rule positions in master coordinates                            |
| `char_height_px`     | float                                           | Measured or configured character height                         |
| `scale`              | float                                           | Upscaling applied to the binarized derivative, 1.0 if none      |
| `deskew`             | bool                                            | `false` when `skew.max_angle` is 0 and the page was not rotated |

### Volume configuration file

`volume.yaml`:

| Key               | Values                                                      | Default                                                          | Description                                                                                                          |
| ----------------- | ----------------------------------------------------------- | ---------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `volume`          | string                                                      | required                                                         | Volume identifier, used in paths                                                                                     |
| `source`          | path                                                        | required                                                         | Source PDF or image directory                                                                                        |
| `class`           | `traditional_print` \| `manuscript` \| `modern_handwritten` | required                                                         | Default class for the volume                                                                                         |
| `spread`          | `auto` \| `leaf` \| `opening` \| `single`                   | `auto`                                                           | Spread type                                                                                                          |
| `direction`       | `auto` \| `vertical_rtl` \| `horizontal_ltr`                | `vertical_rtl` for traditional and manuscript, `auto` for modern | Writing direction                                                                                                    |
| `red_separation`  | bool                                                        | `true`                                                           | Run red separation on color pages                                                                                    |
| `overrides`       | list                                                        | `[]`                                                             | Entries with `pages` (e.g. `"57"` or `"1-12"`) and any of `class`, `spread`, `direction`, `red_separation`, `params` |
| `params`          | map                                                         | class defaults                                                   | Parameter overrides, keys as in [Default parameters by class](#default-parameters-by-class)                          |
| `bilevel`         | bool                                                        | `false`                                                          | Produce the binarized derivative                                                                                     |
| `ocr_lang`        | string                                                      | `chi_tra_vert`                                                   | Tesseract language for the assembled PDF's text layer                                                                |
| `calibration_run` | string                                                      | `null`                                                           | Identifier of the run that produced `params`                                                                         |

Later `overrides` entries take precedence over earlier ones, and all overrides take precedence over volume-level keys.

### Default parameters by class

These are starting values, to be replaced by calibrated values.

| Parameter                  | Traditional print | Manuscript | Modern handwritten |
| -------------------------- | ----------------- | ---------- | ------------------ |
| `red.a_min`                | 150               | 150        | 150                |
| `red.b_min`                | 135               | 135        | 135                |
| `red.l_min`                | 60                | 60         | 60                 |
| `gray_mode`                | `best`            | `best`     | `best`             |
| `skew.max_angle`           | 3.0               | 3.0        | 3.0                |
| `skew.step`                | 0.1               | 0.1        | 0.1                |
| `spread.min_ratio`         | 1.2               | 1.2        | 1.2                |
| `denoise.strength`         | 5                 | 4          | 3                  |
| `background.kernel_factor` | 0.5               | 0.5        | 0.5                |
| `stretch.low_pct`          | 0.5               | 0.5        | 0.5                |
| `show_through.white_point` | n/a               | n/a        | 215                |
| `sauvola.window_factor`    | 1.5               | 1.5        | 2.0                |
| `sauvola.k`                | 0.2               | 0.15       | 0.15               |
| `rules.length_factor`      | 3.0               | 3.0        | n/a                |
| `despeckle.factor`         | 0.06              | 0.05       | 0.04               |
| `char_height_px`           | measured          | measured   | measured           |

Factors are multiplied by the character height in pixels. Lab values use OpenCV's 8-bit encoding, where `a*` and `b*` are offset by 128.

### QA flags

| Flag                     | Condition                                                                                       |
| ------------------------ | ----------------------------------------------------------------------------------------------- |
| `bilevel_source`         | Source image has two or fewer distinct values                                                   |
| `extraction_fallback`    | Page was rasterized instead of extracted                                                        |
| `low_resolution`         | Character height below 30 px                                                                    |
| `class_mismatch`         | Classifier signals disagree with the effective class                                            |
| `red_overlap`            | Red-ink overlap with dark ink above 0.15                                                        |
| `large_skew`             | Absolute skew above 2.0°, or within one step of `skew.max_angle`; never with `skew.max_angle` 0 |
| `direction_mismatch`     | Detected direction differs from declared direction                                              |
| `split_midline_fallback` | Spread split at the image centre because neither 版心 nor gutter was found                        |
| `split_kind_mismatch`    | Detected split kind differs from declared spread type                                           |
| `no_frame`               | Traditional print page where no frame was found                                                 |
| `crop_ratio`             | Cropped area outside 0.40–0.97 of the half-page area                                            |
| `ink_coverage`           | Black-pixel share of the binarized derivative outside 0.03–0.35                                 |
| `char_height_unknown`    | Character height could not be measured and is not configured                                    |
| `dpi_unknown`            | Image source without resolution metadata; saved at a placeholder 300 dpi                        |
| `illustration`           | An ink component larger than five character heights in both directions                          |

`class_mismatch` depends on an automatic classifier, which `prep.py` does not have yet, so `pipeline.py` does not evaluate it.

### Storage formats

| Artifact             | Format                                           | Compression   |
| -------------------- | ------------------------------------------------ | ------------- |
| Raw extracted images | As extracted (`jpg`, `jp2`, `tif`, `png`, `pbm`) | Unchanged     |
| Grayscale master     | TIFF, 8-bit grayscale, with DPI                  | LZW           |
| Binarized derivative | TIFF, 1-bit, with DPI                            | CCITT Group 4 |
| Red-ink layer        | PNG, 8-bit grayscale                             | Deflate       |
| 版心 strip             | TIFF, 8-bit grayscale                            | LZW           |
| Metadata             | JSON, UTF-8                                      | n/a           |

No intermediate or output image is ever written as JPEG. Source files are never modified.

### Provenance record

`provenance.json` fields:

| Field                          | Description                                                                                                                                                    |
| ------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `source_file`, `source_sha256` | Source path and hash                                                                                                                                           |
| `source_page`, `source_image`  | Page number and `pdfimages` image counter, or source image filename                                                                                            |
| `extraction`                   | `pdfimages` or `pdftoppm`, with `enc`, `bpc`, `x_ppi`, `y_ppi` from `pdfimages -list`; or `import`, with the source file, TIFF frame, file hash and resolution |
| `dpi`                          | Resolution the bundle's images were saved at, which `assemble.py` lays pages out by: the source's, raised to 70 where lower, since Tesseract rejects less      |
| `dpi_source`                   | The source's resolution, from `extraction` or the image placeholder                                                                                            |
| `params_override`              | Parameters set with `pipeline.py --params` for this run, such as a calibration variant                                                                         |
| `pipeline_version`             | Version or commit of the pipeline code; `pipeline.py` records a hash of its scripts                                                                            |
| `tool_versions`                | OpenCV, scikit-image, NumPy, Pillow, poppler, and OCR engine versions                                                                                          |
| `lock_sha256`                  | SHA-256 of `uv.lock`, which pins the Python dependency versions                                                                                                |
| `config_hash`                  | Hash of the effective merged configuration for this page                                                                                                       |
| `params`                       | Effective parameters for this page                                                                                                                             |
| `stages`                       | Stages run, in order, with timestamps                                                                                                                          |
| `manual_steps`                 | Manual interventions, such as ScanTailor Advanced corrections                                                                                                  |

### Reference implementation

`scripts/prep.py` contains the stage functions the pipeline runs:

| Function                                                              | Returns                                                          |
| --------------------------------------------------------------------- | ---------------------------------------------------------------- |
| `load_image(path)`                                                    | 8-bit image, alpha removed                                       |
| `is_colour(img)`, `is_bilevel(img)`                                   | bool                                                             |
| `separate_red(bgr, a_min=150, b_min=135, l_min=60, inpaint_radius=3)` | `(cleaned_bgr, red_layer, overlap)`                              |
| `to_gray(bgr, mode="best")`                                           | grayscale image; `mode` is `best`, `luminance`, `red` or `green` |
| `rough_ink(gray)`                                                     | Otsu ink mask, ink = 255                                         |
| `estimate_char_height(ink)`                                           | float or `None`                                                  |
| `profile_score(ink, axis)`                                            | normalized projection-profile variance                           |
| `estimate_skew(gray, direction="auto", max_angle=3.0, step=0.1)`      | `(angle, direction)`                                             |
| `rotate(img, angle, border_value=None)`                               | rotated image, edge-replicated unless `border_value` is set      |
| `find_lines(ink, min_len_ratio=0.5)`                                  | `(vertical_xs, horizontal_ys)`                                   |
| `is_spread(img, min_ratio=1.2)`                                       | bool                                                             |
| `find_split(gray, band=0.2)`                                          | `(x, kind, banxin_pair)`                                         |
| `frame_bbox(ink, min_len_ratio=0.5, margin=10)`                       | box or `None`                                                    |
| `content_bbox(ink, margin=20)`                                        | box or `None`                                                    |
| `denoise(gray, strength)`                                             | grayscale image                                                  |
| `normalize_background(gray, kernel)`                                  | grayscale image                                                  |
| `stretch(gray, low_pct=0.5)`                                          | grayscale image                                                  |
| `suppress_show_through(gray, white_point)`                            | grayscale image                                                  |
| `binarize(master, char_h, window_factor=1.5, k=0.2)`                  | bilevel image, ink = 0                                           |
| `remove_rules(bw, char_h, length_factor=3.0)`                         | `(bilevel, rule_mask)`                                           |
| `despeckle(bw, char_h, factor=0.06)`                                  | bilevel image                                                    |
| `save_gray(path, gray, dpi)`, `save_bilevel(path, bw, dpi)`           | n/a                                                              |
| `cer(reference, hypothesis)`                                          | float                                                            |

Five scripts under `scripts/` drive the stage functions over a volume. Run the Python ones with `uv run --project scripts`, which uses the environment pinned by `scripts/uv.lock`:

| Command                                                                                                   | Does                                                                                                                                      |
| --------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| `extract.bash VOLUME_DIR PDF`                                                                             | Extracts or rasterizes every page of a PDF into `VOLUME_DIR/raw/`, with `images.tsv` and `fallback.txt`                                   |
| `import.py SOURCE_DIR VOLUME_DIR`                                                                         | Copies a directory of page images into `VOLUME_DIR/raw/`, splitting multi-page TIFFs, with `inventory.json`                               |
| `survey.py VOLUME_DIR`                                                                                    | Writes a contact sheet of the raw pages to `VOLUME_DIR/survey/contact.png` and prints per-page measurements for classification            |
| `pipeline.py VOLUME_DIR/volume.yaml [--pages R] [--params KEY=VALUE ...] [--out DIR]`                     | Runs every stage on the pages, all or the ranges in `R` (e.g. `1-12,57`), and writes their bundles                                        |
| `assemble.py VOLUME_DIR/volume.yaml [--ocr [--lang L] [--psm N]] [--scans] [--title T] [--allow-missing]` | Assembles the masters into a PDF; on request, an OCR text layer and the raw pages after illustrated ones; fails on pages without a master |

The volume is named after `VOLUME_DIR`. `pipeline.py` prints each bundle it writes with its flags, one per line, and reports on stderr how many pages it processed. `--params` overrides the effective parameters of every page it processes, and `--out` writes the bundles somewhere other than `VOLUME_DIR/pages/`, which together let a calibration variant run beside the volume's own bundles.

### Status

As of 2026-09-24, the stage functions have been tested on synthetic pages: a yellowed woodblock-style leaf with frame, column rules, 版心, a red seal, noise and a 1.5° skew; a browned modern horizontal page with mirrored show-through and a −0.8° skew; a photographed opening with a gutter shadow; and red, purple, paper and foxing color samples.

They have been run on one real volume: a 49-page PDF of a 1938 Japanese letterpress manual, set vertically in kanji with katakana, without frames or red ink, with photographs on most pages, and scanned at about 1024 px per page height, which gives characters of 13 to 22 px. That run exercised extraction, grayscale conversion, deskewing, content cropping, the master and the binarized derivative, and it produced the flattened-background skew search, the `illustration` flag and the `bilevel` key described above. It did not exercise red separation, spread splitting, 版心 extraction, frame cropping, rule removal or show-through suppression, and it had no ground truth, so no parameters were calibrated.

Tested versions: Python 3.14.7, OpenCV 5.0.0, scikit-image 0.26.0, Pillow 12.3.0, NumPy 2.5.3, rapidfuzz 3.14.6, PyYAML 6.0.3, poppler 26.09.0, Tesseract 5.5.3. Moving from OpenCV 4.13.0, NumPy 2.4.4 and Pillow 12.1.1 to these versions left every skew angle and every QA flag of the real volume unchanged and every text-only master identical, but moved the measured character height by 0.5 to 2 px on 8 photograph pages, which changes their masters and derivatives. Default parameters and QA thresholds are starting values that have not yet been validated against ground truth. Revise this section after the first calibration run on real material.

A second real volume followed: a 247-page PDF of the 1934 Aikijujutsu Densho, pen handwriting reproduced in print (`modern_handwritten`), vertical, with about 200 pages of line drawings, show-through from the reverse on most pages, red seals on its colophon, and pages about 730 px tall. It ran show-through suppression and red separation on real material for the first time: the default white point of 215 removed the mirrored drawings and kept every line, and red separation found the seals on the one page that had any. It also found four faults, fixed since: the skew search locked onto the drawings' hakama stripes and limbs and rotated 31 straight pages by up to 3° (the same failure as on the first volume's photographs), which `skew.max_angle: 0` now turns off per page; pages whose character height could not be measured had no master and were silently left out of the PDF, which `assemble.py` now refuses; `red.png` cut off seals outside the text block, which the crop now takes in; and resolutions below 70 dpi drew a Tesseract warning on every page, which a 70 dpi floor removes. Tesseract `jpn_vert` read the handwriting as noise. Open: a skew search that ignores drawings and photographs, rather than a per-page switch.

`extract.bash`, `import.py`, `pipeline.py` and `assemble.py` implement extraction, image import, the YAML configuration loader, the per-page stages, the page-bundle writer and PDF reassembly. Image import, `--params` and `--out` have been tested on a small fixture only: a JPEG with resolution metadata, a PNG without, and a two-page TIFF. Reassembly was tested on both volumes with img2pdf 0.6.3, OCRmyPDF 17.12.1 and pikepdf 10.13.0: masters kept pixel for pixel, raw pages kept byte for byte, though not the ICC colour profile a source PDF attached to them. The per-stage command-line interface, the automatic classifier behind `class_mismatch`, and a Nix flake packaging are designed here but not yet built.
