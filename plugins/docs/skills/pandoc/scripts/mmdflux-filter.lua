-- mmdflux-filter.lua
--
-- Pandoc Lua filter that replaces ```mermaid fenced code blocks with rendered
-- SVG images via mmdflux (https://github.com/kevinswiber/mmdflux).
--
-- Why mmdflux instead of mmdc:
--   * single Rust binary, no Node.js / Puppeteer / headless Chromium
--   * deterministic orthogonal routing
--   * fast, CI-friendly, works in sandboxed envs
--
-- Outputs SVG by default. mmdflux does not emit PNG or PDF directly. For a
-- LaTeX → PDF pipeline (where \includegraphics doesn't speak SVG without
-- --shell-escape + Inkscape), set MMDFLUX_PDF=1 and ensure `rsvg-convert` is
-- on PATH (`brew install librsvg`); the filter will additionally convert each
-- SVG to PDF and emit the PDF reference instead.
--
-- Environment variables:
--   MMDFLUX_OUTDIR    output directory for rendered images
--                     (default: "mermaid-images")
--   MMDFLUX_THEME     SVG theme name passed as --svg-theme
--                     (default: "github-light")
--   MMDFLUX_PDF       if set to "1", also produce a PDF via rsvg-convert and
--                     reference the PDF in pandoc output (default: unset → SVG)
--   MMDFLUX_BIN       path to the mmdflux binary (default: "mmdflux" on PATH)
--   MMDFLUX_EXTRA     extra args appended to every mmdflux invocation
--                     (e.g. "--layout-engine mermaid-layered")
--
-- Usage:
--   pandoc input.md --lua-filter scripts/mmdflux-filter.lua -o output.html
--   MMDFLUX_PDF=1 pandoc input.md --lua-filter scripts/mmdflux-filter.lua \
--       --pdf-engine=xelatex -o output.pdf

local outdir   = os.getenv("MMDFLUX_OUTDIR") or "mermaid-images"
local theme    = os.getenv("MMDFLUX_THEME")  or "github-light"
local want_pdf = os.getenv("MMDFLUX_PDF")    == "1"
local bin      = os.getenv("MMDFLUX_BIN")    or "mmdflux"
local extra    = os.getenv("MMDFLUX_EXTRA")  or ""
local idx      = 0

pandoc.system.make_directory(outdir, true)

local function shell_quote(s)
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

function CodeBlock(block)
    if not block.classes:includes("mermaid") then
        return nil
    end

    idx = idx + 1
    local stem     = string.format("%s/diagram-%02d", outdir, idx)
    local mmd_path = stem .. ".mmd"
    local svg_path = stem .. ".svg"
    local pdf_path = stem .. ".pdf"

    local fh = io.open(mmd_path, "w")
    if not fh then
        io.stderr:write(string.format(
            "mmdflux-filter: cannot write %s\n", mmd_path))
        return nil
    end
    fh:write(block.text)
    fh:close()

    local render_cmd = string.format(
        "%s --format svg --svg-theme %s %s %s -o %s",
        shell_quote(bin),
        shell_quote(theme),
        extra,
        shell_quote(mmd_path),
        shell_quote(svg_path))

    if not os.execute(render_cmd) then
        io.stderr:write(string.format(
            "mmdflux-filter: mmdflux failed for %s\n", mmd_path))
        return nil
    end

    local image_path = svg_path
    if want_pdf then
        local convert_cmd = string.format(
            "rsvg-convert -f pdf -o %s %s",
            shell_quote(pdf_path), shell_quote(svg_path))
        if not os.execute(convert_cmd) then
            io.stderr:write(string.format(
                "mmdflux-filter: rsvg-convert failed for %s\n", svg_path))
            return nil
        end
        image_path = pdf_path
    end

    local img = pandoc.Image({}, image_path, "")
    img.attributes.width = "100%"
    return pandoc.Para({ img })
end
