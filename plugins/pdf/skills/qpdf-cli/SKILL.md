---
name: qpdf-cli
description: Transform, merge, split, encrypt, decrypt, optimize, and inspect PDF files using the qpdf command-line tool. Use when working with PDF files locally, manipulating PDF structure, merging/splitting pages, adding/removing encryption, optimizing file size, managing attachments, or inspecting PDF internals.
---

# qpdf CLI

qpdf is a command-line tool for structural transformations on PDF files. It does not render or create visual content -- it operates on the PDF object structure.

```
qpdf [infile] [options] [outfile]
```

- `infile`: a PDF file or `--empty` (for page assembly from other files)
- `outfile`: a file, `-` (stdout), or `--replace-input` (overwrite in place)
- Install: `brew install qpdf` (macOS) / `apt install qpdf` (Debian)

## Merge PDFs

Combine pages from multiple files into one:

```bash
qpdf --empty --pages file1.pdf file2.pdf file3.pdf -- merged.pdf
```

Select specific pages:

```bash
qpdf --empty --pages file1.pdf 1-5 file2.pdf 3,7,9-12 -- output.pdf
```

Page range syntax: `1-5` (range), `r1` (last page), `r1-r3` (last 3 pages), `z` (last page), `1,3,5-9,15` (mixed).
Prefix with `:odd` or `:even` for odd/even pages: `file.pdf 1-20:odd`.

## Split Pages

One file per page:

```bash
qpdf input.pdf --split-pages output_%d.pdf
```

Groups of N pages:

```bash
qpdf input.pdf --split-pages=3 output_%d.pdf
```

`%d` is replaced with page numbers. Output becomes `output_01-03.pdf`, etc.

## Extract Page Range

```bash
qpdf input.pdf --pages . 1-10 -- output.pdf
```

`.` refers to the input file itself.

## Rotate Pages

```bash
qpdf input.pdf --rotate=90:1-5 --rotate=180:6-z output.pdf
```

Angles: `+90`, `-90`, `+180`, `0` (to reset). Use `:` then page range.

## Encryption

### Add 256-bit AES encryption (recommended):

```bash
qpdf input.pdf --encrypt user-pw owner-pw 256 -- output.pdf
```

### With restriction flags (256-bit):

```bash
qpdf input.pdf \
  --encrypt user-pw owner-pw 256 \
  --print=none --modify=none --extract=n \
  --annotate=n --form=n --assemble=n \
  -- output.pdf
```

256-bit permission flags: `--print=none|low|full`, `--modify=none|assembly|form|annotate|all`, `--extract=y|n`, `--annotate=y|n`, `--form=y|n`, `--assemble=y|n`, `--cleartext-metadata`.

### 128-bit AES encryption:

```bash
qpdf input.pdf --encrypt user-pw owner-pw 128 --use-aes=y -- output.pdf
```

128-bit adds: `--accessibility=y|n`, `--use-aes=y|n`.

### Decrypt:

```bash
qpdf --password=secret input.pdf --decrypt output.pdf
```

### Copy encryption from another file:

```bash
qpdf input.pdf --copy-encryption=source.pdf --encryption-file-password=pw output.pdf
```

### Remove security restrictions (invalidates signatures):

```bash
qpdf input.pdf --decrypt --remove-restrictions output.pdf
```

## Optimize File Size

Maximum compression:

```bash
qpdf input.pdf \
  --object-streams=generate \
  --recompress-flate \
  --compression-level=9 \
  --optimize-images \
  output.pdf
```

Key options:

- `--object-streams=generate` -- compress PDF objects into streams
- `--recompress-flate` -- recompress already-flate-compressed streams
- `--compression-level=N` -- 1 (fast) to 9 (smallest), passed to zlib
- `--optimize-images` -- recompress images; optionally filter by size:
  - `--oi-min-width=N`, `--oi-min-height=N`, `--oi-min-area=N`
- `--jpeg-quality=N` -- 0-100, only with `--optimize-images`
- `--externalize-inline-images` -- move inline images to regular objects
  - `--ii-min-bytes=N` -- minimum size threshold

## Overlay and Underlay

Stamp a watermark/header (overlay = on top, underlay = behind):

