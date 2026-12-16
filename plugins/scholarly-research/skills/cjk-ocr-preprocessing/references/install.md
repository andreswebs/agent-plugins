# Installation

The Python side installs itself from the lock. What the lock cannot hold are
the command-line tools the scripts call and Tesseract's language data; those
come from Homebrew, with uv doing the rest.

## What each piece is for

| Piece                                                                              | Used by                                       | Source                        |
| ---------------------------------------------------------------------------------- | --------------------------------------------- | ----------------------------- |
| uv                                                                                 | every Python script                           | Homebrew, or its installer    |
| Python 3.12 or later                                                               | every Python script                           | uv                            |
| NumPy, OpenCV, scikit-image, Pillow, rapidfuzz, PyYAML, img2pdf, OCRmyPDF, pikepdf | the scripts                                   | `scripts/uv.lock`, through uv |
| poppler (`pdfinfo`, `pdfimages`, `pdftoppm`, `pdftotext`)                          | `extract.bash`, inspection, checks            | Homebrew                      |
| Tesseract                                                                          | `assemble.py` (through OCRmyPDF), calibration | Homebrew                      |
| Tesseract language data                                                            | the text layer and calibration                | Homebrew, or `tessdata_best`  |
| qpdf                                                                               | checking the assembled PDF                    | Homebrew                      |
| jq                                                                                 | counting flags                                | Homebrew                      |
| A Noto CJK font                                                                    | drawing the text layer's glyphs (optional)    | Homebrew cask                 |
| shellcheck, shfmt                                                                  | changing `extract.bash`                       | Homebrew                      |
| ruff, ty, pyright                                                                  | changing the Python scripts                   | `uvx`, nothing to install     |

Ghostscript is not needed. OCRmyPDF only reaches for it when writing PDF/A,
and `assemble.py` writes plain PDF.

## Homebrew

```sh
brew install uv poppler tesseract tesseract-lang qpdf jq
```

`tesseract-lang` installs every language Tesseract has, from the standard
`tessdata` set, into `$(brew --prefix)/share/tessdata`, including
`chi_tra_vert`, `chi_sim_vert` and `jpn_vert`.

Optional, for a text layer that shows glyphs when highlighted:

```sh
brew install --cask font-noto-sans-cjk
```

Only for changing `extract.bash`:

```sh
brew install shellcheck shfmt
```

## The Python environment

From the caller's project root:

```sh
uv sync --project "${SKILL_DIR}/scripts"
```

uv reads `scripts/.python-version` for the interpreter and downloads it when
no matching Python is installed, so no separate Python install is needed. To
fetch it ahead of time, run `uv python install 3.14`. The environment lands in
`scripts/.venv`, which records absolute paths: after moving the skill, delete
`.venv` and sync again.

The lock is portable. It holds no machine paths and resolves for macOS, Linux
and Windows, so the same command gives the same versions anywhere.

For changing the scripts, run the checkers without installing them:

```sh
SCRIPTS="${SKILL_DIR}/scripts"
uvx ruff check "${SCRIPTS}"/*.py
uvx ty check --python "${SCRIPTS}/.venv" "${SCRIPTS}"/*.py
cat >"${PYRIGHT_DIR}/pyrightconfig.json" <<EOF
{"typeCheckingMode": "strict", "extraPaths": ["${SCRIPTS}"],
 "venvPath": "${SCRIPTS}", "venv": ".venv", "pythonVersion": "3.14"}
EOF
uvx pyright -p "${PYRIGHT_DIR}/pyrightconfig.json" --stats "${SCRIPTS}"/*.py
```

`PYRIGHT_DIR` is any scratch directory, which keeps the config out of the
skill. Name the files on the command line and check that `--stats` counts
them: an absolute path in the config's `include` is ignored, and pyright then
reports 0 errors having checked nothing.

## Variants

### uv without Homebrew

```sh
curl -LsSf https://astral.sh/uv/install.sh | sh
```

### Language data from `tessdata_best`

`tesseract-lang` gives the standard models. The `tessdata_best` models are
slower and more accurate, which matters when calibrating. Download only the
languages needed into the same directory:

```sh
TESSDATA_DIR="$(brew --prefix)/share/tessdata"
for LANG_NAME in chi_tra_vert jpn_vert; do
  curl -fL -o "${TESSDATA_DIR}/${LANG_NAME}.traineddata" \
    "https://github.com/tesseract-ocr/tessdata_best/raw/main/${LANG_NAME}.traineddata"
done
```

This replaces the `tesseract-lang` file of the same name. Record which set a
run used, since CER differs between `tessdata`, `tessdata_best` and
`tessdata_fast`.

## Checking the installation

```sh
command -v pdfinfo pdfimages pdftoppm pdftotext tesseract qpdf jq uv
tesseract --list-langs | grep -E '^(chi_tra_vert|chi_sim_vert|jpn_vert)$'
uv run --project "${SKILL_DIR}/scripts" python -c "import cv2, ocrmypdf, img2pdf, pikepdf"
```

Each tool prints its path, the languages list the ones the volume needs, and
the import prints nothing.
