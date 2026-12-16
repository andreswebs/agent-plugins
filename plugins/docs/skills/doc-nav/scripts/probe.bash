#!/usr/bin/env bash
#
# Probe one documentation property for agent-facing affordances.
# Covers the mechanical part of the discovery method (canonical host, framework
# fingerprint, search-engine hints, index endpoints and the sitemaps they
# advertise, raw-markdown variants) in a single invocation.
#
# Output is a report on stdout, intended to be read by an agent filling in a
# docs-navigation guide. Negative results are printed, not suppressed.
#
# Three report branches depend on the shape of the host rather than on any flag,
# so a change to the report format should be smoke-tested against one host of
# each shape. These three were the shapes this script's branches were written
# from, and each exercises a different one:
#
#   soft-404, client-rendered   https://marpit.marp.app  /docs/markdown
#       Every path answers 200 with the same shell. Exercises the miss-baseline
#       WARNING, the catch-all flags, and (with that deliberately bad leaf) the
#       "known page IS A MISS" banner and the skipped raw-markdown section.
#   hard-404, no index at all   https://marp.app  /docs/guide/how-to-write-slides
#       Exercises the robots-only note, and the no-generator fingerprint branch.
#       The leaf is real, so the raw-markdown table must still be probed.
#   generator identified, unmatched   https://marpit-api.marp.app  /marpit/
#       Exercises the branch that reads a generator meta the fingerprint table
#       does not know, and must not advise the in-house-site fallback.
#
# Hosts drift. Treat a mismatch as a prompt to re-read the host, not as a
# failure of the script, and update this block when one stops exemplifying its
# shape.

set -o errexit
set -o nounset
set -o pipefail

readonly CURL_MAX_TIME=20
readonly SNIFF_BYTES=2047
readonly USER_AGENT="Mozilla/5.0 (compatible; doc-nav-probe/0.1)"

# Requested under a path no docs site would serve, to learn what this host does
# with a miss. Sites that answer 200 with an SPA shell make every other probe
# ambiguous until this size is known.
readonly MISS_PATH="zz-doc-nav-probe-should-404"

readonly -a INDEX_PATHS=(
    llms.txt
    llms-full.txt
    .well-known/llms.txt
    robots.txt
    sitemap.xml
    sitemap_index.xml
    sitemap-0.xml
    openapi.json
    openapi.yaml
    api/openapi.json
    api-reference/openapi.json
    spec.json
    swagger.json
    search.json
    pagefind/pagefind-entry.json
    mcp
    server.json
    .well-known/mcp
)

# Client-side search providers, matched case-insensitively in the page's first
# 300 KB. A fixed alternation with no wildcards, because a pattern with .* in it
# matches across a minified line and would dump the whole bundle.
readonly SEARCH_TOKENS='algolia|inkeep|docsearch|typesense|meilisearch|intercom|zendesk|pagefind|orama|lunr|flexsearch|fuse'

# Pattern::label. The label states what the framework implies, so the report
# carries the expectation and not just the identification.
readonly -a FRAMEWORK_SIGNS=(
    "mintlify::Mintlify -- expect <page>.md and /llms.txt"
    "__docusaurus|docusaurus::Docusaurus -- no .md by default; Algolia search"
    "readme\.io|readmeio::ReadMe.io -- no .md; documented search API"
    "gitbook::GitBook -- no .md; built-in search API"
    "buildwithfern|fern-docs::Fern -- .md and llms.txt sometimes present"
    "mkdocs|material-theme::MkDocs -- try the source repo for raw markdown"
    "docsify::Docsify -- client-rendered; source .md is usually reachable"
    "sphinx|readthedocs|documentation_options::Sphinx/ReadTheDocs -- try <page>.txt and /objects.inv"
    "vitepress::VitePress -- try <page>.md; source repo reliable"
    "nextra::Nextra -- source repo reliable"
    "astro-island|starlight::Astro Starlight -- try <page>.md and <base>/index.md; Pagefind under the docs prefix; /llms.txt only via a plugin"
    "hugo::Hugo -- static; source repo reliable"
    "jekyll::Jekyll -- static; source repo reliable"
    "intercom::Intercom help center -- no .md, no llms.txt; use site-scoped search"
    "/hc/en-us|zendesk::Zendesk help center -- no .md, no llms.txt; has a REST API"
    "helpscout::HelpScout help center -- no machine-readable index"
    "redoc|swagger-ui|scalar\.|stoplight::API reference renderer -- an OpenAPI spec exists; find its URL"
    "algolia::Algolia DocSearch -- appId/apiKey/indexName are in the page or bundle"
)

