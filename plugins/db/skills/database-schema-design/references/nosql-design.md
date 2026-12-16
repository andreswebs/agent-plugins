# NoSQL Design (MongoDB)

Mechanisms for the [NoSQL Design Checklist](nosql-design-checklist.md). The
checklist asks the questions; this answers "how".

---

## Embedding vs Referencing

| Factor           | Embed         | Reference        |
| ---------------- | ------------- | ---------------- |
| Access pattern   | Read together | Read separately  |
| Relationship     | 1:few         | 1:many           |
| Document size    | Small         | Approaching 16MB |
| Update frequency | Rarely        | Frequently       |

```json
// Embedded
{
  "_id": "order_123",
  "customer": { "id": "cust_456", "name": "Jane Smith" },
  "items": [{ "product_id": "prod_789", "quantity": 2, "price": 29.99 }],
  "total": 109.97
}

// Referenced
{ "_id": "order_123", "customer_id": "cust_456", "total": 109.97 }
```

**The decisive question is not the cardinality, it is whether the embedded side
grows without bound.** One-to-few embeds well; one-to-unbounded does not, whatever
the read pattern, because a document that grows per event eventually stops fitting
and rewrites itself on every append long before that.

---

## The four patterns worth knowing by name

Not a catalogue. These four solve problems that come up in almost every
document-store review, and a reader who has never heard of them tends to
reinvent the worst version.

**Schema versioning.** Put `schemaVersion` on the document; readers branch on it.
This is how a document store changes shape without a blocking backfill: new
writes use the new shape, old documents are migrated lazily or in batches, and
both are valid meanwhile. It is the answer to "half the collection has the old
field".

**Attribute.** For open-ended, caller-defined fields, store an array of
`{k, v}` pairs rather than a subdocument with arbitrary keys:

```json
{ "attrs": [{ "k": "colour", "v": "red" }, { "k": "size", "v": "XL" }] }
```

One index on `{"attrs.k": 1, "attrs.v": 1}` serves every attribute. The
subdocument alternative needs one index per key, which is where entity-attribute-
value models in Mongo usually end up: a hand-maintained index per attribute
anyone ever wanted to filter on.

**Computed.** Store the aggregate rather than recomputing it per read, when reads
vastly outnumber writes. The cost is that it can drift, so see "Denormalised
counters" below.

**Extended reference.** Copy the two or three fields you actually display
alongside the reference, rather than joining for them. The cost is the same
drift, bounded to the copied fields.

---

## Multi-type fields

A field holding more than one BSON type is the most common latent defect in a
schema-less collection, and it is invisible until something sorts or ranges on it.

- **Detect** with an aggregation over `$type`, per field, with counts. Never
  assume; the split is often far from the 99/1 people expect.
- **A mixed `string`/`date` timestamp** cannot be range-queried or sorted
  correctly: BSON orders types before values, so every string sorts on one side
  of every date regardless of the instant it represents.
- **`null` versus absent are different.** `{f: null}` matches both by default;
  `{f: {$exists: false}}` matches only absence. A sparse index cannot answer
  `$exists: false`.
- **Resolving one is a migration**, not a type annotation. Fix the writers first,
  or the backfill races them.

---

## Validators: the only document-level constraint

```javascript
db.createCollection("orders", {
  validator: {
    $jsonSchema: {
      bsonType: "object",
      required: ["customerId", "total", "createdAt"],
      properties: {
        customerId: { bsonType: "string" },
        total: { bsonType: "decimal" },
        createdAt: { bsonType: "date" },
      },
    },
  },
  validationLevel: "strict", // or "moderate": only documents already valid
  validationAction: "error", // or "warn": logs and accepts. Enforces nothing
});
```

Three things that decide whether this is real:

- **`validationAction: "warn"` enforces nothing.** It logs and writes anyway.
- **`validationLevel: "moderate"`** applies only to documents that already pass,
  so pre-existing violations stay writable. Useful during a migration, misleading
  afterwards.
