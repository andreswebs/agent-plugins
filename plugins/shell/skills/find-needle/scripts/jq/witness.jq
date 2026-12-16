# Run by probe-witness. Takes one operation object on stdin.
#
#   {op: "parse", source: PATH, text: TSV}   -> {rows: [...], refusals: [...]}
#   {op: "render", candidate: {...}}         -> the inference payload
#
# Every row is an inference, never a fact. The facts an inference rests on are
# gathered by probe-stat and referenced by key in rests_on.

include "lib";

def confidences: ["high", "medium", "low"];

def parse_row($source; $number; $line): ($line | split("\t")) as $cells
    | if ($cells | length) != 4 then
        {refusal: "\($source):\($number): a witness row needs four tab-separated cells, found \($cells | length)"}
    elif (($cells[0] | length) == 0) then
        {refusal: "\($source):\($number): the glob cell is empty"}
    elif (confidences | index($cells[2]) == null) then
        {refusal: "\($source):\($number): confidence must be one of \(confidences | join(", ")), found '\($cells[2])'"}
    else
        {row: {
            source: $source,
            line: $number,
            glob: $cells[0],
            action: $cells[1],
            confidence: $cells[2],
            notes: $cells[3]
        }}
    end;

# The header is skipped by its first cell rather than by position, so a table
# concatenated from two files does not lose a row.
def parse: .source as $source
    | (.text // "")
    | rtrimstr("\n")
    | split("\n")
    | to_entries
    | map(select((.value | length) > 0))
    | map(select(.value != "glob\taction\tconfidence\tnotes"))
    | map(parse_row($source; .key + 1; .value))
    | {
        rows: [.[] | select(has("row")) | .row],
        refusals: [.[] | select(has("refusal")) | .refusal]
    };

def fill($candidate): $candidate as $c
    | gsub("\\{stem\\}"; $c.stem // "")
    | gsub("\\{name\\}"; $c.name // "")
    | gsub("\\{match\\}"; $c.match // "")
    | gsub("\\{group\\}"; $c.group // "")
    | gsub("\\{mtime\\}"; $c.mtime // "");

def render: .candidate as $c
    | {
        witness: $c.witness,
        action: ($c.action | fill($c)),
        confidence: $c.confidence,
        rests_on: ($c.rests_on // []),
        row: "\($c.source):\($c.line)",
        glob: $c.glob,
        needle: $c.needle
    };

if .op == "parse" then parse
elif .op == "render" then render
else error("not implemented: witness.jq has no operation '\(.op // "null")'")
end
