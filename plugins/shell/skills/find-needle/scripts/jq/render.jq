# Run by lib.bash when a probe is asked for --format text, over the run's
# records slurped into an array. Returns the human ranked table, one line per
# output. HOME is read from the environment rather than passed as an argument,
# so the file compiles on its own and the compile check can load it.

include "lib";

def lpad(width): tostring | (width - length) as $gap
    | (if $gap > 0 then ($gap * " ") else "" end) + .;

def rpad(width): tostring | (width - length) as $gap
    | . + (if $gap > 0 then ($gap * " ") else "" end);

# ~ for HOME, so a table over a home directory stays readable at a glance
def display($home): .path
    | if ($home | length) > 0 and startswith($home) then "~" + ltrimstr($home) else . end;

def names_header: ("RANK" | lpad(4)) + "  " + ("KW" | lpad(5)) + "  "
    + ("TYPE" | rpad(4)) + "  " + "PATH";

def names_row($home): (.rank | lpad(4)) + "  " + (.distinct | lpad(3)) + "/"
    + (.of | rpad(1)) + "  " + (.kind | rpad(4)) + "  " + display($home);

# The footer says when the table was cut, and the distribution says where the
# matches live, so twenty rows from one directory cannot hide hundreds in
# another.
def cut_footer: (first(.[] | select(is_haystack)) // {}) as $haystack
    | if ($haystack.shown // null) != null and ($haystack.matched // 0) > ($haystack.shown // 0)
    then ["", "\($haystack.shown) of \($haystack.matched) shown; --top 0 for all"]
    else [] end;

def distribution_block: [.[] | select(is_orienteering) | .by_top_level // empty] as $found
    | (first(.[] | select(is_haystack)) // {}) as $haystack
    | (($haystack.matched // 0) > ($haystack.shown // 0)) as $cut
    | if ($found | length) == 0 then []
    elif ($found[0] | length) < 2 and ($cut | not) then []
    else ($found[0] | to_entries) as $entries
        | ($entries | map(.key | length) | max // 0) as $width
        | ["", "matches by top-level directory under the root:"]
        + [$entries[] | "  " + (.key | rpad($width)) + "  " + (.value | tostring)]
    end;

def names_table($home): [.[] | select(is_hit)] as $hits
    | if ($hits | length) == 0 then empty
    else ([names_header] + [$hits[] | names_row($home)] + cut_footer + distribution_block) | .[]
    end;

def content_header: ("RANK" | lpad(4)) + "  " + ("SCORE" | lpad(6)) + "  "
    + ("KW" | lpad(5)) + "  " + "PATH";

def content_row($home): (.rank | lpad(4)) + "  " + (.score | lpad(6)) + "  "
    + (.distinct | lpad(3)) + "/" + (.of | rpad(1)) + "  " + display($home);

# Sixteen spaces, so a matched line sits under the PATH column rather than
# competing with it.
def content_lines: [(.lines // [])[] | "                " + .];

def content_table($home): [.[] | select(is_hit)] as $hits
    | if ($hits | length) == 0 then empty
    else [content_header] + [$hits[] | [content_row($home)] + content_lines] | flatten | .[]
    end;

# One block per path, facts as key: value lines, because a fact table has no
# ranking to show and grouping by path is what a reader wants.
def facts_table($home): [.[] | select(is_fact or is_reason)] as $records
    | if ($records | length) == 0 then empty
    else [$records[] | .path // "(no path)"] | unique | .[] as $path
        | [$path] + [$records[] | select((.path // "(no path)") == $path)
            | if is_reason then "  reason: " + .reason
            else "  " + .key + ": " + (.value | tostring)
            end] | .[]
    end;

# The orienteering block comes first, because what the surface can testify to
# decides how to read the events under it. Undated events sort last: they are
# evidence of a command, not of when it ran.
def common_fields: ["type", "probe", "surface", "ts"];

def orienteering_block: [.[] | select(is_orienteering)] as $records
    | if ($records | length) == 0 then []
    else [$records[]
        | ["what " + (.shell // .surface // "the surface") + " can testify to:"]
        + [(delpaths([common_fields[] | [.]]) | to_entries[]
            | "  " + .key + ": " + (if .value == null then "unknown" else (.value | tostring) end))]
        | .[]] | flatten
    end;

def event_block: [.[] | select(is_event)] as $records
    | if ($records | length) == 0 then []
    else ($records | sort_by([(if .when == null then 1 else 0 end), (.when // "")]))
        | [.[] | "  " + (.when // "undated") + "  " + ((.command // .tool_input) | tostring)]
    end;

def shell_table($home): (orienteering_block + event_block) as $lines
    | if ($lines | length) == 0 then empty else $lines | .[] end;

# Newest first, and the input on one line: a transcript event is read to find
# out when something happened, not to re-read the command.
def transcript_table($home): (orienteering_block
    + ([.[] | select(is_event)] as $records
        | if ($records | length) == 0 then []
        else ($records | sort_by(.when // "") | reverse)
            | [.[] | "  " + (.when // "undated") + "  " + (.tool // "?") + "."
                + (.field // "?") + ": "
                + ((.input // "") | tostring | split("\n") | .[0])
                + (if .truncated then " ..." else "" end)]
        end)) as $lines
    | if ($lines | length) == 0 then empty else $lines | .[] end;

# Facts first, then commits newest first: the facts answer whether git knows
# the path at all, and only then is the history worth reading.
def git_table($home): ([.[] | select(is_fact)] as $facts
    | if ($facts | length) == 0 then []
    else [$facts[] | "  " + (.key // "?") + ": "
        + (if (.value | type) == "array" then ((.value | join(", ")) as $joined
            | if ($joined | length) == 0 then "none" else $joined end)
        else (.value | tostring) end)]
    end)
    + ([.[] | select(is_event)] as $events
        | if ($events | length) == 0 then []
        else ($events | sort_by(.when // "") | reverse)
            | [.[] | "  " + (.when // "undated") + "  " + (.commit // "")[0:12]
                + "  " + (.subject // "")]
        end)
    | if length == 0 then empty else .[] end;

# Confidence first, because an inference is read at the confidence it was
# offered at or it is read as a fact.
def witness_table($home): [.[] | select(is_inference)] as $records
    | if ($records | length) == 0 then empty
    else $records | sort_by(.confidence)
        | [.[] | "  " + ((.confidence // "?") | rpad(6)) + "  " + (.action // "")
            + "  (" + (.witness // "") + ")"] | .[]
    end;

# Every probe emits a haystack record naming itself, so an empty run is not a
# zero-match run: it is a run that died before reporting. Dispatching on the
# absent .probe would blame an unimplemented probe for an interrupted one.
def table($home): if length == 0 then
        error("no records: the run wrote none, so it was interrupted or died before reporting")
    else (first(.[] | .probe) // null) as $probe
    | if $probe == "probe-names" then names_table($home)
    elif $probe == "probe-content" then content_table($home)
    elif $probe == "probe-stat" then facts_table($home)
    elif $probe == "probe-shell" then shell_table($home)
    elif $probe == "probe-transcript" then transcript_table($home)
    elif $probe == "probe-git" then git_table($home)
    elif $probe == "probe-witness" then witness_table($home)
    else error("not implemented: render.jq has no table for probe \($probe)")
    end
    end;

table(env.HOME // "")
