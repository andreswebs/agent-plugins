# qpdf CLI Reference

Detailed reference for less-common options. See SKILL.md for everyday usage.

## Page Range Syntax

Used with `--pages`, `--rotate`, `--overlay`, `--underlay`, `--collate`, `--split-pages`.

| Syntax      | Meaning                  |
| ----------- | ------------------------ |
| `1-5`       | Pages 1 through 5        |
| `5`         | Page 5 only              |
| `1,3,5`     | Pages 1, 3, and 5        |
| `1-3,7-9`   | Pages 1-3 and 7-9        |
| `r1`        | Last page                |
| `r3-r1`     | Last 3 pages             |
| `z`         | Last page (alias for r1) |
| `1-z`       | All pages                |
| `1-5:odd`   | Odd pages from 1-5       |
| `1-20:even` | Even pages from 1-20     |

## Page Selection Details

```
qpdf [infile] --pages file1.pdf [range] [file2.pdf [range] ...] -- [outfile]
```

- `.` refers to the primary input file
- `--empty` as infile starts with zero pages (assemble-only mode)
- If no range given, all pages from that file are included
- Password-protected sources: `file.pdf --password=pw`
- `--collate[=N]`: interleave pages from files in round-robin, N pages at a time

## Encryption Details

### 256-bit AES (recommended)

```
--encrypt user-pw owner-pw 256 [flags] --
```

Flags:

- `--print=none|low|full` (default: full)
- `--modify=none|assembly|form|annotate|all` (default: all)
- `--extract=y|n` (default: y)
- `--annotate=y|n` (default: y)
- `--form=y|n` (default: y)
- `--assemble=y|n` (default: y)
- `--cleartext-metadata` -- leave XMP metadata unencrypted

### 128-bit

```
--encrypt user-pw owner-pw 128 [flags] --
```

Additional flags beyond 256-bit:

- `--accessibility=y|n` (default: y)
- `--use-aes=y|n` (default: n; set y for AES-128 instead of RC4-128)
- `--force-V4` -- force V=4 encryption

Note: 128-bit without `--use-aes=y` uses RC4 (insecure). Requires `--allow-weak-crypto` since qpdf 11.0.

### 40-bit (legacy, insecure)

```
--encrypt user-pw owner-pw 40 [flags] --
```

Flags: `--print=y|n`, `--modify=y|n`, `--extract=y|n`, `--annotate=y|n`.
Requires `--allow-weak-crypto`.

### Password notes

- Empty user password (`""`) allows opening without a password but still encrypts
- Owner password controls restrictions; user password controls opening
- `--password-file=file` reads password from file (avoids command-line exposure)
- `@filename` for argument files also works to hide passwords

## Stream / Compression Control

| Option                       | Effect                                         |
| ---------------------------- | ---------------------------------------------- |
| `--stream-data=compress`     | Recompress (default)                           |
| `--stream-data=preserve`     | Leave streams as-is                            |
| `--stream-data=uncompress`   | Decompress all streams                         |
| `--compress-streams=y\|n`    | Toggle flate compression                       |
| `--decode-level=none`        | Don't decode any streams                       |
| `--decode-level=generalized` | Decode LZW, Flate, ASCII85, ASCIIHex (default) |
| `--decode-level=specialized` | Also decode RunLength                          |
| `--decode-level=all`         | Also decode DCT (JPEG)                         |
| `--recompress-flate`         | Force recompress already-flate streams         |
| `--compression-level=1..9`   | Zlib compression level                         |

## Image Optimization

```bash
qpdf input.pdf --optimize-images --verbose output.pdf
```

Filters:

- `--oi-min-width=N` -- skip images narrower than N pixels
- `--oi-min-height=N` -- skip images shorter than N pixels
- `--oi-min-area=N` -- skip images with fewer than N total pixels
- `--jpeg-quality=0..100` -- set JPEG quality (only with `--optimize-images`)

Inline images:

- `--externalize-inline-images` -- convert inline images to regular image objects
- `--ii-min-bytes=N` -- only externalize inline images >= N bytes
- `--keep-inline-images` -- prevent externalization

