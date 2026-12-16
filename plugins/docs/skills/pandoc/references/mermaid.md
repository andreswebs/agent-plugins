# Rendering Mermaid diagrams with pandoc

Pandoc passes ```` ```mermaid ```` blocks through as code, not images. The bundled
Lua filter [scripts/mmdflux-filter.lua](../scripts/mmdflux-filter.lua) calls
[mmdflux](https://github.com/kevinswiber/mmdflux) on each block and rewrites it as
an SVG image reference.

**Why mmdflux instead of `mmdc`** (`@mermaid-js/mermaid-cli`):

- Single Rust binary, no Node.js, no Puppeteer, no Chromium download.
- Deterministic orthogonal edge routing.
- Works in CI, sandboxed envs, and locked-down corporate machines.

**Install:**

```sh
brew tap kevinswiber/mmdflux
brew install mmdflux
# or: cargo install mmdflux
```

In the commands below, set `SKILL_DIR` to the directory that holds this skill's
`SKILL.md`.

**HTML output (recommended, keeps SVGs vector-sharp, no LaTeX needed):**

```sh
pandoc input.md \
    -f gfm \
    --lua-filter "${SKILL_DIR}/scripts/mmdflux-filter.lua" \
    -s --toc --toc-depth=2 \
    --embed-resources --standalone \
    -c "${SKILL_DIR}/assets/style.css" \
    -o output.html
```

Then open `output.html` and print to PDF from the browser (landscape + background
graphics for wide flowcharts), or render it headless with the WeasyPrint engine
(see the PDF-without-LaTeX section in `SKILL.md`).

**Direct PDF via LaTeX:**

LaTeX's `\includegraphics` cannot embed SVG without `--shell-escape` + Inkscape.
Set `MMDFLUX_PDF=1` to also convert each SVG to PDF using `rsvg-convert`
(`brew install librsvg`); the filter then references the PDF, which xelatex embeds
natively:

```sh
TEX_BIN="${TEX_BIN:-/Library/TeX/texbin}"
export PATH="${TEX_BIN}:${PATH}"

MMDFLUX_PDF=1 pandoc input.md \
    --lua-filter "${SKILL_DIR}/scripts/mmdflux-filter.lua" \
    --pdf-engine=xelatex \
    -V papersize=a4 -V geometry:landscape -V geometry:margin=1.5cm \
    --toc --toc-depth=2 \
    -o output.pdf
```

**Filter env vars:**

| Variable         | Default           | Purpose                                                        |
| ---------------- | ----------------- | -------------------------------------------------------------- |
| `MMDFLUX_OUTDIR` | `mermaid-images`  | Where rendered images are written (relative to `cwd`)          |
| `MMDFLUX_THEME`  | `github-light`    | `--svg-theme` value (`default`, `dark`, `zinc-light`, `nord`…) |
| `MMDFLUX_PDF`    | unset             | When `1`, also produce PDF via `rsvg-convert` (for LaTeX)      |
| `MMDFLUX_BIN`    | `mmdflux` on PATH | Path override (useful for non-standard installs)               |
| `MMDFLUX_EXTRA`  | (empty)           | Extra args appended to every `mmdflux` invocation              |

**Notes:**

- The filter writes images relative to the **current working directory** (not the
  input file's directory). Run pandoc from a stable cwd.
- Wide flowcharts (`flowchart LR`) often need `-V geometry:landscape` for the
  LaTeX route.
- Pre-existing rendered images aren't re-used; every run re-renders. Acceptable
  since mmdflux is fast.
- The filter doesn't depend on `mermaid-filter` (npm); it is a self-contained Lua
  filter shipped with this skill.