MISS_SIZES=""
SKIP_ROOT=0
LEAF_IS_MISS=0
SITEMAPS_ADVERTISED=0

function echo_stderr() {
    echo "${*}" >&2
}

function usage() {
    cat <<'EOF'
Usage: probe.bash [--skip-root] <docs-base-url> [known-page-url-or-path]

  --skip-root              probe only the given base, not the host root. Pass
                           this for the second and later properties that share
                           a host, whose root results are already known.
  docs-base-url            root of one documentation property; may include a
                           path prefix, e.g. https://openrouter.ai/docs
  known-page-url-or-path   any real page, used to test raw-markdown variants.
                           A leading / is resolved against the host root, a
                           bare path against the docs base.

Index files are probed under both the host root and the given base, because
some sites publish llms.txt at the root and others under the docs prefix.

Probes one property per run. For a platform with several properties
(dev docs, help center, API spec host), run it once per property.
EOF
}

function check_deps() {
    local -a missing=()
    local cmd
    for cmd in curl grep tr; do
        command -v "${cmd}" >/dev/null 2>&1 || missing+=("${cmd}")
    done
    if [ "${#missing[@]}" -gt 0 ]; then
        echo_stderr "missing required commands: ${missing[*]}"
        return 1
    fi
}

function normalize_base() {
    local url="${1}"
    case "${url}" in
    http://* | https://*) ;;
    *) url="https://${url}" ;;
    esac
    printf '%s\n' "${url%/}"
}

function host_root() {
    local -r url="${1}"
    local rest
    rest="${url#*://}"
    printf '%s://%s\n' "${url%%://*}" "${rest%%/*}"
}

function host_of() {
    local -r url="${1}"
    local rest
    rest="${url#*://}"
    printf '%s\n' "${rest%%/*}"
}