```bash
qpdf input.pdf --overlay watermark.pdf -- output.pdf
qpdf input.pdf --underlay background.pdf -- output.pdf
```

With page selection:

```bash
qpdf input.pdf --overlay stamp.pdf --from=1 --to=1-5 --repeat=1 -- output.pdf
```

- `--from=range` -- pages from the overlay/underlay file
- `--to=range` -- pages of the output to apply to
- `--repeat=range` -- repeat overlay pages after `--from` is exhausted

## Attachments

```bash
# List
qpdf input.pdf --list-attachments
qpdf input.pdf --list-attachments --verbose

# Add
qpdf input.pdf --add-attachment data.csv -- output.pdf
qpdf input.pdf --add-attachment data.csv --key=myfile --mimetype=text/csv -- output.pdf

# Extract
qpdf input.pdf --show-attachment=myfile > extracted.csv

# Remove
qpdf input.pdf --remove-attachment=myfile -- output.pdf

# Copy from another PDF
qpdf input.pdf --copy-attachments-from source.pdf -- output.pdf
```

## Inspection (no output file)

```bash
qpdf --check input.pdf                  # structural integrity
qpdf --show-npages input.pdf            # page count
qpdf --show-pages input.pdf             # page details (add --with-images)
qpdf --is-encrypted input.pdf           # exit 0=encrypted, 2=not
qpdf --requires-password input.pdf      # exit 0=yes, 2=no, 3=not encrypted
qpdf --show-encryption input.pdf        # encryption details
qpdf --show-linearization input.pdf     # linearization data
qpdf --show-xref input.pdf              # cross-reference table
qpdf --show-object=N input.pdf          # specific object (N = obj id)
```

## JSON Output

Dump PDF structure as JSON:

```bash
qpdf input.pdf --json                             # full structure
qpdf input.pdf --json --json-key=pages            # specific keys
qpdf input.pdf --json --json-key=objects --json-object=trailer  # specific object
```

Write JSON to file: `--json-output`. Read JSON back: `--json-input`.

## Linearize (Web-Optimize)

```bash
qpdf input.pdf --linearize output.pdf
qpdf --check-linearization input.pdf
```

## PDF Modification

```bash
# Flatten annotations into page content
qpdf input.pdf --flatten-annotations=all output.pdf
# Values: all, print, screen

# Flatten rotation into page content
qpdf input.pdf --flatten-rotation output.pdf

# Generate form field appearances
qpdf input.pdf --generate-appearances output.pdf

# Force PDF version
qpdf input.pdf --force-version=1.7 output.pdf
qpdf input.pdf --min-version=1.6 output.pdf

# Remove page labels
qpdf input.pdf --remove-page-labels output.pdf

# Remove AcroForm (interactive forms)
qpdf input.pdf --remove-acroform output.pdf

# Coalesce page content streams
qpdf input.pdf --coalesce-contents output.pdf
```

## QDF Mode (Developer Inspection)

Create human-readable PDF for text-editor inspection:

```bash
qpdf input.pdf --qdf output.qdf
qpdf input.pdf --qdf --object-streams=disable output.qdf

# Repair after hand-editing
fix-qdf output.qdf > repaired.pdf
```

## Useful Patterns

**In-place edit:**

```bash
qpdf input.pdf --optimize-images --replace-input
```

**Open password-protected file:**

```bash
qpdf --password=secret input.pdf [options] output.pdf
qpdf --password-file=pw.txt input.pdf [options] output.pdf
```

**Pipe to stdout:**

```bash
qpdf input.pdf --linearize - | upload-tool
```

**Read args from file (avoids passwords on command line):**

```bash
echo "--password=secret" > args.txt
qpdf @args.txt input.pdf --decrypt output.pdf
```

## Exit Codes

| Code | Meaning       |
| ---- | ------------- |
| 0    | Success       |
| 2    | Errors        |
| 3    | Warnings only |

Use `--warning-exit-0` to treat warnings as success. Use `--no-warn` to suppress warning output.

## Additional Resources

- [Full CLI reference](https://qpdf.readthedocs.io/en/stable/cli.html)
- For detailed encryption and page range syntax, see [references/cli.md](references/cli.md)
