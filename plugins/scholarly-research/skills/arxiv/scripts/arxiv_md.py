# /// script
# requires-python = ">=3.11"
# dependencies = ["lxml>=5.3"]
# ///
"""Convert an arXiv paper's HTML to Markdown with its figures, and check the
result against that HTML.

    uv run arxiv_md.py ID_OR_URL [--out DIR] [--rebuild]
    uv run arxiv_md.py --check PAPER_DIR

DIR defaults to ${AGENT_ARTIFACTS_DIR:-./.local/data/agentartifacts}/arxiv.
One JSON object goes to stdout, progress to stderr.

Exit status:
  0  complete, or this version is already in DIR ("status": "present")
  1  failed: network, refusal, or a page of an unexpected shape
  2  usage
  3  converted, with gaps listed in the output and in arxiv.json
  4  arXiv has no usable HTML for this paper; nothing was written
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import importlib
import json
import os
import re
import sys
import time
import unicodedata
import urllib.error
import urllib.request
from collections import Counter
from pathlib import Path
from typing import Any
from urllib.parse import unquote, urljoin, urlsplit

OAI = "https://oaipmh.arxiv.org/oai?verb=GetRecord&metadataPrefix=arXiv&identifier=oai:arXiv.org:"
OAI_NS = {"o": "http://www.openarchives.org/OAI/2.0/", "a": "http://arxiv.org/OAI/arXiv/"}
NEW_ID = r"\d{4}\.\d{4,5}"
OLD_ID = r"[a-z-]+(?:\.[A-Z]{2})?/\d{7}"
ID_RE = re.compile(rf"(?:^|/|:)({NEW_ID}|{OLD_ID})(v\d+)?(?:\.pdf)?/?(?:[?#].*)?$")
PACE_SECONDS = 3.0
RETRY_WAITS = (15, 30, 45)
SMALL_WORDS = {"a", "an", "the", "of", "for", "in", "on", "to", "and", "with", "by", "from", "at", "via", "as"}

# lxml is compiled and ships no types. Loaded by name it is plainly untyped, where an
# import statement fails type checking at every use and wherever lxml is not installed.
etree: Any = importlib.import_module("lxml.etree")
html: Any = importlib.import_module("lxml.html")
Element = Any


class NoHtml(Exception):
    """arXiv serves no usable HTML for the paper."""


def log(message: str) -> None:
    print(message, file=sys.stderr)


# Fetching


class Client:
    """One request every three seconds across every arXiv host."""

    def __init__(self) -> None:
        self.last = 0.0

    def get(self, url: str) -> tuple[bytes, str, str]:
        for wait in (*RETRY_WAITS, None):
            time.sleep(max(0.0, self.last + PACE_SECONDS - time.monotonic()))
            try:
                with urllib.request.urlopen(url, timeout=120) as response:
                    return response.read(), response.headers.get_content_type(), response.geturl()
            except urllib.error.HTTPError as error:
                if error.code == 403:
                    raise SystemExit(f"error: arXiv refused {url} (403); stop and do not retry") from error
                if error.code < 500 or wait is None:
                    raise
                reason = str(error.code)
            except (urllib.error.URLError, TimeoutError) as error:
                if wait is None:
                    raise
                reason = str(error)
            finally:
                self.last = time.monotonic()
            log(f"{reason} from {url}; retrying in {wait} s")
            time.sleep(wait)
        raise AssertionError("unreachable")


def parse_id(text: str) -> tuple[str, str | None]:
    match = ID_RE.search(text.strip())
    if not match:
        raise SystemExit(f"error: no arXiv identifier in {text!r}")
    return match.group(1), match.group(2)


def fetch_metadata(client: Client, arxiv_id: str) -> dict[str, Any]:
    # The OAI identifier of an old paper carries no subject class.
    body, _, _ = client.get(OAI + re.sub(r"\.[A-Z]{2}/", "/", arxiv_id))
    root = etree.fromstring(body, etree.XMLParser(resolve_entities=False, no_network=True))
    record = root.find(".//a:arXiv", OAI_NS)
    if record is None:
        error = root.find("o:error", OAI_NS)
        raise SystemExit(f"error: no arXiv record for {arxiv_id}: {error.text if error is not None else 'unknown'}")

    def text(name: str, node: Element = record) -> str | None:
        found = node.find(f"a:{name}", OAI_NS)
        return " ".join(found.text.split()) if found is not None and found.text else None

    return {
        "title": text("title"),
        "authors": [
            {"family": text("keyname", a), "given": text("forenames", a)}
            for a in record.iterfind("a:authors/a:author", OAI_NS)
        ],
        "categories": (text("categories") or "").split(),
        "journal_doi": text("doi"),
        "journal_ref": text("journal-ref"),
        "license_url": text("license"),
    }


# HTML helpers


def classes(node: Element) -> set[str]:
    return set((node.get("class") or "").split())


def is_element(node: Element) -> bool:
    return isinstance(node.tag, str)


def has_class(name: str) -> str:
    return f'contains(concat(" ", normalize-space(@class), " "), " {name} ")'


def collapse(text: str) -> str:
    return re.sub(r"[ \t\r\n\f]+", " ", text)


def math_tex(node: Element) -> str:
    found = node.xpath('.//*[local-name()="annotation"][@encoding="application/x-tex"]')
    tex = (found[0].text if found else None) or node.get("alttext") or ""
    # A LaTeX comment runs to the end of its line, so it must go before lines are joined.
    tex = re.sub(r"(?<!\\)%[^\n]*(?:\n|$)", "", tex)
    # \text{3$\times$3} is valid TeX, but the inner dollars would end a Markdown formula.
    pieces = re.split(r"(?<!\\)\$", tex)
    if len(pieces) % 2:
        tex = "".join(rf"\({piece}\)" if i % 2 else piece for i, piece in enumerate(pieces))
    return collapse(tex).strip()


def table_safe(tex: str) -> str:
    return re.sub(r"(?<!\\)\|", r"\\vert ", tex.replace(r"\|", r"\Vert "))


def where(node: Element) -> str:
    while node is not None:
        if node.get("id"):
            return node.get("id")
        node = node.getparent()
    return "document"


def in_note(node: Element) -> bool:
    return bool(node.xpath(f"ancestor::*[{has_class('ltx_note')}]"))


# Rendering

BLOCK_TAGS = {
    "article",
    "section",
    "div",
    "p",
    "figure",
    "figcaption",
    "table",
    "ul",
    "ol",
    "dl",
    "blockquote",
    "pre",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
}
SKIP_CLASSES = {
    "ltx_note_mark",
    "ltx_note_type",
    "ltx_tag_note",
    "ltx_listing_data",
    "ltx_rdf",
    "ltx_indexterm",
    "ltx_pagination",
    "ltx_contact_name",
    "ltx_role_newpage",
}


def escape(text: str, in_table: bool = False) -> str:
    text = re.sub(r"([\\`*$<])", r"\\\1", text)
    text = re.sub(r"(?<![^\W_])_|_(?![^\W_])", r"\\_", text)
    text = text.replace("~~", r"\~~").replace("[^", r"\[^").replace("](", r"]\(")
    return text.replace("|", r"\|") if in_table else text


def guard_start(text: str) -> str:
    """Keep prose that opens like a Markdown block from becoming one."""
    text = re.sub(r"^(\d+)([.)])(?=\s)", r"\1\\\2", text)
    return re.sub(r"^([#>+-])(?=[\s#>]|$)", r"\\\1", text)


def wrap(text: str, mark: str) -> str:
    core = text.strip()
    if not core or core.startswith(("$$", "![")) or core.strip("*") == "":
        return text
    lead = text[: len(text) - len(text.lstrip())]
    tail = text[len(text.rstrip()) :]
    return f"{lead}{mark}{core}{mark}{tail}"


def code_span(text: str) -> str:
    runs = [len(run) for run in re.findall(r"`+", text)]
    fence = "`" * (max(runs, default=0) + 1)
    pad = " " if text.startswith("`") or text.endswith("`") else ""
    return f"{fence}{pad}{text}{pad}{fence}"


def join_inline(parts: list[str]) -> str:
    """Keep neighbouring delimiters apart: `$a$$b$` and `**a***b*` parse as something else."""
    out = ""
    for part in parts:
        meets = out.endswith("$") and not out.endswith(("\\$", "$$")) and part.startswith("$") and part[1:2] != "$"
        meets = meets or (out.endswith("*") and part.startswith("*") and not out.endswith("\\*"))
        out += (" " if meets else "") + part
    return out


def indent(block: str, width: int) -> str:
    pad = " " * width
    return "\n".join(pad + line if line else line for line in block.split("\n"))


SVG_CASE = {
    name.lower(): name
    for name in (
        "viewBox",
        "preserveAspectRatio",
        "foreignObject",
        "linearGradient",
        "radialGradient",
        "clipPath",
        "textPath",
        "gradientUnits",
        "gradientTransform",
        "spreadMethod",
        "patternUnits",
        "patternTransform",
        "patternContentUnits",
        "clipPathUnits",
        "markerWidth",
        "markerHeight",
        "markerUnits",
        "refX",
        "refY",
        "textLength",
        "lengthAdjust",
        "startOffset",
        "pathLength",
    )
}
NAMESPACES = {"svg": "http://www.w3.org/2000/svg", "math": "http://www.w3.org/1998/Math/MathML"}


def standalone_svg(node: Element) -> bytes:
    """An inline drawing as a file: the HTML parser drops namespaces and lower-cases names."""

    def copy(source: Element, space: str) -> Element:
        space = NAMESPACES.get(source.tag, space)
        tag = SVG_CASE.get(source.tag, source.tag)
        made = etree.Element(f"{{{space}}}{tag}", nsmap={None: space})
        for key, value in source.attrib.items():
            if ":" not in key and key != "xmlns":
                made.set(SVG_CASE.get(key, key), value)
        made.text = source.text
        inner = "http://www.w3.org/1999/xhtml" if tag == "foreignObject" else space
        for child in source:
            if is_element(child):
                made_child = copy(child, inner)
                made_child.tail = child.tail
                made.append(made_child)
        return made

    return etree.tostring(copy(node, NAMESPACES["svg"]))


class Renderer:
    def __init__(self) -> None:
        self.images: dict[str, str] = {}
        self.inline_svgs: dict[str, bytes] = {}
        self.notes: list[str] = []
        self.gaps: list[dict[str, str]] = []
        self.table_depth = 0

    def gap(self, kind: str, node: Element, detail: str) -> None:
        self.gaps.append({"kind": kind, "where": where(node), "detail": collapse(detail).strip()[:200]})

    # Images

    def image_name(self, source: str) -> str:
        if source in self.images:
            return self.images[source]
        if source.startswith("data:"):
            kind = re.match(r"data:image/([a-z]+)", source)
            name = f"embedded-{len(self.images) + 1}.{kind.group(1) if kind else 'bin'}"
        else:
            parts = [unquote(part) for part in urlsplit(source).path.split("/") if part not in ("", ".", "..")]
            name = re.sub(r"[^\w.-]", "-", parts[-1])
            if name in self.images.values():
                name = re.sub(r"[^\w.-]", "-", "-".join(parts))
        self.images[source] = name
        return name

    def image(self, node: Element) -> str:
        figure = node.xpath("ancestor::figure[1]")
        tag: list[Element] = figure[0].xpath(f"./figcaption//*[{has_class('ltx_tag')}]") if figure else []
        alt = collapse(tag[0].text_content()).strip(" :.") if tag else (node.get("alt") or "").strip()
        alt = re.sub(r"[\[\]\\]", "", alt) or "Figure"
        if node.tag == "svg":
            name = f"{where(node)}-{len(self.inline_svgs) + 1}.svg".replace("/", "-")
            self.inline_svgs[name] = standalone_svg(node)
            return f"![{alt}](img/{name})"
        source = node.get("src") or node.get("data")
        if not source:
            self.gap("figure", node, "an image with no address")
            return ""
        return f"![{alt}](img/{self.image_name(source)})"

    # Inline content

    def inline(self, node: Element) -> str:
        parts = [self.text(node.text)]
        for child in node:
            if is_element(child):
                parts.append(self.inline_element(child))
            parts.append(self.text(child.tail))
        return join_inline(parts)

    def text(self, value: str | None) -> str:
        return escape(collapse(value), self.table_depth > 0) if value else ""

    def inline_element(self, node: Element) -> str:
        names = classes(node)
        if names & SKIP_CLASSES or node.tag in ("script", "style", "button"):
            return ""
        if "ltx_ERROR" in names or "ltx_missing" in names:
            self.gap("arxiv-error", node, f"arXiv could not convert: {node.text_content()}")
        if node.tag == "math":
            tex = math_tex(node)
            if not tex:
                self.gap("equation", node, "an equation with no LaTeX source")
                return self.text(node.text_content())
            if node.get("display") == "block" and not self.table_depth:
                return f"\n\n$$\n{tex}\n$$\n\n"
            return f"${table_safe(tex) if self.table_depth else tex}$"
        if node.tag in ("img", "object", "embed", "svg"):
            return self.image(node)
        if node.tag == "br":
            return "<br>" if self.table_depth else "\\\n"
        if "ltx_note" in names:
            return self.note(node, names)
        if "ltx_rule" in names:
            return ""
        if node.tag == "table" or "ltx_tabular" in names:
            return self.flat_table(node)
        if self.table_depth and node.tag in ("p", "div", "li"):
            return self.inline(node).strip() + ("<br>" if node.getnext() is not None else "")
        if node.tag == "a":
            return self.link(node)
        if node.tag in ("sup", "sub"):
            body = self.inline(node).strip()
            return f"<{node.tag}>{body}</{node.tag}>" if body else ""
        if names & {"ltx_font_typewriter", "ltx_verbatim"} or node.tag == "code":
            raw = collapse(node.text_content())
            if raw.strip() and not node.xpath(".//math|.//a|.//br|.//*[contains(@class,'ltx_note')]"):
                code = code_span(raw.strip())
                return raw[: len(raw) - len(raw.lstrip())] + (code.replace("|", r"\|") if self.table_depth else code)
        body = self.inline(node)
        outer = {name for a in node.iterancestors() for name in classes(a)}
        if "ltx_font_bold" in names and "ltx_font_bold" not in outer and "ltx_title" not in outer:
            body = wrap(body, "**")
        if "ltx_font_italic" in names and "ltx_font_italic" not in outer:
            body = wrap(body, "*")
        return body

    def link(self, node: Element) -> str:
        target = node.get("href") or ""
        body = self.inline(node)
        if not target.startswith(("http://", "https://", "mailto:")) or not body.strip():
            return body
        target = target.replace("(", "%28").replace(")", "%29").replace(" ", "%20")
        if re.search(r"arxiv\.org/html/[^#]*#", target):
            return body
        if collapse(node.text_content()).strip() == node.get("href"):
            return f"<{target}>"
        return f"[{body.strip()}]({target})"

    def note(self, node: Element, names: set[str]) -> str:
        content = node.xpath(f".//*[{has_class('ltx_note_content')}]")
        mark = node.xpath(f"./*[{has_class('ltx_note_mark')}]")
        if "ltx_role_footnotemark" in names or not content:
            label = collapse(mark[0].text_content()).strip() if mark else ""
            return f"<sup>{escape(label)}</sup>" if label else ""
        depth, self.table_depth = self.table_depth, 0
        index = len(self.notes)
        self.notes.append("")
        self.notes[index] = "\n\n".join(self.blocks(content[0]))
        self.table_depth = depth
        return f"[^{index + 1}]"

    # Blocks

    def is_block(self, node: Element) -> bool:
        if node.tag in ("math", "svg") or classes(node) & (SKIP_CLASSES | {"ltx_note"}):
            return False
        if node.tag in BLOCK_TAGS or "ltx_listing" in classes(node):
            return True
        return any(is_element(child) and self.is_block(child) for child in node)

    def blocks(self, node: Element) -> list[str]:
        """Render a container, splitting runs of inline content at each block child."""
        out: list[str] = []
        run: list[str] = [self.text(node.text)]

        def flush() -> None:
            for piece in re.split(r"\n{2,}", join_inline(run)):
                piece = piece.strip().removesuffix("\\").rstrip()
                if piece:
                    out.append(guard_start(re.sub(r"(?<=\S) {2,}(?=\S)", " ", re.sub(r" +\n", "\n", piece))))
            run.clear()

        for child in node:
            if is_element(child):
                if self.is_block(child):
                    flush()
                    out.extend(self.block(child))
                else:
                    run.append(self.inline_element(child))
            run.append(self.text(child.tail))
        flush()
        return out

    def block(self, node: Element) -> list[str]:
        names = classes(node)
        if re.fullmatch(r"h[1-6]", node.tag):
            return self.heading(node, names)
        if "ltx_authors" in names:
            return self.authors(node)
        if "ltx_listing" in names or node.tag == "pre":
            return self.listing(node, names)
        if names & {"ltx_equation", "ltx_equationgroup", "ltx_eqn_table"}:
            return self.equations(node)
        if node.tag == "table":
            return self.table(node)
        if "ltx_biblist" in names:
            return ["\n".join(self.bibitem(item) for item in node.iterchildren("li"))]
        if node.tag in ("ul", "ol"):
            return self.item_list(node)
        if node.tag == "dl":
            return self.description(node)
        if node.tag == "blockquote":
            return ["\n".join(f"> {line}".rstrip() for line in "\n\n".join(self.blocks(node)).split("\n"))]
        if "ltx_theorem" in names or "ltx_proof" in names:
            return self.theorem(node)
        return self.blocks(node)

    def heading(self, node: Element, names: set[str]) -> list[str]:
        body = self.inline(node).replace("\\\n", " ").strip()
        if not body:
            return []
        if "ltx_title_document" in names:
            return [f"# {body}"]
        if "ltx_title_abstract" in names:
            return [f"## {body}"]
        depth = len(node.xpath("ancestor::section"))
        if not depth:
            return [f"**{body}**"]
        return [f"{'#' * min(6, depth + 1)} {body}"]

    def theorem(self, node: Element) -> list[str]:
        """The run-in title opens the first paragraph, as in print."""
        title = node.xpath(f"./*[{has_class('ltx_title')}]")
        if not title:
            return self.blocks(node)
        label = self.inline(title[0]).strip().strip("*")
        tail = title[0].tail
        body: list[str] = [self.text(tail).strip()] if tail and tail.strip() else []
        for child in node:
            if child is not title[0] and is_element(child):
                body.extend(self.block(child) if self.is_block(child) else [self.inline_element(child)])
        label = f"**{label}**" if label else ""
        if body and not body[0].startswith(("$$", "- ", "|", "#", "!", "```", "1. ")):
            return [f"{label} {body[0]}".strip(), *body[1:]]
        return [block for block in (label, *body) if block]

    def authors(self, node: Element) -> list[str]:
        out: list[str] = []
        for person in node.xpath(f".//*[{has_class('ltx_creator')}]"):
            name = person.xpath(f"./*[{has_class('ltx_personname')}]")
            line = self.inline(name[0]).replace("\\\n", " ").strip() if name else ""
            rest = [
                self.inline_element(part).replace("\\\n", " ").strip()
                for child in person
                if is_element(child) and child not in name
                for part in child.xpath(f".//*[{has_class('ltx_contact')}]") or [child]
            ]
            marks = "".join(part for part in rest if part.startswith("[^"))
            details = ", ".join(re.sub(r"\s+", " ", part) for part in rest if part and not part.startswith("[^"))
            out.append(re.sub(r"\s+", " ", f"- {line}{marks}" + (f" ({details})" if details else "")))
        return ["\n".join(out)] if out else self.blocks(node)

    def listing(self, node: Element, names: set[str]) -> list[str]:
        data = node.xpath('.//a[starts-with(@href, "data:text/plain")]')
        language = next((n.removeprefix("ltx_lst_language_").lower() for n in names if "lst_language" in n), "")
        raw: str | None = None
        if data and ";base64," in data[0].get("href"):
            raw = base64.b64decode(data[0].get("href").split(",", 1)[1]).decode("utf-8", "replace")
        elif node.tag == "pre" or "ltx_lstlisting" in names:
            rows = node.xpath(f".//*[{has_class('ltx_listingline')}]")
            raw = "\n".join(line.text_content().strip("\n") for line in rows) if rows else node.text_content()
        if raw is not None:
            fence = "`" * max(3, *(len(run) + 1 for run in re.findall(r"`+", raw)), 3)
            return [f"{fence}{language or 'text'}\n{raw.strip(chr(10))}\n{fence}"]
        # An algorithm: its lines hold mathematics, which a code fence would not render.
        out: list[str] = []
        lines: list[str] = []
        for line in node.xpath(f".//*[{has_class('ltx_listingline')}]"):
            # Indentation is in fixed-width spaces, which a bare strip() would take.
            parts = self.blocks(line) if self.is_block(line) else [collapse(self.inline(line)).strip(" ")]
            for part in filter(None, parts):
                if part.startswith("$$"):
                    out.extend(filter(None, ("\\\n".join(lines), part)))
                    lines = []
                else:
                    lines.append(part.replace("\u00a0", "&nbsp;"))
        out.extend(filter(None, ["\\\n".join(lines)]))
        return out or self.blocks(node)

    def equations(self, node: Element) -> list[str]:
        out: list[str] = []
        for row in node.xpath(f".//tr[{has_class('ltx_eqn_row')}]"):
            tex: list[str] = []
            tag = ""
            for cell in row.iterchildren("td", "th"):
                label = cell.xpath(f".//*[{has_class('ltx_tag_equation')}]")
                if label:
                    tag = re.sub(r"^\((.*)\)$", r"\1", collapse(label[0].text_content()).strip())
                    continue
                tex.append(self.equation_cell(cell))
            body = " ".join(part for part in tex if part)
            if body:
                number = rf" \tag{{{tag}}}" if tag else ""
                out.append(f"$$\n{body}{number}\n$$")
        return out

    def equation_cell(self, cell: Element) -> str:
        parts: list[str] = []

        def prose(value: str | None) -> None:
            if value and value.strip():
                escaped = re.sub(r"([#%&_$])", r"\\\1", collapse(value))
                parts.append(rf"\text{{{escaped}}}")

        def walk(node: Element) -> None:
            prose(node.text)
            for child in node:
                if is_element(child):
                    if child.tag == "math":
                        parts.append(re.sub(r"^\\displaystyle(?![a-zA-Z])\s*", "", math_tex(child)))
                    elif child.tag in ("img", "svg", "object"):
                        self.gap("equation", child, "an image inside an equation")
                    elif not classes(child) & SKIP_CLASSES:
                        walk(child)
                prose(child.tail)

        walk(cell)
        return " ".join(parts)

    def item_list(self, node: Element) -> list[str]:
        items: list[str] = []
        loose = False
        for item in node.iterchildren("li"):
            tags = item.xpath(f"./*[{has_class('ltx_tag_item')}]")
            label = collapse(tags[0].text_content()).strip() if tags else ""
            for tag in tags:
                tag.tag = "span"
                tag.set("class", "ltx_indexterm")
            marker = "-"
            if re.fullmatch(r"\d+\.", label):
                marker = label
            elif re.search(r"[^\W_]", label):
                marker = f"- {escape(label)}"
            width = len(marker) + 1 if marker == label else 2
            body = self.blocks(item)
            loose = loose or len(body) > 1
            first, rest = (body[0], body[1:]) if body else ("", [])
            items.append("\n\n".join([f"{marker} {indent(first, width).lstrip()}", *(indent(b, width) for b in rest)]))
        return [("\n\n" if loose else "\n").join(items)] if items else []

    def description(self, node: Element) -> list[str]:
        items: list[str] = []
        for child in node:
            if child.tag == "dt":
                items.append(f"- {wrap(self.inline(child).strip().strip('*'), '**')}")
            elif child.tag == "dd":
                body = self.blocks(child)
                if body and items:
                    items[-1] = "\n\n".join([f"{items[-1]} {body[0]}", *(indent(b, 2) for b in body[1:])])
                elif body:
                    items.append(f"- {body[0]}")
        return ["\n\n".join(items)] if items else []

    def bibitem(self, node: Element) -> str:
        tag = node.xpath(f"./*[{has_class('ltx_tag_bibitem')}]")
        label = collapse(tag[0].text_content()).strip() if tag else ""
        blocks = node.xpath(f"./*[{has_class('ltx_bibblock')}]")
        body = " ".join(" ".join(self.inline(b).split()) for b in blocks)
        if label and not label.startswith("["):
            label = f"[{label}]"
        return f"- {escape(label)} {body}".replace("-  ", "- ")

    # Tables

    @staticmethod
    def rows(node: Element) -> list[Element]:
        return [
            row
            for row in node.xpath(f".//tr|.//*[{has_class('ltx_tr')}]")
            if row.xpath(f"ancestor::*[self::table or {has_class('ltx_tabular')}][1]")[0] is node
        ]

    @staticmethod
    def cells(row: Element) -> list[Element]:
        return [cell for cell in row if is_element(cell) and (cell.tag in ("td", "th") or "ltx_td" in classes(cell))]

    def flat_table(self, node: Element) -> str:
        """A table inside running text or a cell, used in LaTeX to break lines."""
        self.table_depth += 1
        lines = [" ".join(filter(None, (self.inline(c).strip() for c in self.cells(r)))) for r in self.rows(node)]
        self.table_depth -= 1
        return "<br>".join(filter(None, lines))

    def table(self, node: Element) -> list[str]:
        rows = self.rows(node)
        if not rows:
            return self.blocks(node)
        # LaTeX authors often wrap a whole table in a one-cell table to scale it.
        if len(rows) == 1 and len(self.cells(rows[0])) == 1 and node.xpath(".//table"):
            return self.blocks(self.cells(rows[0])[0])
        self.table_depth += 1
        content = {
            cell: re.sub(r"\s*\n\s*", " ", self.inline(cell)).strip() for row in rows for cell in self.cells(row)
        }
        self.table_depth -= 1
        lines = [
            "| " + " | ".join("" if cell is None else content[cell] for cell in row) + " |" for row in self.grid(node)
        ]
        lines.insert(1, "|" + " --- |" * len(self.grid(node)[0]))
        return ["\n".join(lines)]

    @classmethod
    def grid(cls, node: Element) -> list[list[Element | None]]:
        """Markdown has no merged cells, so a merged cell stands in every place it
        covers, except one spanning a whole row, which is a heading and stands once."""
        rows = cls.rows(node)
        places: dict[tuple[int, int], Element | None] = {}
        for y, row in enumerate(rows):
            x = 0
            for cell in cls.cells(row):
                while (y, x) in places:
                    x += 1
                wide, tall = (max(1, int(cell.get(name) or 1)) for name in ("colspan", "rowspan"))
                for dy in range(min(tall, len(rows) - y)):
                    for dx in range(wide):
                        places[y + dy, x + dx] = cell
                x += wide
        width = max((x for _, x in places), default=0) + 1
        out: list[list[Element | None]] = [[places.get((y, x)) for x in range(width)] for y in range(len(rows))]
        for row in out:
            if width > 1 and row[0] is not None and all(cell is row[0] for cell in row):
                row[1:] = [None] * (width - 1)
        return out

    def document(self, article: Element, source_line: str) -> str:
        blocks = self.blocks(article)
        at = next((i for i, block in enumerate(blocks) if block.startswith("## ")), min(1, len(blocks)))
        blocks.insert(at, source_line)
        notes: list[str] = []
        for number, body in enumerate(self.notes, 1):
            first, *rest = body.split("\n")
            notes.append("\n".join([f"[^{number}]: {first}", *(f"    {line}" if line else line for line in rest)]))
        return "\n\n".join([*blocks, *notes]) + "\n"


# Checking: the HTML is counted on its own terms, then looked for in the Markdown


IMAGE_LINK = r"\]\(img/([^)]+)\)"


def outside_fences(markdown: str) -> str:
    return re.sub(r"(?ms)^ *(`{3,})[^\n]*\n.*?^ *\1 *$", "", markdown)


def without_display(markdown: str) -> str:
    return re.sub(r"(?ms)^[ >]*\$\$$.*?^[ >]*\$\$$", "", markdown)


def squash(text: str) -> str:
    text = unicodedata.normalize("NFKC", text)
    return "".join(ch for ch in text if ch.isalnum()).casefold()


def markdown_text(markdown: str) -> str:
    text = re.sub(r"(?s)(?<!\\)\$\$.*?(?<!\\)\$\$", "", markdown)
    text = re.sub(r"(?s)(?<!\\)\$.+?(?<!\\)\$", "", text)
    text = re.sub(r"!\[[^\]]*\]\([^)]*\)", "", text)
    text = re.sub(r"\]\((?:https?|mailto)[^)\s]*\)", "]", text)
    text = re.sub(r"\[\^\d+\]", "", text)
    text = re.sub(r"</?(?:sup|sub|br)\b[^>]*>", "", text)
    return squash(text.replace("&nbsp;", ""))


def source_segments(article: Element) -> list[tuple[Element, str]]:
    """Every run of prose between equations and notes, which the Markdown must hold."""
    holders = (
        f"//article//*[self::p or self::figcaption or self::td or self::th or self::dt or "
        f"self::h1 or self::h2 or self::h3 or self::h4 or self::h5 or self::h6 or "
        f"{has_class('ltx_bibblock')} or {has_class('ltx_note_content')} or {has_class('ltx_listingline')}]"
    )
    out: list[tuple[Element, str]] = []
    for holder in article.getroottree().xpath(holders):
        pieces = [""]

        def walk(node: Element, pieces: list[str] = pieces) -> None:
            pieces[-1] += node.text or ""
            for child in node:
                if is_element(child):
                    names = classes(child)
                    breaks = child.tag in ("math", "svg", "table", "p", "br") or names & {"ltx_note", "ltx_listing"}
                    if breaks:
                        pieces.append("")
                    elif not names & (SKIP_CLASSES | {"ltx_tag_equation", "ltx_tag_item"}):
                        walk(child)
                pieces[-1] += child.tail or ""

        walk(holder)
        out.extend((holder, piece) for piece in pieces if squash(piece))
    return out


def check(article: Element, markdown: str, folder: Path) -> tuple[dict[str, Any], list[dict[str, str]]]:
    plain = outside_fences(markdown)
    gaps: list[dict[str, str]] = []

    def count(selector: str) -> int:
        return len(article.xpath(selector))

    tables = [
        t
        for t in article.xpath(f".//table[{has_class('ltx_tabular')}]")
        if not t.xpath(f"ancestor::table[{has_class('ltx_tabular')}]") and not in_note(t)
    ]
    wrappers = [
        t
        for t in tables
        if len(Renderer.rows(t)) == 1 and len(Renderer.cells(Renderer.rows(t)[0])) == 1 and t.xpath(".//table")
    ]
    inner = [
        n
        for w in wrappers
        for n in w.xpath("./*/tr/td/descendant::table|./tr/td/descendant::table")
        if n.xpath(f"ancestor::table[{has_class('ltx_tabular')}][1]")[0] is w
    ]
    # A merged cell is written once for every place it covers, and so is all it holds.
    copies = Counter(cell for t in tables + inner for row in Renderer.grid(t) for cell in row if cell is not None)

    def written(node: Element) -> int:
        return next((copies[a] for a in node.iterancestors() if a in copies), 1)

    display = [
        row
        for row in article.xpath(f".//tr[{has_class('ltx_eqn_row')}]")
        if row.xpath(".//math")
        or any(squash(cell.text_content()) for cell in row if not cell.xpath(f".//*[{has_class('ltx_tag_equation')}]"))
    ]
    loose_display = [
        m for m in article.xpath('.//math[@display="block"]') if not m.xpath("ancestor::table|ancestor::svg")
    ]
    images = article.xpath(".//*[self::img or self::object or self::embed or self::svg][not(ancestor::svg)]")
    sources = {(n.get("src") or n.get("data")) for n in images if n.tag != "svg"}
    counts: dict[str, dict[str, int]] = {
        "sections": {
            "html": count(f".//section/*[{has_class('ltx_title')}]"),
            "markdown": len(re.findall(r"(?m)^#{2,6} ", plain)) - count(f".//*[{has_class('ltx_title_abstract')}]"),
        },
        "display_equations": {
            "html": len(display) + len(loose_display),
            "markdown": len(re.findall(r"(?m)^[ >]*\$\$$", plain)) // 2,
        },
        "inline_equations": {
            "html": sum(written(m) for m in article.xpath(".//math[not(ancestor::svg)]"))
            - len(loose_display)
            - sum(len(row.xpath(".//math")) for row in display),
            "markdown": len(re.findall(r"(?<![\\$])\$(?!\$)(?:\\.|[^$\\])+\$(?!\$)", without_display(plain))),
        },
        "images": {
            "html": sum(written(n) for n in images),
            "markdown": len(re.findall(IMAGE_LINK, plain)),
        },
        "tables": {
            "html": len(tables) - len(wrappers) + len(inner),
            "markdown": len(re.findall(r"(?m)^ *\|(?: --- \|)+$", plain)),
        },
        "references": {
            "html": count(f".//li[{has_class('ltx_bibitem')}]"),
            "markdown": reference_lines(plain),
        },
        "code_listings": {
            "html": count(f".//*[{has_class('ltx_lstlisting')} and {has_class('ltx_listing')}]|.//pre"),
            "markdown": len(re.findall(r"(?m)^ *`{3,}[^`\n]+$", markdown)),
        },
    }
    for kind, pair in counts.items():
        if pair["html"] != pair["markdown"]:
            gaps.append(
                {
                    "kind": "count",
                    "where": kind,
                    "detail": f"{pair['html']} in the HTML, {pair['markdown']} in the Markdown",
                }
            )

    tight = re.sub(r"\s+", "", plain)
    wanted = Counter(
        re.sub(r"\s+", "", re.sub(r"^\\displaystyle(?![a-zA-Z])", "", math_tex(m)))
        for m in article.xpath(".//math[not(ancestor::svg)]")
    )
    found = 0
    for node in article.xpath(".//math[not(ancestor::svg)]"):
        tex = re.sub(r"\s+", "", re.sub(r"^\\displaystyle(?![a-zA-Z])", "", math_tex(node)))
        cell = re.sub(r"\s+", "", table_safe(math_tex(node)))
        present = tight.count(tex) + (tight.count(cell) if cell != tex else 0) if tex else 0
        if present >= max(1, wanted[tex]):
            found += 1
        else:
            gaps.append({"kind": "equation", "where": where(node), "detail": tex[:200] or "no LaTeX source"})
    counts["equations"] = {"html": sum(wanted.values()), "markdown": found}

    body = markdown_text(plain)
    whole = body + squash(markdown)
    segments = source_segments(article)
    missing = [(node, text) for node, text in segments if squash(text) not in whole]
    for node, text in missing:
        gaps.append({"kind": "text", "where": where(node), "detail": collapse(text).strip()[:200]})
    counts["text_runs"] = {"html": len(segments), "markdown": len(segments) - len(missing)}

    for name in sorted(set(re.findall(IMAGE_LINK, plain))):
        target = folder / "img" / name
        if not target.is_file() or not looks_like_image(target.read_bytes()):
            gaps.append({"kind": "image", "where": f"img/{name}", "detail": "missing, or not an image"})
    counts["image_files"] = {
        "html": len(sources) + sum(n.tag == "svg" for n in images),
        "markdown": len(set(re.findall(IMAGE_LINK, plain))),
    }
    return counts, gaps


def reference_lines(plain: str) -> int:
    parts = re.split(r"(?mi)^#{2,6} (?:references|bibliography|literature cited|works cited)[^\n]*$", plain)
    return len(re.findall(r"(?m)^- \[", parts[-1])) if len(parts) > 1 else len(re.findall(r"(?m)^- \[", plain))


def looks_like_image(data: bytes) -> bool:
    if data.startswith((b"\x89PNG", b"\xff\xd8\xff", b"GIF8", b"RIFF", b"%PDF")):
        return True
    return b"<svg" in data[:4096]


# Naming and writing


def ascii_slug(text: str) -> str:
    text = unicodedata.normalize("NFKD", re.sub(r"\$[^$]*\$", " ", text)).encode("ascii", "ignore").decode()
    return re.sub(r"[^a-z0-9]+", "-", text.lower().replace("'", "")).strip("-")


def title_slug(title: str, fallback: str) -> str:
    slug = ascii_slug(title)
    if len(slug) > 60:
        slug = "-".join(word for word in slug.split("-") if word not in SMALL_WORDS)
    while len(slug) > 80 and "-" in slug:
        slug = slug.rsplit("-", 1)[0]
    return slug or ascii_slug(fallback)


def author_tag(authors: list[dict[str, Any]]) -> str:
    names = [ascii_slug(a["family"] or "") or "unknown" for a in authors]
    if not names:
        return "unknown"
    return names[0] if len(names) == 1 else "-".join(names) if len(names) == 2 else f"{names[0]}-et-al"


def existing(out: Path, arxiv_id: str, version: str) -> Path | None:
    for record in sorted(out.glob("*/arxiv.json")):
        try:
            data = json.loads(record.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        if data.get("id") == arxiv_id and data.get("version") == version:
            return record.parent
    return None


def load_article(body: bytes) -> tuple[Element, Element]:
    root = html.fromstring(body, parser=html.HTMLParser(encoding="utf-8"))
    articles = root.xpath(f"//article[{has_class('ltx_document')}]")
    if not articles or len(squash(articles[0].text_content())) < 500:
        raise NoHtml
    return root, articles[0]


def page_version(root: Element, arxiv_id: str) -> str | None:
    marks = root.xpath('//*[@id="watermark-tr"]')
    match = re.search(rf"{re.escape(arxiv_id.split('/')[-1])}(v\d+)", marks[0].text_content()) if marks else None
    return match.group(1) if match else None


def page_date(root: Element) -> str | None:
    marks = root.xpath('//*[@id="watermark-tr"]')
    match = re.search(r"(\d{1,2} [A-Z][a-z]{2} \d{4})\s*$", marks[0].text_content()) if marks else None
    return dt.datetime.strptime(match.group(1), "%d %b %Y").date().isoformat() if match else None


def submission_year(arxiv_id: str) -> int:
    """The identifier dates the first version; the OAI record's `created` dates the latest."""
    digits = arxiv_id.split("/")[-1][:2]
    return (1900 if int(digits) > 90 else 2000) + int(digits)


