# Run by hunt verdict. Takes {hunt, surfaces, runs} on stdin and returns the
# decision: FOUND, PROVEN or NOT PROVEN, or a refusal saying what is still
# pending. There is no fourth verdict, and every statement it carries is a
# positive one: a bounded search reports its bounds, not an absence.

include "lib";

# A run reaches here either as flat metadata or as {meta, records}; both are
# normalised so the FOUND branch and the predicate branch read the same shape.
def normalised_runs: [(.runs // [])[] | (.meta // .) + {records: (.records // [])}];

def confirmed_run($runs; $number): first($runs[] | select(.run == $number)) // null;

# The predicate's evidence has to name the confirmed path, not merely the
# needle keywords: a command mentioning app.py in another directory says
# nothing about this one. A relative reference is admitted only when it carries
# the parent directory too, which is what separates wip/app.py from
# other/app.py.
def path_tail($path): ($path | split("/")) as $parts
    | if ($parts | length) < 2 then $path
    else ($parts[-2:] | join("/"))
    end;

def names_path($path): [.. | strings] as $strings
    | if any($strings[]; contains($path)) then "path"
    elif any($strings[]; contains(path_tail($path))) then "tail"
    else null
    end;

def is_evidence($predicate; $path): names_path($path) as $matched
    | if $matched == null then false
    elif is_event then true
    elif is_inference then (.confidence == "high")
    elif is_fact and $predicate == "last-touched" then
        (.key as $key | ["mtime", "last_commit", "first_commit"] | index($key) != null)
    else false
    end;

def evidence_for($predicate; $path; $runs): [$runs[] as $run
    | ($run.records // [])[]
    | select(is_evidence($predicate; $path))
    | {
        run: $run.run,
        probe: $run.probe,
        surface: .surface,
        type: .type,
        matched_on: names_path($path),
        detail: (.command // .input // .action // ((.key // "") + ": " + ((.value // "") | tostring))),
        confidence: (.confidence // null),
        when: (.when // null)
    }];

def proven($predicate; $path; $evidence): {
    verdict: "PROVEN",
    path: $path,
    predicate: $predicate,
    facts_run: ($evidence[0].run),
    evidence: $evidence,
    statement: "\($path) \(if $predicate == "executed" then "was executed" else "was last touched" end), on the evidence of run \($evidence[0].run) on the \($evidence[0].surface) surface"
};

# A run over a declared haystack is a sample of the filesystem, not a sweep of
# it, so it must not clear the surface. Wide means every axis at its widest: the
# home root or above, no location narrowing, no type narrowing, no age bound.
# The default prunes are not narrowing, since they drop copies of things that
# also exist in a project rather than candidates.
#
# probe-names is excluded however wide it walked, because it reads no file. A
# pass that read no content cannot testify that the filesystem does not hold a
# needle recalled by content, and it looks maximally wide on every axis checked
# here, which is what would make admitting it the same defect in a worse form.
def is_sweeping_haystack($home): (.type == "haystack")
    and (.probe == "probe-content")
    and ((.location_unrestricted // false) == true)
    and ((.type_unrestricted // false) == true)
    and (((.newer_than // "") | length) == 0)
    and (((.older_than // "") | length) == 0)
    and (($home | length) > 0)
    and ((((.roots // [])[0]) // "") as $root
        | ($root | length) > 0 and ($home | startswith($root)));

def sweep_roots($runs; $home): [$runs[]
    | select(.exit == 0 or .exit == 1)
    | (.records // [])[]
    | select(is_sweeping_haystack($home))
    | (((.roots // [])[0]) // "")];

# The filesystem is the only surface with a defined sweep, so every other one
# clears as it always has. A predicate hunt is left alone too: it asks what
# happened to a known path rather than where the needle is, and its filesystem
# runs are witness passes, not location searches.
def unswept($surfaces; $runs; $home; $type): if $type == "predicate" then []
    else [$surfaces[]
        | select(.reachable)
        | select(.name == "filesystem")
        | select(.disposition == "searched")
        | select((sweep_roots($runs; $home) | length) == 0)
        | .name]
    end;

def pending_surfaces: [.[] | select(.reachable) | select(.disposition != "searched") | .name];

def reasonless_surfaces: [.[]
    | select(.reachable | not)
    | select(((.reason // "") | length) == 0)
    | .name];

def refused($reason; $names): {
    verdict: null,
    refused: $names,
    refused_reason: $reason
};

# A needle that is a set keeps path as its first member; the statement counts
# the rest so a reader sees the shape of the answer before the list.
def found($confirmed): ($confirmed.paths // [$confirmed.path]) as $paths | {
    verdict: "FOUND",
    path: $confirmed.path,
    paths: $paths,
    facts_run: $confirmed.run,
    corrections: ($confirmed.corrections // []),
    statement: (if ($paths | length) > 1 then
        "the needle is \($paths | length) paths, with their filesystem facts in run \($confirmed.run): \($paths | join(", "))"
    else
        "the needle is at \($confirmed.path), with its filesystem facts in run \($confirmed.run)"
    end)
};

# The frozen list rendered for a reader, so hunt.bash prints it with a
# one-line filter and the wording stays in one place.
# An empty string is truthy in jq, so the length is what decides whether there
# is a reason worth printing.
def surface_line: "  " + .name + ": " + .disposition
    + (if ((.reason // "") | length) > 0 then " (" + .reason + ")" else "" end);

# The swept root is printed rather than left implicit: "searched" alone does not
# say what ground was covered, and the root is the one narrowing that survives
# every axis being at its widest.
def not_proven($surfaces; $sweeps): ($sweeps | unique) as $roots | {
    verdict: "NOT PROVEN",
    path: null,
    facts_run: null,
    surfaces: $surfaces,
    swept_roots: $roots,
    surface_lines: [$surfaces[]
        | surface_line
        + (if .name == "filesystem" and ($roots | length) > 0
            then " (swept from " + ($roots | join(", ")) + ")"
            else "" end)],
    statement: "the search was bounded to the surfaces listed, each searched or unreachable with a reason"
};

def decide: .hunt as $hunt
    | .surfaces as $surfaces
    | normalised_runs as $runs
    | ($hunt.confirmed // null) as $confirmed
    | ($hunt.type // "location") as $type
    | (env.HOME // "") as $home
    | sweep_roots($runs; $home) as $sweeps
    | ($surfaces | reasonless_surfaces) as $reasonless
    # A surface marked searched by samples alone is pending again: the mark
    # records that a pass ran, not that the ground was covered.
    | (($surfaces | pending_surfaces) + unswept($surfaces; $runs; $home; $type)
        | unique) as $pending
    | (if ($hunt.type // "location") == "predicate" then
        evidence_for($hunt.predicate; ($hunt.path // ""); $runs)
    else [] end) as $evidence
    # FOUND is decided ahead of the pending check, and PROVEN behind it. A
    # confirmed path with its filesystem facts is an answer about location and
    # needs no other surface; a claim that something happened is an answer
    # about the world, so it waits for the frozen list to be exhausted.
    | if $confirmed != null
        and (confirmed_run($runs; $confirmed.run) | . != null and .exit == 0) then
        found($confirmed)
    elif ($reasonless | length) > 0 then
        refused("unreachable without reason"; $reasonless)
    elif ($pending | length) > 0 then
        # PROVEN is decided only after the frozen list is exhausted. Evidence
        # found early is still evidence, but a verdict given before every
        # reachable surface was searched is not a bounded answer, and for
        # last-touched an unsearched surface may hold a more recent event.
        refused("reachable surfaces still pending"; $pending)
    elif ($hunt.type // "location") == "predicate" and ($evidence | length) > 0 then
        proven($hunt.predicate; ($hunt.path // ""); $evidence)
    else
        not_proven($surfaces; $sweeps)
    end;

decide
