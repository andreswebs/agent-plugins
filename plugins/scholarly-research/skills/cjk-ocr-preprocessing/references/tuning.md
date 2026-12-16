# Tuning the stages

`pipeline.py` runs every stage with the class defaults. Read this when a pilot page looks wrong or a flag group points at a stage. Each section says what the stage does, what to look at, and which parameter moves the result.

A change goes into `volume.yaml`: under `params` for the whole volume, or under an `overrides` entry's `params` for a page range. Parameter names and defaults are in [Default parameters by class](methodology.md#default-parameters-by-class). Rerun only the affected pages:

```bash
uv run --project "${SKILL_DIR}/scripts" python "${SKILL_DIR}/scripts/pipeline.py" \
  "${VOLUME_DIR}/volume.yaml" --pages "${PAGES}"
```

## Triage

`prep.load_image` normalizes 16-bit and alpha-channel images to 8-bit. A page with two or fewer distinct values is an already-bilevel source (`bilevel_source`): it skips colour, normalization and binarization, and goes through geometry, rule removal and despeckling only.

`prep.is_colour` tests HSV saturation, which is noisy on dark pixels. It reports JPEG-compressed black-and-white scans and pages with photographs as colour, so do not decide red separation from it. Measure Lab `a*` instead:

```python
lab = cv2.cvtColor(prep.load_image(path), cv2.COLOR_BGR2LAB)
print(np.percentile(lab[..., 1], 99.9))   # below red.a_min on every page: set red_separation: false
```

## Red ink

Parameters: `red.a_min`, `red.b_min`, `red.l_min`; volume key `red_separation`.

Red is separated in Lab: `a*` above `a_min` is red, and `b*` above `b_min` keeps purple aniline inks, which are as high on `a*`, out of it. The red layer is saved as `red.png`, cropped with the page, whose crop widens to take in every red mark so that a seal outside the text block stays whole; red is filled with the surrounding paper colour in the page that goes on. `red_overlap` fires when more than 0.15 of the red touches dark ink: a seal or annotation sits on text, and the page needs a human look.

Check the thresholds on two or three pages with seals or annotations before running the whole volume.

| Symptom                            | Change                          |
| ---------------------------------- | ------------------------------- |
| Faded red is missed                | Lower `red.a_min` in steps of 5 |
| Brown stains or foxing are removed | Raise `red.a_min`               |
| Purple main text partly disappears | Raise `red.b_min`               |

## Grayscale

Parameter: `gray_mode`.

`best` compares luminance, the red channel and the green channel, and keeps the one with the widest ink-to-paper separation; on yellowed paper that is usually the red channel. Use `luminance` when red ink is kept in the main image on purpose, since the red channel turns red ink nearly white.

## Direction and skew

Parameters: `skew.max_angle`, `skew.step`; volume key `direction`.

The skew search covers `max_angle` either way in `step` increments, on a copy of the page with its background flattened; the page itself is then rotated by the angle found. Declare the direction whenever the volume's text runs one way: `auto` misreads pages of uniformly vertical text as horizontal, and grid-aligned woodblock text has rows as well as columns.

- `large_skew` (above 2.0°, or within one step of the limit): look at the raw page against a vertical grid first. A straight page means the search locked onto lines that are not text, such as the stripes and limbs of line drawings or the edges of photographs; give it `skew.max_angle: 0`, which turns deskewing off for the page, records `deskew: false` in `layout.json`, and raises no `large_skew`. A page tilted past the search, or photographed at an angle, needs a perspective correction the pipeline does not do; correct it in ScanTailor Advanced.
- `direction_mismatch` where the text visibly runs as declared: the detector's opinion is wrong; accept it.
- Do not mask photographs before the search. With less ink on the page, the Otsu threshold inside it falls into the paper's shading and the scan shadow at the binding edge becomes the "ink".

## Spreads

Parameters: `spread.min_ratio`; volume key `spread`.

A page wider than tall by `min_ratio` is a spread, unless the volume says `single`; never split single pages, since the search finds a gutter between two text columns. `find_split` returns `leaf` (a double line pair near the centre, the 版心), `opening` (a gutter shadow) or `midline` (neither, flagged `split_midline_fallback`). A declared `leaf` or `opening` wins over the detector, which is then flagged `split_kind_mismatch`.