def page_license(root: Element) -> str | None:
    marks = root.xpath('//*[@id="license-tr"]')
    return re.sub(r"^License:\s*", "", collapse(marks[0].text_content()).strip()) or None if marks else None


def emit(payload: dict[str, Any]) -> None:
    print(json.dumps(payload, ensure_ascii=False, indent=2))


def convert(source: str, out: Path, rebuild: bool) -> int:
    arxiv_id, asked = parse_id(source)
    if asked and not rebuild and (folder := existing(out, arxiv_id, asked)):
        emit({"status": "present", "id": arxiv_id, "version": asked, "folder": str(folder)})
        return 0

    client = Client()
    page = f"https://arxiv.org/html/{arxiv_id}{asked or ''}"
    log(f"fetching {page}")
    no_html: dict[str, Any] = {
        "status": "no-html",
        "id": arxiv_id,
        "version": asked,
        "abstract": f"https://arxiv.org/abs/{arxiv_id}{asked or ''}",
        "pdf": f"https://arxiv.org/pdf/{arxiv_id}{asked or ''}",
    }
    try:
        body, _, _ = client.get(page)
        root, article = load_article(body)
    except NoHtml:
        emit({**no_html, "title": fetch_metadata(client, arxiv_id)["title"]})
        return 4
    except urllib.error.HTTPError as error:
        if error.code == 404:
            # The page answers 404 both without HTML and without a paper; the record tells them apart.
            emit({**no_html, "title": fetch_metadata(client, arxiv_id)["title"]})
            return 4
        raise
    version = page_version(root, arxiv_id) or asked
    if not version:
        raise SystemExit("error: the page does not state its version; name one, as in 2502.12018v4")
    if asked and version != asked:
        raise SystemExit(f"error: asked for {asked}, arXiv served {version}")
    previous = existing(out, arxiv_id, version)
    if previous and not rebuild:
        emit({"status": "present", "id": arxiv_id, "version": version, "folder": str(previous)})
        return 0

    metadata = fetch_metadata(client, arxiv_id)
    slug = title_slug(metadata["title"] or "", arxiv_id)
    folder = previous or out / slug
    if not previous and folder.exists():
        folder = out / f"{slug}-{version}"
    stem = f"{author_tag(metadata['authors'])}.{submission_year(arxiv_id)}.{slug}"
    license_url = metadata["license_url"]
    license_name = page_license(root) or license_url
    is_open = "creativecommons.org" in (license_url or "")

    renderer = Renderer()
    line = f"Source: <https://arxiv.org/abs/{arxiv_id}{version}>. License: {license_name or 'not stated'}."
    # Rendering marks list labels as consumed, and the check needs them untouched.
    markdown = renderer.document(load_article(body)[1], line)

    (folder / "img").mkdir(parents=True, exist_ok=True)
    (folder / "source.html").write_bytes(body)
    gaps = renderer.gaps
    for name, data in renderer.inline_svgs.items():
        (folder / "img" / name).write_bytes(data)
    for address, name in renderer.images.items():
        if address.startswith("data:"):
            head, _, payload = address.partition(",")
            (folder / "img" / name).write_bytes(
                base64.b64decode(payload) if head.endswith("base64") else unquote(payload).encode()
            )
            continue
        base = (
            "https://arxiv.org/html/"
            if address.startswith(arxiv_id)
            else f"https://arxiv.org/html/{arxiv_id}{version}/"
        )
        url = urljoin(base, address)
        log(f"figure {name}")
        try:
            (folder / "img" / name).write_bytes(client.get(url)[0])
        except urllib.error.URLError as error:
            gaps.append({"kind": "image", "where": f"img/{name}", "detail": f"{url}: {error}"})
    if not any((folder / "img").iterdir()):
        (folder / "img").rmdir()
    (folder / f"{stem}.md").write_text(markdown, encoding="utf-8")

    record: dict[str, Any] = {
        "id": arxiv_id,
        "version": version,
        "doi": f"10.48550/arxiv.{arxiv_id.lower()}",
        **metadata,
        "year": submission_year(arxiv_id),
        "version_date": page_date(root),
        "license": license_name,
        "reuse": "license" if is_open else "link-only",
        "source": page if asked else page + version,
        "retrieved": dt.datetime.now(dt.UTC).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "markdown": f"{stem}.md",
        "conversion_gaps": gaps,
    }
    return report(folder, record, article, "converted")