- **An ODM schema is not this.** It constrains writes that go through the ODM.
  Anything else reaching the database, including a shell session, a script, or a
  second application, is unconstrained.

**Before attaching one, count what would fail.** An undeclared key that is present
on even a few documents makes the validator reject them and every future write
down that path. That count turns a config change into a migration, and finding it
afterwards turns it into an incident.

---

## Referential integrity without foreign keys

There are none. Every reference holds only because code maintains it, so the
audit is a code reading rather than a schema inspection:

1. **Enumerate** every collection holding a reference to the parent.
2. **Read** the delete function and list what it removes.
3. **Diff.** The difference is the orphan set.

Two failure modes worth checking for by name:

- **The partial cascade.** The delete function is a hand-maintained list of
  collections and it drifts as collections are added. A collection with no tenant
  or parent key cannot be swept by key at all and is easy to forget entirely.
- **The non-atomic cascade.** Multi-collection deletes are not atomic outside a
  transaction. If the parent goes first and the process dies, the children have
  no handle left: the only path to them was the document that no longer exists.
  Delete children first, or use a transaction, or record an orphan sweep.

---

## Index order: ESR

**Equality, Sort, Range.** Full rule and the reasoning, which is shared with
PostgreSQL, in [Indexing Strategy](indexing-strategy.md).

```javascript
// find({tenantId, status}).sort({createdAt: -1}) with createdAt range
db.orders.createIndex({ tenantId: 1, status: 1, createdAt: -1 });
//                      ^ equality   ^ equality  ^ sort and range
```

Selectivity is a tiebreaker **within the equality group only**. A tenant key with
thirty distinct values still leads.

### Prefix redundancy

`{a: 1, b: 1}` serves `{a: 1}`, so a standalone `{a: 1}` is redundant. `{b: 1}` is
not. Every redundant index costs a write on every insert and update, and rebuild
time on every restore.

### Two traps specific to MongoDB

- **A sparse compound index retains a document that has at least one of its
  keys.** So `{categories: 1, createdAt: -1}` with `sparse: true` keeps every
  document that has a `createdAt`, which is usually all of them. The small sparse
  index you expected becomes a full-size one.
- **A `$text` query cannot use a second index alongside the text index.** Put
  equality fields in the text index itself, as a compound, or the search matches
  everything and filters afterwards.

---

## Denormalised counters

Cached totals are the most common source of quietly wrong data in a document
store, and the failure is usually a writer rather than a race:

- **`$set` on an object path replaces the whole subdocument.** Setting
  `counts.facebook` to `{likes, comments}` deletes `counts.facebook.reactions`
  and everything else under it. Use dotted paths (`counts.facebook.likes`) to
  touch one field, or `$inc`.
- **Name what rebuilds them.** A counter with no recompute path is a number that
  can only ever drift further from the truth.
- **A gap between a parent's presence and a child's is a signal**, not proof: it
  may be a writer that removes the subtree, or one that never wrote it. Both need
  handling, and only one is a bug.

---

## Growth and the working set

- **No TTL means no expiry.** `expireAfterSeconds` on a date field is the
  mechanism; without one, a log or event collection grows forever. Grep for it
  before believing a retention policy exists.
- **The working set is indexes plus hot documents**, measured against the
  WiredTiger cache, which defaults to roughly half of RAM. Once it no longer
  fits, reads go to disk and latency changes character rather than degrading
  smoothly.
- **Index bytes can exceed data bytes**, especially where indexes were once
  auto-created per field. Check the ratio; it is a cheap signal of an
  indiscriminate index set.

---

## Query operators stored as data

A caller-supplied object that reaches `find()` can carry operators, and a document
that stores one keeps it:

```json
{ "filter": { "createdAt": { "$gte": "2026-01-01" } } }
```

Legitimate in an audit log recording what a user searched for. A defect when it
lands in a field something later matches on, because `{"campaignId": {"$in": [...]}}`
stored as a value never equals a plain id and silently breaks deduplication.

Where a caller supplies a query object, **validate its shape or whitelist its
keys**, and apply your own scope predicate **after** theirs so it cannot be
overridden.
