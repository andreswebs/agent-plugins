# Run by lib.bash on behalf of every probe. Takes the probe's argument object
# on stdin and returns the one mandatory haystack record for the run: what was
# searched, what was pruned out of it, and how much of it was walked.

include "lib";

# Every guaranteed key is present even when the probe has nothing to put in
# it, so a consumer can read .newer_than without first asking whether it
# exists. A probe's own extra keys survive alongside them.
def guaranteed: {
    roots: null,
    prunes: null,
    ignore_files: null,
    extensions: null,
    newer_than: null,
    older_than: null,
    directories: null,
    files: null,
    excludes: null,
    entries_considered: null
};

. as $arguments
| {
    type: "haystack",
    probe: ($arguments.probe // null),
    surface: ($arguments.surface // null),
    ts: ($arguments.ts // (now | todate))
}
+ guaranteed
+ ($arguments | del(.probe, .surface, .ts))
