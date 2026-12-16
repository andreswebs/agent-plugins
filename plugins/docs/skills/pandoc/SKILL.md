---
name: pandoc
description: Convert documents between formats with pandoc — Markdown, DOCX, PDF, HTML, LaTeX, EPUB, RST, ODT, RTF. Use when the user wants to convert, export, or generate a document in a different format; prepare Markdown for Google Docs or Word; produce a styled PDF or HTML; render Mermaid diagrams embedded in Markdown; or troubleshoot formatting issues like collapsed lists, broken tables, or Unicode failures in PDFs — even if they do not explicitly say "pandoc".
---

# Pandoc

Official documentation: <https://pandoc.org/MANUAL.html>

## When To Use This Skill

Use this skill for any document format conversion that involves Markdown, DOCX, PDF, HTML, LaTeX, EPUB, ODT, or RTF. Pandoc is the right tool when the user wants high-fidelity conversion (preserving headings, lists, tables, code blocks, links).

**Pick the right section:**

| User intent                         | Go to                                                             |
| ----------------------------------- | ----------------------------------------------------------------- |
| Markdown → Word for editing/sharing | [Markdown to Word](#markdown-to-word-docx)                        |
| Markdown → PDF (LaTeX available)    | [Markdown to PDF](#markdown-to-pdf)                               |
| Markdown → PDF (no LaTeX)           | [PDF without LaTeX](#pdf-without-latex-weasyprint-or-browser)      |
| Markdown contains Mermaid diagrams  | [Mermaid Diagrams](#mermaid-diagrams)                             |
| Markdown → standalone styled HTML   | [Markdown to HTML](#markdown-to-html)                             |
| Word → Markdown (extract content)   | [Word to Markdown](#word-to-markdown)                             |
| Markdown → Google Docs              | [Google Docs Workflow](#google-docs-workflow)                     |
| Output looks broken                 | [Troubleshooting](#troubleshooting)                               |

## Gotchas

- **Always pass `-f gfm` for Markdown → HTML.** Without it, consecutive lines collapse into one paragraph and lists render incorrectly.
- **Pandoc does not install PDF engines.** `pdflatex`, `xelatex`, `lualatex`, `weasyprint`, and `wkhtmltopdf` must be installed separately. Without LaTeX, use the [WeasyPrint path](#pdf-without-latex-weasyprint-or-browser).
- **Unicode in PDFs requires `xelatex` or `lualatex`.** `pdflatex` will fail on box-drawing characters, arrows, emojis, and most non-Latin scripts. (HTML engines like WeasyPrint have no such limit.)
- **LaTeX PDF engines SILENTLY DISCARD raw HTML, including inline `<svg>`.** A document whose figures are inline SVG converts to a clean, valid, *figure-less* PDF with no warning: only the captions survive, sitting under nothing. If the input has raw HTML you need to keep, you must use an HTML engine — see [PDF without LaTeX](#pdf-without-latex-weasyprint-or-browser). This is silent loss, so no exit code reveals it.
- **A PDF conversion exiting `0` is not a verified PDF.** Dropped figures, images cropped at the page margin, and overflowing tables all exit `0`. See [Verifying PDF output](#verifying-pdf-output).
- **Supplying your own CSS? Turn highlighting off.** Pandoc injects inline styles for highlighted code that override your stylesheet. Pass `--syntax-highlighting=none` (pandoc 3.8 and later; older versions use `--no-highlight`, now deprecated) so your theme wins.
- **Running headers and footers take their font from the root element, not from `body`.** WeasyPrint's `@page` margin boxes (`@bottom-right { content: counter(page) }`) inherit from `html`, so a font set only on `body` leaves the footer in the default serif. Set `font-family` on `html`, as the bundled `style.css` does, or on the margin box itself.
- **`--reference-doc` only applies to `.docx` and `.odt` output.** It is silently ignored for PDF/HTML.
- **Paper size defaults to A4 across this skill; set it explicitly.** LaTeX output is US Letter unless you pass `-V papersize=a4`; HTML/WeasyPrint output takes its size from CSS `@page` (the bundled `style.css` sets A4). Switch to US Letter with `-V papersize=letter` (LaTeX) or `@page { size: letter }` (HTML).
- **`-V geometry` and `-V papersize` only affect LaTeX PDF engines.** For HTML engines (WeasyPrint, wkhtmltopdf), set page size and margins with CSS `@page` rules instead; the `-V` values are silently ignored.
- **PDF is output-only.** There is no `-t pdf` reader; PDF is selected by the output filename plus `--pdf-engine`.
- **Pandoc does not render Mermaid natively.** Fenced ```` ```mermaid ```` blocks pass through as code unless a filter rewrites them into image references. See [Mermaid Diagrams](#mermaid-diagrams).

## Common Conversions

### Markdown to Word (.docx)

```sh
# Basic conversion
pandoc input.md -o output.docx

# With table of contents
pandoc input.md --toc -o output.docx

# With custom reference doc (for styling)
pandoc input.md --reference-doc=template.docx -o output.docx

# Standalone with metadata
pandoc input.md -s --metadata title="Document Title" -o output.docx
```

### Markdown to PDF

Requires LaTeX. Pandoc's LaTeX default is US Letter, so pass `-V papersize=a4` for A4 (this skill's default paper size).

```sh
# Basic conversion (uses pdflatex)
pandoc input.md -V papersize=a4 -o output.pdf

# With table of contents and custom margins
pandoc input.md -s --toc --toc-depth=2 -V papersize=a4 -V geometry:margin=2cm -o output.pdf

# Using xelatex (better Unicode support — box drawings, arrows, etc.)
# macOS MacTeX path; on Linux use /usr/local/texlive/<year>/bin/<arch>
TEX_BIN="${TEX_BIN:-/Library/TeX/texbin}"
command -v xelatex >/dev/null || export PATH="${TEX_BIN}:${PATH}"
pandoc input.md --pdf-engine=xelatex -V papersize=a4 -V geometry:margin=2cm -o output.pdf
```

For US Letter, use `-V papersize=letter`.

**PDF Engine Selection:**

| Engine     | Use When                                         |
| ---------- | ------------------------------------------------ |
| `pdflatex` | Default, ASCII content only                      |
| `xelatex`  | Unicode characters (arrows, box-drawing, emojis) |
| `lualatex` | Complex typography, OpenType fonts               |

### Markdown to HTML

**Default:** Always use `-f gfm` for reliable list and line-break handling.

```sh
pandoc -f gfm -s input.md -o output.html
```

**With styling** (uses [assets/style.css](assets/style.css) from this skill — copy or reference it from your working directory):

```sh
pandoc -f gfm -s -c assets/style.css --embed-resources --standalone input.md -o output.html
```

**Variants:**

| Need                                    | Flag                             |
| --------------------------------------- | -------------------------------- |
| Hard line breaks (`\n` → `<br>`)        | `-f markdown+hard_line_breaks`   |
| Strict CommonMark                       | `-f commonmark`                  |
| Self-contained file (inline images/CSS) | `--embed-resources --standalone` |
| Bare fragment to wrap in your own template | omit `-s` (emits body content, no `<head>`) |

### PDF without LaTeX (WeasyPrint or browser)

Two ways to get a PDF when LaTeX is not installed.

**Automated (recommended): pandoc drives WeasyPrint.** A headless HTML PDF engine that honors CSS `@page` (page size, margins, running headers/footers), embeds fonts, and renders gradients and inline SVG. One command, no browser:

```sh
pandoc -f gfm input.md -c assets/style.css \
  -o output.pdf --pdf-engine=weasyprint
```

WeasyPrint takes page size and margins from CSS `@page`, not from `-V papersize`/`-V geometry` (LaTeX-only, silently ignored here). The bundled `assets/style.css` sets `@page { size: A4; margin: 18mm }` with a "Page X of Y" footer at the bottom right; for US Letter change the size to `letter`. Prefer WeasyPrint over `wkhtmltopdf`, whose common patchless build silently drops running headers, footers, and gradients.

macOS library setup (WeasyPrint loads pango/cairo/gobject via ctypes):

- **Preferred:** `brew install weasyprint`. Homebrew wires up the native libs; nothing else is needed.
- **If WeasyPrint came from pip/uv** and you hit `cannot load library 'libgobject-2.0-0'`, the loader is not searching Homebrew's libdir. Export the fallback before running pandoc (dyld only reads it at launch): `export DYLD_FALLBACK_LIBRARY_PATH="$(brew --prefix)/lib"` (use `/usr/local/lib` on Intel).

**Manual: print styled HTML from a browser.** When you want to review in a browser first, generate self-contained HTML and print to PDF (landscape + background graphics for wide content):

```sh
pandoc -f gfm input.md -s --toc --toc-depth=2 \
  -c assets/style.css --embed-resources --standalone \
  -o output.html
```

The bundled [assets/style.css](assets/style.css) includes a `@media print` rule that drops `max-width` so the printed output uses the full page width.

**Expect a flood of harmless WeasyPrint warnings on SVG input.** Every SVG presentation attribute produces one line:

```text
WARNING: Ignored `fill: #666666` at 1:1, unknown property.
```

That is WeasyPrint's CSS parser rejecting SVG attributes it does not model; the figures render correctly. A document with a handful of charts easily emits several hundred lines. Filter with `2>&1 | grep -v 'Ignored '` rather than chasing them. Duplicate-id warnings (`Anchor defined twice: 'patch_1'`) come from several SVGs sharing generated element ids and are equally harmless.

**Figures need two CSS rules or they are cropped, not scaled.** The bundled stylesheet now sets these; if you supply your own, carry them over:

```css
img, svg { display: block; max-width: 100%; height: auto; }
code { word-break: break-all; overflow-wrap: anywhere; }
```

Without the first, an HTML engine renders an image or inline SVG at intrinsic size and clips it at the page margin. This is easy to miss because the left edge still looks right; only the far side of a wide chart disappears. Without the second, long URLs and file paths in code spans overflow the margin.

Performance is better than it looks: a 1.6MB Markdown file with 9 inline SVGs became a 12-page, 840KB PDF in under 4 seconds.

### Verifying PDF output

A conversion exiting `0` proves nothing about the figures. Verify before handing a PDF over, especially with a LaTeX engine (which drops raw HTML) or a wide-figure document (which crops):

```sh
qpdf --show-npages out.pdf                      # plausible page count?
pdftotext out.pdf - | grep -c 'Figure '         # caption count == figure count?
pdftoppm -png -r 60 -f 3 -l 3 out.pdf page      # then LOOK at a figure page
```

The third step is the one that matters and the one people skip. A dropped or clipped figure is invisible in the first two checks: the captions are still there and the page count is still sane.

### Mermaid Diagrams

Pandoc passes ```` ```mermaid ```` blocks through as code, not images. To render them, the bundled Lua filter [scripts/mmdflux-filter.lua](scripts/mmdflux-filter.lua) shells out to [mmdflux](https://github.com/kevinswiber/mmdflux). For the HTML and LaTeX recipes, install steps, and filter env vars, read [references/mermaid.md](references/mermaid.md).

### Word to Markdown

```sh
# Extract markdown from docx
pandoc input.docx -o output.md

# With ATX-style headers (# syntax). Setext is the default alternative.
pandoc input.docx --markdown-headings=atx -o output.md
```

## Useful Options

| Option                    | Description                                    |
| ------------------------- | ---------------------------------------------- |
| `-s` / `--standalone`     | Produce standalone document with header/footer |
| `--toc`                   | Generate table of contents                     |
| `--toc-depth=N`           | TOC depth (default: 3)                         |
| `-V key=value`            | Set template variable                          |
| `--metadata key=value`    | Set metadata field                             |
| `--reference-doc=FILE`    | Use FILE for styling (docx/odt only)           |
| `--template=FILE`         | Use custom template                            |
| `--highlight-style=STYLE` | Syntax highlighting (pygments, tango, etc.)    |
| `--number-sections`       | Number section headings                        |
| `-f FORMAT`               | Input format (if not auto-detected)            |
| `-t FORMAT`               | Output format (if not auto-detected)           |

## Format Identifiers

> PDF is not a pandoc format identifier; produce PDF by writing to a `.pdf` filename and selecting `--pdf-engine` (see [Markdown to PDF](#markdown-to-pdf)).

| Format   | Identifier                               |
| -------- | ---------------------------------------- |
| Markdown | `markdown`, `gfm` (GitHub), `commonmark` |
| Word     | `docx`                                   |
| HTML     | `html`, `html5`                          |
| LaTeX    | `latex`                                  |
| RST      | `rst`                                    |
| EPUB     | `epub`                                   |
| ODT      | `odt`                                    |
| RTF      | `rtf`                                    |

## Google Docs Workflow

To get markdown into Google Docs with formatting preserved:

```sh
# 1. Convert to docx
pandoc document.md -o document.docx

# 2. Upload to Google Drive
# 3. Right-click > Open with > Google Docs
```

Google Docs imports `.docx` files well and preserves headings, bold/italic, lists (bulleted and numbered), tables, links, and code blocks (as monospace).

## Troubleshooting

### Lists/Lines Running Together (HTML)

If bullet points, numbered lists, or consecutive lines merge into one paragraph:

**Cause:** Standard markdown treats consecutive lines as one paragraph. Lists need blank lines before them.

**Fix:** Use GitHub Flavored Markdown (`-f gfm`):

```sh
# Always use -f gfm for reliable formatting
pandoc -f gfm -s input.md -o output.html

# For documents where newlines should be <br> tags
pandoc -f markdown+hard_line_breaks -s input.md -o output.html
```

**Why this happens:**

- Standard markdown: `Line 1\nLine 2` → `<p>Line 1 Line 2</p>` (merged)
- GFM: Better list detection, handles edge cases
- `+hard_line_breaks`: `Line 1\nLine 2` → `Line 1<br>Line 2` (preserved)

### Tables Not Rendering

Pandoc requires proper markdown table syntax:

```markdown
| Header 1 | Header 2 |
| -------- | -------- |
| Cell 1   | Cell 2   |
```

### Code Blocks Missing Highlighting

Use fenced code blocks with language identifier:

````markdown
```python
def example():
    pass
```
````

### PDF Generation Fails

- **"pdflatex not found"** — Install LaTeX (MacTeX on macOS; TeX Live on Linux).
- **Unicode character errors (box-drawing, arrows, emojis)** — Use `xelatex` or `lualatex` instead of `pdflatex`.
- **No LaTeX available** — Use the [WeasyPrint or browser path](#pdf-without-latex-weasyprint-or-browser) above.

## Self-Test

```sh
# Verify pandoc installation
pandoc --version | head -1

# Test basic conversion (printf for portable newline handling)
printf '# Test\n\nHello **world**\n' | pandoc -f markdown -t html
```
