# Run by hunt gate and hunt run. Takes one operation object on stdin and
# dispatches on its `op`, so the surface vocabulary and the exit-code mapping
# are defined once and hunt.bash never restates them.
#
#   {op: "vocabulary"}                            -> the fixed names
#   {op: "probe_surfaces"}                        -> the names that have a probe
#   {op: "location_default", with: [...]}         -> a frozen list for a location hunt,
#                                                    the named surfaces opted in
#   {op: "refusals", entries: [...]}              -> why the proposed list is refused
#   {op: "freeze", entries: [...]}                -> the frozen list
#   {op: "predicate_refusals", entries: [...], predicate: P}
#                                                 -> why the list is too narrow for the predicate
#   {op: "required_surfaces", predicate: P}       -> the surfaces that predicate needs named
#   {op: "mark", surfaces: [...], name: N, exit: C, reason: R}
#                                                 -> the list with one disposition updated

include "lib";

def vocabulary: [
    "filesystem",
    "shell-history",
    "editor-history",
    "transcript",
    "git",
    "backup"
];

# A surface with no probe in this MVP can still be searched, by hand, and the
# gate makes the searcher say so with `manual` rather than leaving it implied.
def probe_surfaces: ["filesystem", "shell-history", "transcript", "git"];

def is_service: startswith("service:");

def known_name($name): ($name | is_service) or (vocabulary | index($name) != null);

# 0 and 1 both mean the surface was searched: the difference between them is
# whether anything was there, which is a finding, not a disposition. 2 means
# it could not be reached. Anything else is a broken probe and must not touch
# the disposition at all.
def disposition_for_exit($code):
    if $code == 0 or $code == 1 then "searched"
    elif $code == 2 then "unreachable"
    else "pending"
    end;

# A predicate question cannot be answered by one surface, and the surfaces it
# does need are a property of the question rather than of the searcher's mood.
def required_for($predicate):
    if $predicate == "executed" then ["shell-history", "transcript", "filesystem"]
    elif $predicate == "last-touched" then ["filesystem", "git", "transcript"]
    else []
    end;

# A catch-all defeats the gate: it makes the list look complete while naming
# nothing that can be searched or refused.
def catch_alls: ["other", "others", "any", "anything", "all", "everything", "misc", "elsewhere"];

def refusal_for($entry): $entry.name as $name
    | if ($name | length) == 0 then "an entry has no surface name"
    elif (catch_alls | index($name | ascii_downcase) != null) then
        "'\($name)' is a catch-all: the gate refuses an unbounded list, so narrow the question until every surface can be named"
    elif (known_name($name) | not) then
        "'\($name)' is not a surface: use one of \(vocabulary | join(", ")), or service:<name>"
    elif ($entry.reachable | type) != "boolean" then
        "'\($name)' is neither reachable nor unreachable"
    elif $entry.reachable and ($name | is_service) then
        "'\($name)' is a remote surface and may only be declared unreachable, with a reason"
    elif $entry.reachable and (probe_surfaces | index($name) == null)
        and ($entry.plan != "manual") then
        "'\($name)' has no probe in this version: declare it unreachable with a reason, or reachable with plan 'manual'"
    elif ($entry.reachable | not) and (($entry.reason // "") | length) == 0 then
        "'\($name)' is unreachable with no reason given"
    else empty
    end;

def refusals: (.entries // []) as $entries
    | if ($entries | length) == 0 then
        ["the surface list is empty: a bounded search needs at least one surface"]
    else
        [$entries[] | refusal_for(.)]
        + ([$entries[] | .name] | group_by(.) | map(select(length > 1) | "'\(.[0])' is listed twice"))
    end;

def frozen($entry): {
    name: $entry.name,
    reachable: $entry.reachable,
    reason: ($entry.reason // null),
    plan: (if $entry.reachable then ($entry.plan // "probe") else null end),
    disposition: (if $entry.reachable then "pending" else "unreachable" end)
};

def freeze: [(.entries // [])[] | frozen(.)];

# A surface named in `with` is opted in: reachable with the probe when it has
# one, and by hand when it does not. A service surface can never be reached and
# an unknown name is not a surface, so both refuse the whole list rather than
# freeze it short.
def with_refusal($name):
    if ($name | is_service) then
        "'\($name)' is a remote surface and cannot be opted in: it may only be declared unreachable, with a reason"
    elif (vocabulary | index($name)) == null then
        "'\($name)' is not a surface: --with takes one of \(vocabulary | join(", "))"
    else empty end;

def location_default: (.with // []) as $with
    | [$with[] | with_refusal(.)] as $refusals
    | if ($refusals | length) > 0 then {refusals: $refusals}
    else [vocabulary[] as $name
        | if $name == "filesystem" or ($with | index($name)) != null then
            {name: $name, reachable: true,
                plan: (if (probe_surfaces | index($name)) != null then "probe" else "manual" end)}
        else {name: $name, reachable: false, reason: "location hunt"} end]
        | map(frozen(.))
    end;

def mark: .surfaces as $surfaces
    | .name as $name
    | disposition_for_exit(.exit) as $disposition
    | .reason as $reason
    | $surfaces
    | map(if .name == $name and $disposition != "pending" then
            .disposition = $disposition
            | if $disposition == "unreachable" then
                # an empty reason is no reason: keep whatever the gate froze
                .reachable = false
                | .reason = (if (($reason // "") | length) == 0 then .reason else $reason end)
            else . end
        else . end);

def predicate_refusals: (.entries // []) as $entries
    | .predicate as $predicate
    | ([$entries[] | .name]) as $named
    | [required_for($predicate)[] as $required
        | select(($named | index($required)) == null)
        | "the \($predicate) predicate has to name '\($required)': list it reachable, or unreachable with a reason"]
    + (if $predicate == "executed" and ([$named[] | select(is_service)] | length) == 0 then
        ["an executed hunt must name the remote surface it cannot reach, as service:<name> unreachable with a reason, so the frozen list carries the bound on the remote question"]
    else [] end);

if .op == "vocabulary" then vocabulary
elif .op == "required_surfaces" then required_for(.predicate)
elif .op == "predicate_refusals" then predicate_refusals
elif .op == "probe_surfaces" then probe_surfaces
elif .op == "location_default" then location_default
elif .op == "refusals" then refusals
elif .op == "freeze" then freeze
elif .op == "mark" then mark
else error("not implemented: surfaces.jq has no operation '\(.op // "null")'")
end
