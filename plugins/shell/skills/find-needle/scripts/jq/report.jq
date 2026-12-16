# Run by hunt report. Takes {hunt, surfaces, verdict, runs, journal,
# hypotheses, dream} on stdin, where each run is {meta, records} and dream is
# the path of dream.md or null. Returns the report as markdown, one line per
# output.
#
# The section order is fixed and a claim is never printed above the register
# that produced it: a reader who stops after register 1 has read only facts,
# and one who stops after register 2 has read nothing anybody invented.

include "lib";

# `// ""` would turn a false into an empty cell, and "reachable: false" is
# exactly the fact a reader of the surface table needs.
def cell($value): (if $value == null then "" else ($value | tostring) end)
    | gsub("\\|"; "\\\\|");

def heading($text): ["", "## " + $text, ""];

def placeholder($text): heading($text) + ["none recorded", ""];

def verdict_lines: .verdict as $verdict
    | ["Verdict: " + ($verdict.verdict // "none yet"), ""]
    + (if $verdict.statement then [$verdict.statement, ""] else [] end)
    + ["Question: " + cell(.hunt.question), ""]
    + ["Needles: " + ((.hunt.needles // []) | join(", ")), ""];

# The report is a reading of the record, not the record: a probe run with
# --top 0 keeps every row in its JSONL, and the report shows this many.
def hit_row_cap: 25;

def hit_rows($records): [$records[] | select(is_hit)
    | "| " + cell(.path) + " | " + cell(.kind) + " | "
      + cell(.distinct) + "/" + cell(.of) + " | " + cell(.rank) + " |"];

def fact_rows($records): [$records[] | select(is_fact)
    | "| " + cell(.path) + " | " + cell(.key) + " | " + cell(.value) + " |"];

def event_rows($records): [$records[] | select(is_event)
    | "| " + cell(.when) + " | " + cell(.command // .tool_input) + " | " + cell(.source) + " |"];

# An orienteering record carries whatever its probe can testify to, so its own
# keys become the rows rather than a fixed key/value pair.
def orienteering_rows($records): [$records[] | select(is_orienteering)
    | delpaths([["type"], ["probe"], ["surface"], ["ts"]]) | to_entries[]
    | "| " + cell(.key) + " | " + cell(.value) + " |"];

# A witness run emits only inferences, which are register 2, so it has nothing
# to say here. The audit trail records that it ran; a heading with nothing under
# it only makes a reader wonder what went missing.
def has_register_one($records): any($records[]; is_hit or is_fact or is_event
    or is_orienteering or is_reason);

def run_section($run): $run.meta as $meta
    | ($run.records // []) as $records
    | if (has_register_one($records) | not) then [] else
    ["### Run " + cell($meta.run) + ": " + cell($meta.probe)
        + " on " + cell($meta.surface), ""]
    + (hit_rows($records) as $rows | if ($rows | length) == 0 then [] else
        ["| path | kind | needles | rank |", "| --- | --- | --- | --- |"] + $rows[:hit_row_cap]
        + (if ($rows | length) > hit_row_cap then
            ["", "\(($rows | length) - hit_row_cap) rows omitted; the full set is in the run's JSONL."]
        else [] end) + [""]
    end)
    + (fact_rows($records) as $rows | if ($rows | length) == 0 then [] else
        ["| path | fact | value |", "| --- | --- | --- |"] + $rows + [""]
    end)
    + (event_rows($records) as $rows | if ($rows | length) == 0 then [] else
        ["| when | command | source |", "| --- | --- | --- |"] + $rows + [""]
    end)
    + (orienteering_rows($records) as $rows | if ($rows | length) == 0 then [] else
        ["| what the surface can testify to | value |", "| --- | --- |"] + $rows + [""]
    end)
    + ([$records[] | select(is_reason) | "Unreachable: " + cell(.reason)] as $rows
        | if ($rows | length) == 0 then [] else $rows + [""] end)
    end;

def register_one: (.runs // []) as $runs
    | heading("Register 1: facts")
    + (if ($runs | length) == 0 then ["none recorded", ""]
        else [$runs[] | run_section(.)] | add
    end);

# The one inference the report makes on its own, and the deduction the
# 2026-09-01 field test had to improvise: two paths that share an inode are one
# artifact reached two ways, not two files that happen to match.
# A run arrives as {meta, records}, so its number is under meta; older
# fixtures carry it flat and both are read.
def run_number($run): ($run.meta.run // $run.run);

def kind_of($runs; $path): [$runs[] | (.records // [])[]
    | select(is_fact and .key == "kind" and .path == $path) | .value] | first // null;

# The inference is refused for a directory, whose link count is not
# hardlinking, and for a sibling that is the path spelled again in another
# case: both are how the azure hunt printed a false register 2 sentence.
def colinked_pairs($runs): [$runs[] as $run
    | ($run.records // [])[]
    | select(is_fact and .key == "colinked_path")
    | select(kind_of($runs; .path) != "dir")
    | select((.path | ascii_downcase) != (.value | ascii_downcase))
    | {run: run_number($run), path: .path, sibling: .value}]
    | unique_by([.path, .sibling]);

def inode_of($runs; $path): [$runs[] | (.records // [])[]
    | select(is_fact and .key == "inode" and .path == $path) | .value] | first // null;

def register_two_own($runs): [colinked_pairs($runs)[]
    | inode_of($runs; .path) as $inode
    | "- " + .path + " and " + .sibling
      + (if $inode then " share inode " + ($inode | tostring) else " share one inode" end)
      + " and are one artifact reached two ways, not two files."
      + " Register 2, from the inode and colinked_path facts of run " + (.run | tostring) + "."];

def witness_inferences($runs): [$runs[] as $run
    | ($run.records // [])[]
    | select(is_inference)
    | ["- " + (.action // "") + " (" + (.confidence // "?") + " confidence, run "
        + (run_number($run) | tostring) + ", witness " + (.witness // "?") + ")"]
    + [(.rests_on // [])[] | "  - rests on the " + (.key // "?") + " of " + (.path // "?")]]
    | flatten;

def register_two: (.runs // []) as $runs
    | (register_two_own($runs) + witness_inferences($runs)) as $items
    | heading("Register 2: inferences")
    + (if ($items | length) == 0 then ["none recorded", ""] else $items + [""] end);

def register_three: (.hypotheses // []) as $hypotheses
    | (.dream // null) as $dream
    | heading("Register 3: hypotheses")
    + (if ($hypotheses | length) == 0 then ["none recorded", ""]
        else [$hypotheses[]
            | "- " + (.claim // "") + " Test: " + (.test // "")
              + " Status: " + (.status // "open") + "."] + [""]
    end)
    + (if $dream == null then []
        else ["The Dreamer's pass is at " + $dream
            + ", verbatim and unread by this report.", ""]
    end);

def journal_section: (.journal // []) as $entries
    | heading("Journal")
    + (if ($entries | length) == 0 then ["none recorded", ""]
        else [($entries | sort_by(.ts // ""))[]
            | "- " + (.ts // "") + " " + (.kind // "")
              + (if .run then " (run " + (.run | tostring) + ")" else "" end)
              + ": " + (.text // "")] + [""]
    end);

def corrections_section: ((.verdict.corrections // .hunt.confirmed.corrections) // []) as $corrections
    | if ($corrections | length) == 0 then placeholder("Corrections")
    else heading("Corrections") + [$corrections[] | "- " + cell(.)] + [""]
    end;

def surfaces_section: heading("Surfaces searched, and the bounds of the search")
    + ["| surface | reachable | disposition | reason |", "| --- | --- | --- | --- |"]
    + [.surfaces[] | "| " + cell(.name) + " | " + cell(.reachable) + " | "
        + cell(.disposition) + " | " + cell(.reason) + " |"]
    + [""];

def audit_section: (.runs // []) as $runs
    | heading("Audit trail")
    + (if ($runs | length) == 0 then ["none recorded", ""]
        else ["| run | probe | surface | exit | seconds | argv |",
              "| --- | --- | --- | --- | --- | --- |"]
            + [([$runs[] | .meta] | sort_by(.run) | .[])
                | "| " + cell(.run) + " | " + cell(.probe) + " | " + cell(.surface)
                  + " | " + cell(.exit) + " | " + cell(.duration_seconds)
                  + " | `" + ((.argv // []) | join(" ")) + "` |"]
            + [""]
    end);

def report: verdict_lines
    + register_one
    + register_two
    + register_three
    + corrections_section
    + surfaces_section
    + audit_section
    + journal_section;

# Consecutive blank lines are a markdownlint finding, and every section here
# both opens and closes with one, so they are collapsed at the end rather than
# tracked while composing.
def squeeze: reduce .[] as $line ([];
    if $line == "" and ((.[-1] // "x") == "") then . else . + [$line] end)
    | if ((.[-1] // "x") == "") then .[0:-1] else . end;

report | squeeze | .[]