function resolve_page_url() {
    local -r base="${1}"
    local -r page="${2}"
    case "${page}" in
    http://* | https://*) printf '%s\n' "${page}" ;;
    /*) printf '%s%s\n' "$(host_root "${base}")" "${page}" ;;
    *) printf '%s/%s\n' "${base}" "${page}" ;;
    esac
}

# The prefixes to probe under, honouring --skip-root and collapsing the case
# where the base is already the host root.
function probe_prefixes() {
    local -r root="${1}"
    local -r base="${2}"
    if [ "${SKIP_ROOT}" -eq 1 ] || [ "${root}" = "${base}" ]; then
        printf '%s\n' "${base}"
    else
        printf '%s\n%s\n' "${root}" "${base}"
    fi
}

# Emits: code|content-type|bytes|final-url. Never fails the caller; an
# unreachable URL is a finding, not an error.
#
# The separator is not a tab. Tab belongs to IFS's whitespace class, so a
# server that answers with no Content-Type (Atlassian Statuspage does) sends
# an empty field, read collapses the two delimiters around it, and the URL
# lands in the bytes variable. A non-whitespace separator keeps empty fields.
function probe_url() {
    local -r url="${1}"
    local out
    if ! out=$(curl -sS -L --max-time "${CURL_MAX_TIME}" -A "${USER_AGENT}" \
        -o /dev/null \
        -w '%{http_code}|%{content_type}|%{size_download}|%{url_effective}' \
        "${url}" 2>/dev/null); then
        printf 'ERR|-|0|%s\n' "${url}"
        return 0
    fi
    printf '%s\n' "${out}"
}

# An SPA shell is regenerated per request, so its length wobbles by a few bytes
# between paths. Exact equality with the baseline misses those; 3% does not.
function is_miss_sized() {
    local -r bytes="${1}"
    local miss delta
    for miss in ${MISS_SIZES}; do
        [ "${miss}" -eq 0 ] && continue
        delta=$((bytes - miss))
        [ "${delta}" -lt 0 ] && delta=$((-delta))
        ((delta * 100 <= miss * 3)) && return 0
    done
    return 1
}

# A path whose extension promises structured data has no business answering
# text/html; that mismatch identifies a catch-all even at an unfamiliar size.
function is_type_mismatch() {
    local -r url="${1}"
    local -r ctype="${2}"
    case "${ctype}" in
    text/html*) ;;
    *) return 1 ;;
    esac
    case "${url%%\?*}" in
    *.json | *.yaml | *.yml | *.xml | *.txt | *.md | *.mdx) return 0 ;;
    *) return 1 ;;
    esac
}

function print_probe_row() {
    local -r label="${1}"
    local -r url="${2}"
    local row code ctype bytes final flag=""
    row=$(probe_url "${url}")
    IFS='|' read -r code ctype bytes final <<<"${row}"
    ctype="${ctype:--}"
    if [ "${code}" = "200" ] && is_type_mismatch "${url}" "${ctype}"; then
        flag="   <- html for a data path; catch-all, not a hit"
    elif [ "${code}" = "200" ] && is_miss_sized "${bytes}"; then
        flag="   <- within 3% of a known miss; catch-all, not a hit"
    fi
    printf '%-5s  %-26s  %10s  %s%s\n' \
        "${code}" "${ctype%%;*}" "${bytes}" "${label}" "${flag}"
    if [ "${final}" != "${url}" ] && [ "${final}" != "-" ]; then
        printf '%-5s  %-26s  %10s    -> %s\n' "" "" "" "${final}"
    fi
    [ "${code}" = "200" ] && [ -z "${flag}" ]
}

# Only the opening bytes are needed to tell markdown from an HTML soft-404, and
# llms-full.txt can be tens of megabytes, so this is range-limited rather than a
# full fetch. Servers that ignore Range simply return more than was asked for.
function sniff_body() {
    local -r url="${1}"
    local body lowered verdict
    if ! body=$(curl -sS -L --max-time "${CURL_MAX_TIME}" -A "${USER_AGENT}" \
        --range "0-${SNIFF_BYTES}" "${url}" 2>/dev/null); then
        printf 'unreadable\n'
        return 0
    fi
    lowered=$(tr '[:upper:]' '[:lower:]' <<<"${body:0:1200}")
    case "${lowered}" in
    '') verdict="empty" ;;
    '<!doctype'* | '<html'* | *'<head>'*) verdict="html" ;;
    *) verdict="text" ;;
    esac
    case "${lowered}" in
    *'does not exist'* | *'page not found'* | *"couldn't be found"*)
        verdict="${verdict} SOFT-404"
        ;;
    esac
    printf '%s\n' "${verdict}"
}

function report_miss_baseline() {
    local -r root="${1}"
    local -r base="${2}"
    local prefix target row code ctype bytes
    printf '== miss baseline (what this host does with a path that cannot exist)\n'
    printf '%-5s  %-26s  %10s  %s\n' "CODE" "CONTENT-TYPE" "BYTES" "URL"
    while IFS= read -r prefix; do
        target="${prefix}/${MISS_PATH}"
        row=$(probe_url "${target}")
        IFS='|' read -r code ctype bytes _ <<<"${row}"
        ctype="${ctype:--}"
        printf '%-5s  %-26s  %10s  %s\n' "${code}" "${ctype%%;*}" "${bytes}" "${target}"
        if [ "${code}" = "200" ]; then
            printf '%-5s  %-26s  %10s    body: %s\n' "" "" "" "$(sniff_body "${target}")"
            printf '  WARNING     this host soft-404s: a miss returns 200. Every 200 below\n'
            printf '              at %s bytes is a miss in disguise.\n' "${bytes}"
        fi
        MISS_SIZES="${MISS_SIZES} ${bytes}"
    done < <(probe_prefixes "${root}" "${base}")
    printf '\n'
}

# The known page is chosen by hand, often from a search result, and a stale one
# still answers through a 301/308. Every raw-markdown row would then describe the
# redirect target rather than the page that was asked for, and the arrows under
# each row are easy to read past. This says so before the table is reached.
function report_page_target() {
    local -r base="${1}"
    local -r page_arg="${2}"
    local page row code redirect
    [ -z "${page_arg}" ] && return 0
    page=$(resolve_page_url "${base}" "${page_arg}")
    page="${page%/}"
    row=$(curl -sS --max-time "${CURL_MAX_TIME}" -A "${USER_AGENT}" \
        -o /dev/null -w '%{http_code}|%{redirect_url}' "${page}" 2>/dev/null) ||
        row='ERR|'
    IFS='|' read -r code redirect <<<"${row}"
    if [ -z "${redirect}" ] || [ "${redirect}" = "-" ]; then
        return 0
    fi
    printf '!! the known page you passed REDIRECTS (%s)\n' "${code}"
    printf '     asked for   %s\n' "${page}"
    printf '     answered    %s\n' "${redirect}"
    printf '   The raw-markdown section below profiles the target, not the page you\n'
    printf '   named. Re-run with the target unless you meant to probe a redirect.\n\n'
}

# The 301 guard above runs before the baseline is known, so it cannot catch the
# other way a known page turns out not to be one. On a soft-404 host every path
# answers 200, so the page a search result named may never have existed and
# `curl -I` cannot tell. Only the baseline makes it decidable, which is why this
# runs after it rather than beside the redirect banner.
function report_page_is_miss() {
    local -r base="${1}"
    local -r page_arg="${2}"
    local page row code ctype bytes
    [ -z "${page_arg}" ] && return 0
    page=$(resolve_page_url "${base}" "${page_arg}")
    page="${page%/}"
    row=$(probe_url "${page}")
    IFS='|' read -r code ctype bytes _ <<<"${row}"
    [ "${code}" = "200" ] || return 0
    is_miss_sized "${bytes}" || return 0
    LEAF_IS_MISS=1
    printf '!! the known page you passed IS A MISS on this soft-404 host\n'
    printf '     asked for   %s\n' "${page}"
    printf '     answered    200 %s at %s bytes, tying the miss baseline\n' \
        "${ctype}" "${bytes}"
    printf '   It is the shell, not a page, so the raw-markdown section below is\n'
    printf '   skipped rather than filled with rows about a shell. Take a real page\n'
    printf '   from an index or the site sidebar and re-run.\n\n'
}

function report_canonical() {
    local -r base="${1}"
    local nofollow code redirect followed fcode final hop
    printf '== canonical host\n'
    nofollow=$(curl -sS --max-time "${CURL_MAX_TIME}" -A "${USER_AGENT}" \
        -o /dev/null -w '%{http_code}\t%{redirect_url}' "${base}" 2>/dev/null) ||
        nofollow=$'ERR\t-'
    IFS=$'\t' read -r code redirect <<<"${nofollow}"
    followed=$(probe_url "${base}")
    IFS='|' read -r fcode _ _ final <<<"${followed}"
    hop="${code}"
    if [ -n "${redirect}" ] && [ "${redirect}" != "-" ]; then
        hop="${code} -> ${redirect}"
    fi
    printf '  requested   %s\n' "${base}"
    printf '  first hop   %s\n' "${hop}"
    printf '  final       %s %s\n' "${fcode}" "${final}"
    if [ "$(host_of "${final}")" != "$(host_of "${base}")" ]; then
        printf '  NOTE        HOST changed under redirect: %s -> %s\n' \
            "$(host_of "${base}")" "$(host_of "${final}")"
        printf '              agent fetch tools often will not follow this. Record the\n'
        printf '              final host as canonical and target it directly.\n'
    fi
    printf '\n'
}

# A bare token anywhere in a bundle is weak evidence: a docs site that merely
# links to its Zendesk support carries the word "zendesk" in an anchor. Only a
# generator tag or a token inside a URL or asset path is reported as a match.
function is_strong_sign() {
    local -r pattern="${1}"
    local -r body="${2}"
    grep -qE "(src|href)=[\"'][^\"']*(${pattern})|https?://[^\"' ]*(${pattern})|/[a-z0-9._-]*(${pattern})" <<<"${body}"
}

function report_framework() {
    local -r base="${1}"
    local home lowered sign pattern label generator headers line hits=0
    local -a weak=()
    printf '== framework fingerprint\n'
    if ! home=$(curl -sS -L --max-time "${CURL_MAX_TIME}" -A "${USER_AGENT}" \
        --range '0-65535' "${base}" 2>/dev/null); then
        printf '  homepage unreadable\n\n'
        return 0
    fi
    lowered=$(tr '[:upper:]' '[:lower:]' <<<"${home}")
    generator=$(grep -ioE '<meta name="generator"[^>]*>' <<<"${home}" || true)
    printf '  generator   %s\n' "${generator:-none in first 64KB}"
    # -L emits one header block per hop, so the same header repeats; keep the
    # first occurrence of each name rather than printing the redirect twice.
    headers=$(curl -sSI -L --max-time "${CURL_MAX_TIME}" -A "${USER_AGENT}" \
        "${base}" 2>/dev/null |
        grep -iE '^(x-powered-by|server|x-vercel-id|cf-ray|x-readme)' |
        awk -F: '!seen[tolower($1)]++' || true)
    if [ -n "${headers}" ]; then
        while IFS= read -r line; do
            printf '  header      %s\n' "${line%$'\r'}"
        done <<<"${headers}"
    else
        printf '  header      no revealing response headers\n'
    fi
    for sign in "${FRAMEWORK_SIGNS[@]}"; do
        pattern="${sign%%::*}"
        label="${sign##*::}"
        if is_strong_sign "${pattern}" "${lowered}"; then
            printf '  match       %s\n' "${label}"
            hits=$((hits + 1))
        elif grep -qE "${pattern}" <<<"${lowered}"; then
            weak+=("${label}")
        fi
    done
    if [ "${hits}" -eq 0 ]; then
        printf '  match       none of %d known fingerprints\n' "${#FRAMEWORK_SIGNS[@]}"
        if [ -n "${generator}" ]; then
            printf '              but the generator above identifies itself: look up the\n'
            printf '              conventions of that generator before concluding there\n'
            printf '              are none to rely on\n'
        else
            printf '              a server-rendered or in-house site; rely on sitemap.xml\n'
            printf '              and the source repo rather than framework conventions\n'
        fi
    fi
    if [ "${#weak[@]}" -gt 0 ]; then
        printf '  weak hints  bare token found, not in any URL or asset path. A site that\n'
        printf '              merely links to one of these will hit here. Not a finding\n'
        printf '              on its own; the endpoint probes below settle it.\n'
        for label in "${weak[@]}"; do
            printf '              - %s\n' "${label}"
        done
    fi
    printf '\n'
}

# The token count says which provider is wired in; the framework fingerprint
# says which one to expect. An empty count under a known framework means the
# engine loads from a bundle this fetch did not reach, not that there is none.
function report_search() {
    local -r base="${1}"
    local body counts
    printf '== search engine hints (provider tokens in the first 300 KB of the page)\n'
    if ! body=$(curl -sS -L --max-time "${CURL_MAX_TIME}" -A "${USER_AGENT}" \
        --range '0-300000' "${base}" 2>/dev/null); then
        printf '  page unreadable\n\n'
        return 0
    fi
    counts=$(grep -ioE "${SEARCH_TOKENS}" <<<"${body}" |
        tr '[:upper:]' '[:lower:]' | sort | uniq -c | sort -rn || true)
    if [ -n "${counts}" ]; then
        printf '%s\n' "${counts}"
    else
        printf '  none of: %s\n' "${SEARCH_TOKENS//|/, }"
    fi
    printf '  a framework match above implies its default engine even when this is\n'
    printf '  empty; the index table below probes Pagefind under both prefixes\n\n'
}

# A robots.txt that hit is read for the sitemaps it advertises, because a second
# Sitemap: line outside the docs prefix is how a whole property announces itself
# and no candidate list would guess its path.
function print_advertised_sitemaps() {
    local -r url="${1}"
    local lines
    lines=$(curl -sS -L --max-time "${CURL_MAX_TIME}" -A "${USER_AGENT}" \
        --range '0-65535' "${url}" 2>/dev/null |
        grep -iE '^sitemap:' | tr -d '\r' || true)
    [ -z "${lines}" ] && return 0
    SITEMAPS_ADVERTISED=1
    while IFS= read -r line; do
        printf '%-5s  %-26s  %10s    advertises: %s\n' "" "" "" "${line#*:}"
    done <<<"${lines}"
}

function report_indexes() {
    local -r root="${1}"
    local -r base="${2}"
    local prefix path url found=0 total=0 robots_hits=0
    printf '== index and spec endpoints\n'
    printf '%-5s  %-26s  %10s  %s\n' "CODE" "CONTENT-TYPE" "BYTES" "URL"
    while IFS= read -r prefix; do
        for path in "${INDEX_PATHS[@]}"; do
            total=$((total + 1))
            url="${prefix}/${path}"
            if print_probe_row "${url}" "${url}"; then
                found=$((found + 1))
                printf '%-5s  %-26s  %10s    body: %s\n' "" "" "" "$(sniff_body "${url}")"
                if [ "${path}" = "robots.txt" ]; then
                    robots_hits=$((robots_hits + 1))
                    print_advertised_sitemaps "${url}"
                fi
            fi
        done
    done < <(probe_prefixes "${root}" "${base}")
    printf '  %d of %d probes were real hits\n' "${found}" "${total}"
    if [ "${robots_hits}" -gt 0 ] && [ "${found}" -eq "${robots_hits}" ] &&
        [ "${SITEMAPS_ADVERTISED}" -eq 0 ]; then
        printf '  every hit is robots.txt and none advertises a Sitemap: this host has\n'
        printf '  no machine-readable index at all. Go to the source repo for raw files\n'
        printf '  rather than looking for one, and record the absences above.\n'
    fi
    printf '  read every hit for links to OTHER machine-readable resources; an index\n'
    printf '  often advertises spec paths no fixed candidate list can guess\n\n'
}

# A docs root and a leaf page answer differently: the root's raw form is often
# <base>/index.md where the leaf's is <page>.md, and <base>.md is frequently the
# host's 404 body at exactly the miss-baseline size. One page cannot show both,
# so the root's variants are probed whenever the base sits below the host root.
function report_root_markdown() {
    local -r root="${1}"
    local -r base="${2}"
    local variant
    [ "${root}" = "${base}" ] && return 0
    printf '%-5s  %-26s  %10s  %s\n' "" "" "" "docs root:"
    for variant in "${base}.md" "${base}/index.md"; do
        if print_probe_row "${variant}" "${variant}"; then
            printf '%-5s  %-26s  %10s    body: %s\n' "" "" "" "$(sniff_body "${variant}")"
        fi
    done
}

function report_markdown() {
    local -r root="${1}"
    local -r base="${2}"
    local -r page_arg="${3}"
    local page stripped variant accept_row code ctype bytes
    printf '== raw-markdown variants\n'
    if [ -z "${page_arg}" ]; then
        printf '  NOT PROBED: no known page was given. Rerun with a real page path\n'
        printf '  before recording anything about raw markdown.\n'
        printf '    probe.bash %s /some/real/docs/page\n\n' "${base}"
        return 0
    fi
    if [ "${LEAF_IS_MISS}" -eq 1 ]; then
        printf '  NOT PROBED: the page you passed is a miss on this soft-404 host.\n'
        printf '  See the banner above. Every variant would answer 200 with the same\n'
        printf '  shell, so the rows would say nothing. Re-run with a real page path\n'
        printf '  before recording anything about raw markdown.\n\n'
        return 0
    fi
    page=$(resolve_page_url "${base}" "${page_arg}")
    stripped="${page%/}"
    printf '%-5s  %-26s  %10s  %s\n' "CODE" "CONTENT-TYPE" "BYTES" "VARIANT"
    print_probe_row "rendered: ${stripped}" "${stripped}" || true
    for variant in "${stripped}.md" "${stripped}/index.md" "${stripped}.mdx" \
        "${stripped}.txt" "${stripped}?format=md"; do
        if print_probe_row "${variant}" "${variant}"; then
            printf '%-5s  %-26s  %10s    body: %s\n' "" "" "" "$(sniff_body "${variant}")"
        fi
    done
    report_root_markdown "${root}" "${base}"
    accept_row=$(curl -sS -L --max-time "${CURL_MAX_TIME}" -A "${USER_AGENT}" \
        -H 'Accept: text/markdown' -o /dev/null \
        -w '%{http_code}|%{content_type}|%{size_download}' "${stripped}" 2>/dev/null) ||
        accept_row='ERR|-|0'
    IFS='|' read -r code ctype bytes <<<"${accept_row}"
    ctype="${ctype:--}"
    printf '%-5s  %-26s  %10s  %s\n' "${code}" "${ctype%%;*}" "${bytes}" \
        "Accept: text/markdown on the rendered URL"
    printf '  compare BYTES against the rendered row: a variant an order of magnitude\n'
    printf '  smaller is the real markdown; one within a few percent is the HTML page\n'
    printf '  served again under a different name.\n\n'
}

function report_gaps() {
    printf '== not probed (determine these by hand)\n'
    printf '  - other properties: help center, community forum, status page, changelog,\n'
    printf '    API spec host, source repo on GitHub. Run this script once per web\n'
    printf '    property, and record the ones you looked for and did not find.\n'
    printf '  - search: a documented search API, the keys behind any provider token\n'
    printf '    counted above, the framework default when the count was empty, a\n'
    printf '    help-desk article API, or site-scoped web search as the fallback.\n'
    printf '  - source repo raw files, when no markdown affordance exists here.\n'
    printf '  - stale paths: this probe cannot tell a current path from one that moved.\n'
}

# Printed last and nowhere else. A report without this line was killed or is
# still being written, and a partial report is otherwise indistinguishable from
# a complete one: every section reads normally, so conclusions drawn from it are
# silently based on a subset of the evidence.
function report_complete() {
    printf '\n== probe complete: %s\n' "${1}"
}

function main() {
    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --skip-root)
            SKIP_ROOT=1
            shift
            ;;
        -h | --help)
            usage
            return 0
            ;;
        --)
            shift
            break
            ;;
        -*)
            echo_stderr "unknown option: ${1}"
            usage >&2
            return 2
            ;;
        *) break ;;
        esac
    done

    if [ "${#}" -lt 1 ]; then
        usage >&2
        return 2
    fi
    check_deps || return 1

    local base root page
    base=$(normalize_base "${1}")
    root=$(host_root "${base}")
    page="${2:-}"

    printf '# doc-nav probe: %s\n\n' "${base}"
    report_page_target "${base}" "${page}"
    report_canonical "${base}"
    report_miss_baseline "${root}" "${base}"
    report_page_is_miss "${base}" "${page}"
    report_framework "${base}"
    report_search "${base}"
    report_indexes "${root}" "${base}"
    report_markdown "${root}" "${base}" "${page}"
    report_gaps
    report_complete "${base}"
}

main "${@}"