## Overlay / Underlay Options

```
--overlay file [--password=pw] [--from=range] [--to=range] [--repeat=range] --
--underlay file [--password=pw] [--from=range] [--to=range] [--repeat=range] --
```

- `--from`: pages from the overlay/underlay file (default: all)
- `--to`: pages of the primary output to stamp onto (default: all)
- `--repeat`: after `--from` pages are exhausted, repeat these pages for remaining output pages

## Attachment Options

### Add attachment

```
--add-attachment file [suboptions] --
```

Suboptions:

- `--key=name` -- key in the embedded files table (default: filename)
- `--filename=name` -- displayed filename (default: actual filename)
- `--creationdate=date` -- creation date (PDF date format)
- `--moddate=date` -- modification date
- `--mimetype=type` -- MIME type
- `--description=text` -- description string
- `--replace` -- replace existing attachment with same key

### Copy attachments

```
--copy-attachments-from file [--password=pw] [--prefix=pfx] --
```

`--prefix` prepends to keys to avoid collisions.

## PDF Modification Options

| Option                                     | Effect                                      |
| ------------------------------------------ | ------------------------------------------- |
| `--flatten-annotations=all\|print\|screen` | Bake annotations into page content          |
| `--flatten-rotation`                       | Bake page rotation into content             |
| `--generate-appearances`                   | Generate appearance streams for form fields |
| `--coalesce-contents`                      | Merge content streams per page              |
| `--remove-page-labels`                     | Strip page label metadata                   |
| `--remove-acroform`                        | Remove interactive form definitions         |
| `--set-page-labels ...`                    | Set page label scheme                       |
| `--force-version=X.Y`                      | Force output PDF version                    |
| `--min-version=X.Y`                        | Ensure minimum PDF version                  |

## Object Streams

| Mode                        | Effect                                        |
| --------------------------- | --------------------------------------------- |
| `--object-streams=preserve` | Keep original structure (default)             |
| `--object-streams=disable`  | Write all objects uncompressed                |
| `--object-streams=generate` | Compress objects into streams (smaller files) |

## Inspection Options (no output file)

| Option                       | Purpose                                                 |
| ---------------------------- | ------------------------------------------------------- |
| `--check`                    | Verify structural integrity                             |
| `--show-npages`              | Print page count                                        |
| `--show-pages`               | Show page dictionary details                            |
| `--show-pages --with-images` | Include image info                                      |
| `--is-encrypted`             | Exit 0 if encrypted, 2 if not                           |
| `--requires-password`        | Exit 0 if password needed, 2 if not, 3 if not encrypted |
| `--show-encryption`          | Display encryption parameters                           |
| `--show-encryption-key`      | Show the actual encryption key                          |
| `--show-linearization`       | Linearization details                                   |
| `--check-linearization`      | Verify linearization                                    |
| `--show-xref`                | Cross-reference table                                   |
| `--show-object=obj[,gen]`    | Display a specific PDF object                           |
| `--filtered-stream-data`     | Show decoded stream data with `--show-object`           |
| `--raw-stream-data`          | Show raw stream data with `--show-object`               |

## JSON Output

```
--json[=version]        # Output JSON (v1 or v2)
--json-key=key          # Include only specific top-level keys (repeatable)
--json-object=trailer   # Include specific objects (repeatable)
--json-output           # Write binary JSON to output file
--json-input            # Read qpdf JSON as input
--json-stream-data=none|inline|file
--json-stream-prefix=path
```

## Miscellaneous

- `--linearize` -- web-optimize the PDF
- `--deterministic-id` -- reproducible document ID (for testing/caching)
- `--preserve-unreferenced` -- keep orphaned objects
- `--remove-unreferenced-resources=auto|yes|no` -- clean unused page resources
- `--verbose` -- detailed operation info
- `--progress` -- show write progress
- `--no-warn` / `--warning-exit-0` -- control warning behavior

## Shell Completion

```bash
eval "$(qpdf --completion-bash)"   # bash
eval "$(qpdf --completion-zsh)"    # zsh
```
