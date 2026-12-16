---
name: doc-cleaner
description: Strip site chrome from a Markdown document converted from a web page, leaving only the article. Use when Markdown captured from a web page still carries navigation, subscribe banners, share buttons, ads, promos, or comment sections, whether the document is a file on disk or pasted inline.
metadata:
  argument-hint: "path to the captured Markdown file, or the pasted document"
---

# Markdown Document Cleaner

**Chrome** is everything the site wraps around the article: navigation,
subscribe banners, share buttons, like and comment counters, ads, promos,
comment sections, footers.

Cleaning is excision of chrome, never revision of the article. Surviving
content is copied **verbatim**, byte for byte — including its typos, its
heading levels, its list numbering, and anything a linter would flag.

## Steps

1. **Read the whole document** and locate the content spine: the primary `h1`
   through the last line of body content. Done when you can name the first and
   last line of every chrome region lying outside that spine.

2. **Mark the chrome ranges** using the two lists below. Done when every line of
   the document is assigned to exactly one of: spine, or a marked range.

3. **Cut the marked ranges** by line range, leaving everything else untouched.
   Done when the change is a pure deletion: a diff of before against after
   contains no added lines.

4. **Verify.** Grep the result for this site's chrome wording — the banner text,
   subscribe and share phrasing, counter labels, sponsor names. Done when that
   grep returns zero and every heading of the original body survives.

5. **Deliver by input type.** Given a file path, rewrite that file in place and
   report only a summary: lines removed, what was removed, what survived. Given
   pasted text, return the cleaned Markdown as a single string, unwrapped.

## Cut

- Navigation bars, breadcrumbs, menus
- Site headers (logos, search bars) and footers (copyright, site maps, legal links)
- Sidebars: related articles, popular posts, author bios, sidebar tables of contents
- Advertisements, sponsor blocks, and promotional sections
- Share buttons, follow links, feeds, subscriber facepiles
- Like, comment, and restack counters
- Cookie banners, subscription forms, login and signup prompts
- Comments sections
- Pagination and "back to top" links
- Categories and tags

## Keep

- Any YAML frontmatter already at the top of the file: it carries capture
  provenance, and outranks every rule in **Cut**
- The primary `h1` title and the subtitle beneath it
- The byline block directly under the title — author, publication date, and
  publication name — while cutting the avatar images and counters around it
- All body text: paragraphs, lists, blockquotes
- Subheadings structuring the main content
- Code blocks, verbatim
- Images, figures, captions, and tables inside the main content
- Reference and footnote lists
- Inline links belonging to the article text
