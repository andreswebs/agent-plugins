# The readings file

JSON Lines, one object per text whose existence was confirmed, main and
alternative readings alike. A text used by several entries has one line. The
shape is a bibliographic record, so a tool that files records into a reference
manager can take the file as it is. Every field is present; what was not
confirmed is `null`.

```json
{
  "input": "Grinstead and Snell, Introduction to Probability",
  "input_kind": "string",
  "doi": null,
  "resolved_by": "document",
  "title": "Introduction to Probability",
  "authors": [{"family": "Grinstead", "given": "Charles M."}, {"family": "Snell", "given": "J. Laurie"}],
  "year": 2006,
  "venue": null,
  "issn": [],
  "type": "book",
  "publisher": null,
  "language": "en",
  "ids": {"openalex": null, "pmid": null, "scielo_pid": null, "lexml_urn": null, "isbn": null, "report_number": null, "bill_number": null, "url": "https://math.dartmouth.edu/~prob/prob/prob.pdf", "preprint_doi": null},
  "accessed": "2026-12-16",
  "citation_key": null,
  "oa": {"is_oa": true, "status_openalex": null, "status_unpaywall": null, "pdf_url": "https://math.dartmouth.edu/~prob/prob/prob.pdf", "landing_url": null, "license": "GFDL", "version": null},
  "counts": null,
  "abstract": null,
  "abstract_at": null,
  "sources": [{"service": "document", "url": "https://math.dartmouth.edu/~prob/prob/prob.pdf", "ts": "2026-12-16T19:57:22Z", "status": 200}],
  "notes": ["guide entry: 2", "read: Section 11.1", "status: checked"]
}
```

- Write each object on one line; it is spread out here to be read.
- Record the whole text, not the chapter assigned: the chapter goes in `notes`
  as `read:`. Use `book-chapter` only for a chapter with its own authors in an
  edited book, with the book's title as `venue`.
- `type` is `book`, `book-chapter`, `journal-article`, `proceedings-article`,
  `posted-content` (a preprint), `thesis`, `report` or `webpage` (course notes).
- A text needs one of `doi`, `ids.isbn` or `ids.url`. Copy an ISBN only from the
  page that confirmed it, for the edition recommended.
- `resolved_by` is `crossref` or `datacite` when a DOI record confirmed the
  text, else `document`.
- `citation_key` carries a key the user already uses for the text, and is
  otherwise `null`.