Reading order: for vertical right-to-left text the right half comes first. In a `leaf`, the right half is the front half-leaf (前半叶); in an `opening`, the right page is the back half-leaf of the earlier folio.

## Crop and 版心

Each half is cropped to its printed frame, or to the bounding box of its content where there is none; `traditional_print` pages without a frame are flagged `no_frame`. A leaf spread's 版心 is cut from the deskewed spread between the `find_split` line pair and saved as `banxin.tif` with the right half.

- `no_frame` on every page of a book printed without frames is a property of the book. Accept it; changing the class to silence it also changes denoise, Sauvola and despeckle defaults.
- `crop_ratio` low on sparse pages (title pages, epigraphs) is expected. High, near the whole page, usually means specks or edge shadow along the border were kept as content; nothing is lost for OCR.

## Character height

Parameter: `char_height_px`.

Measured on the cropped page from roughly square connected components. Reliable on regular print, less so on cursive hands, and on pages with photographs their texture contributes components too, so check the value against the text by eye. When it is `None` (`char_height_unknown`), the page gets no master and cannot be assembled: set `char_height_px` from the page's glyphs, or, for a page with no text of its own, the volume's median. Set it too when the value is implausible. Below 30 px the page is flagged `low_resolution`; below 20 px it will OCR poorly whatever is done.

## Grayscale master

Parameters: `denoise.strength`, `background.kernel_factor`, `stretch.low_pct`.

The master is denoised, divided by an estimate of the paper (the page morphologically closed with a kernel of `kernel_factor` character heights), and stretched so the darkest `low_pct` percent of pixels are black.

| Symptom                           | Change                                                               |
| --------------------------------- | -------------------------------------------------------------------- |
| Large dark stains survive         | Raise `background.kernel_factor`                                     |
| Thick strokes turn hollow or grey | Raise `background.kernel_factor`; it must exceed the thickest stroke |
| Thin strokes erode                | Lower `denoise.strength`, down to 0 for mimeographs                  |
| Faded text stays faint            | Raise `stretch.low_pct`                                              |

Photographs come out flattened to faint outlines: normalization treats them as paper. That is expected, since the master is an OCR input; `assemble.py --scans` places the raw image after every page flagged `illustration`.

## Show-through

Parameter: `show_through.white_point` (`modern_handwritten` only).

Everything at or above the white point becomes paper, and the rest is stretched to match. Start at 215 and tune between 190 and 235 by calibration: lower values remove more show-through and more faint genuine ink. When show-through is as dark as the ink, as with heavy bleed-through, intensity cannot separate them; flag the volume, and see the two-sided registration approach in [How the physical book shapes the pipeline](methodology.md#how-the-physical-book-shapes-the-pipeline).

## Binarized derivative

Parameters: `sauvola.window_factor`, `sauvola.k`, `rules.length_factor`, `despeckle.factor`; volume key `bilevel`.

Produced only with `bilevel: true`. Sauvola thresholding uses a window of `window_factor` character heights; rules longer than `length_factor` character heights are removed where rules were found (never for `modern_handwritten`); specks under `factor` times the character height squared are removed. Under 30 px the master is upscaled 2x with cubic interpolation first, and `layout.json` records the scale.

| Symptom                                      | Change                                                            |
| -------------------------------------------- | ----------------------------------------------------------------- |
| Grainy strokes break into dots (mimeographs) | `sauvola.window_factor` 2.0, `sauvola.k` 0.15                     |
| Strokes thicken and merge                    | Raise `sauvola.k`                                                 |
| Long strokes cut where a rule crossed        | Expected; a thin gap remains where a rule crossed a stroke        |
| Red punctuation dots or 点 strokes vanish     | Lower `despeckle.factor`                                          |
| `ink_coverage` outside 0.03 to 0.35          | The threshold collapsed; check `char_height_px`, then `sauvola.k` |

`ink_coverage` on covers and tables of contents describes the page, not the threshold.
