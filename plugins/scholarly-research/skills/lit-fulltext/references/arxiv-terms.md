# arXiv: pace and terms

## Pace

One limit covers every arXiv host and interface (`arxiv.org`,
`export.arxiv.org`, `oaipmh.arxiv.org`): one request every three seconds, on a
single connection, counted across all your machines. Retry a 5xx after 15, 30
and 45 seconds. A `403` means arXiv has blocked the client for crawling: stop,
report it, and do not retry.

## Terms

- **Metadata** is CC0 1.0: free to store and redistribute.
- **Full text** follows the license each paper's authors chose, shown on its
  abstract page and in the `license` element of its OAI record. Under a Creative
  Commons license it may be reused on that license's terms. Under arXiv's own
  non-exclusive license, which most papers carry, only arXiv may distribute it:
  keep the copy for reading, and link published output to
  `https://arxiv.org/abs/<id>`. A copy whose license was not read is treated as
  the second kind.
- **Acknowledgement**: published work that draws on arXiv's interfaces carries
  "Thank you to arXiv for use of its open access interoperability."
