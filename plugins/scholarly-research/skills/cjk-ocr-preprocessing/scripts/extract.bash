#!/usr/bin/env bash
set -o errexit
set -o nounset
set -o pipefail

# Extracts a PDF's page images unchanged into VOLUME_DIR/raw/, falling back
# to rasterizing the pages where extraction does not give exactly one plain
# image. Writes images.tsv (the `pdfimages -list` table) and fallback.txt (the
# rasterized page numbers) beside the images, for the provenance record.

readonly RASTER_DPI=400

function echo_stderr() {
    echo "${*}" >&2
}

function usage() {
    echo_stderr "usage: ${0} VOLUME_DIR PDF"
    echo_stderr "  writes VOLUME_DIR/raw/; the volume is named after VOLUME_DIR"
}

function check_dependencies() {
    local missing=()
    local cmd
    for cmd in pdfinfo pdfimages pdftoppm; do
        command -v "${cmd}" >/dev/null 2>&1 || missing+=("${cmd}")
    done
    if [ "${#missing[@]}" -gt 0 ]; then
        echo_stderr "missing: ${missing[*]} (install poppler)"
        return 1
    fi
}

# Prints the page numbers whose image rows are not exactly one row of type
# "image": several images, mask or smask rows, or no image at all.
function fallback_pages() {
    local -r table="${1}"
    local -r page_count="${2}"
    awk -v pages="${page_count}" '
        NR > 2 { rows[$1]++; if ($3 != "image") odd[$1] = 1 }
        END {
            for (p = 1; p <= pages; p++)
                if (rows[p] != 1 || odd[p]) print p
        }' "${table}"
}

function main() {
    if [ "${#}" -ne 2 ]; then
        usage
        return 2
    fi
    local -r volume_dir="${1%/}"
    local -r volume="${volume_dir##*/}"
    local -r pdf="${2}"

    check_dependencies || return 1
    if [ ! -f "${pdf}" ] || [ ! -r "${pdf}" ]; then
        echo_stderr "not a readable file: ${pdf}"
        return 1
    fi

    local -r raw="${volume_dir}/raw"
    if [ -d "${raw}" ] && [ -n "$(ls -A "${raw}")" ]; then
        echo_stderr "${raw} is not empty; raw images are never overwritten"
        return 1
    fi
    mkdir -p "${raw}"

    local info
    if ! info=$(pdfinfo "${pdf}"); then
        echo_stderr "pdfinfo failed on ${pdf}"
        return 1
    fi
    local pages
    pages=$(awk '/^Pages:/ { print $2 }' <<<"${info}")

    if ! pdfimages -list "${pdf}" >"${raw}/images.tsv"; then
        echo_stderr "pdfimages -list failed on ${pdf}"
        return 1
    fi
    if ! pdfimages -all -p "${pdf}" "${raw}/${volume}"; then
        echo_stderr "pdfimages extraction failed on ${pdf}"
        return 1
    fi

    local fallback
    fallback=$(fallback_pages "${raw}/images.tsv" "${pages}")
    : >"${raw}/fallback.txt"
    local page ppp done_count=0 total
    total=$(grep -c . <<<"${fallback}" || true)
    while IFS= read -r page; do
        [ -z "${page}" ] && continue
        ppp=$(printf '%03d' "${page}")
        # the extracted pieces of a fallback page are not a page image
        rm -f "${raw}/${volume}-${ppp}-"*
        if ! pdftoppm -r "${RASTER_DPI}" -f "${page}" -l "${page}" -singlefile \
            -tiff "${pdf}" "${raw}/${volume}-${ppp}-raster"; then
            echo_stderr "rasterized ${done_count} of ${total} fallback pages; failed on page ${page}"
            return 1
        fi
        echo "${page}" >>"${raw}/fallback.txt"
        done_count=$((done_count + 1))
    done <<<"${fallback}"

    echo_stderr "${pages} pages: $((pages - done_count)) extracted, ${done_count} of ${total} rasterized at ${RASTER_DPI} dpi"
}

if [[ "${BASH_SOURCE[0]:-${0}}" == "${0}" ]]; then
    main "${@}"
fi