def report(folder: Path, record: dict[str, Any], article: Element, status: str) -> int:
    markdown = (folder / record["markdown"]).read_text(encoding="utf-8")
    counts, gaps = check(article, markdown, folder)
    record["counts"], record["check_gaps"] = counts, gaps
    record["checked"] = dt.datetime.now(dt.UTC).strftime("%Y-%m-%dT%H:%M:%SZ")
    (folder / "arxiv.json").write_text(json.dumps(record, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    emit(
        {
            "status": status,
            "id": record["id"],
            "version": record["version"],
            "title": record["title"],
            "folder": str(folder),
            "markdown": record["markdown"],
            "license": record["license"],
            "reuse": record["reuse"],
            "counts": counts,
            "arxiv_gaps": record["conversion_gaps"],
            "check_gaps": gaps,
        }
    )
    return 3 if gaps or record["conversion_gaps"] else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("source", nargs="?", help="an arXiv identifier or address, with or without a version")
    parser.add_argument("--out", type=Path, help="directory that holds one folder per paper")
    parser.add_argument("--rebuild", action="store_true", help="convert again over an existing folder")
    parser.add_argument("--check", type=Path, metavar="PAPER_DIR", help="check a folder again after editing it")
    args = parser.parse_args()
    if bool(args.source) == bool(args.check):
        parser.error("give an identifier or --check, not both")
    if args.check:
        folder: Path = args.check.expanduser()
        record = json.loads((folder / "arxiv.json").read_text(encoding="utf-8"))
        return report(folder, record, load_article((folder / "source.html").read_bytes())[1], "checked")
    root = os.environ.get("AGENT_ARTIFACTS_DIR") or str(Path.cwd() / ".local/data/agentartifacts")
    out: Path = (args.out or Path(root) / "arxiv").expanduser()
    try:
        return convert(args.source, out, args.rebuild)
    except (urllib.error.URLError, TimeoutError) as error:
        print(f"error: {getattr(error, 'url', '') or 'request'}: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
