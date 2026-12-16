# Run by find-needle.bash over a probe run's records, slurped into an array.
# Returns the path of the best-ranked hit, or nothing at all when the run
# matched nothing, so the caller can tell a hit from a miss by whether it got
# a line rather than by parsing the table it just printed.

include "lib";

def best: [.[] | select(is_hit)]
    | if length == 0 then empty
    else (sort_by(.rank // 0) | first | .path // empty)
    end;

best
