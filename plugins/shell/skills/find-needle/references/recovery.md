# Recovery surfaces

Reached from step 5, when every widening axis is at its widest and the needle
is still missing. At that point the working assumption changes: the needle may
no longer exist as a file, and what survives is a copy something else made of
it.

These surfaces are deliberately pruned from the ranked search, because during a
normal hunt each one duplicates every genuine hit. Here they are the point.

Git and agent transcripts used to be described here as manual procedures. They
are `probe-git` and `probe-transcript` now, and belong to the flow rather than
to recovery; see [surfaces](surfaces.md).

## Editor local history

Editors keep timestamped copies of every file you edit, under opaque generated
basenames, in a per-workspace directory. A needle deleted from disk often still
has its last several revisions here.

The copies do not carry the original filename, so **name probing cannot reach
them**. Search their contents instead, and expect several hits per real file:

```sh
rg --files-with-matches --ignore-case "${PHRASE}" "${HISTORY_DIR}"
```

Locate the history directory from the editor's own configuration rather than
from memory of where it used to be. In VS Code and its forks it sits under the
user-data directory, alongside `User/globalStorage` and `User/workspaceStorage`.

Each history directory holds an `entries.json` mapping the generated names back
to the original path, which is how a hit becomes an identification.

There is no probe for this surface in this version. Freeze it reachable with
the plan `manual`, search it, and record the search with
`scripts/hunt.bash note --kind manual-search`, or freeze it unreachable with a
reason. Either way the frozen list carries what was done about it.

## Backups and synchronisation

Cheapest to most invasive:

- A synchronisation client's own web trash, which usually retains deleted files
  for weeks and is searchable by name.
- Local snapshots, which on macOS `tmutil listlocalsnapshots /` enumerates and
  which cover recent hours even with no backup disk attached.
- A mounted backup volume, searched the same way as any other root by pointing
  a probe at it with `--root`.

Also a manual surface with no probe, and recorded the same way as editor
history.

## When the needle was never a file

Consider that the thing being hunted was written into a conversation, an issue
tracker, a chat thread, or a document in a hosted editor, and was never on this
disk. Nothing above will find it, and continuing to widen the filesystem search
only costs time.

Say so, name the surfaces worth checking instead, and freeze them into the list
as `service:<name>` unreachable with that as the reason. A hunt that ends
`NOT PROVEN` with `service:notion` on its frozen list has answered the question
it was asked; one that ends with an unbounded shrug has not.
