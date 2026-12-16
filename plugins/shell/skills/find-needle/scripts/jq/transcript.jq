# Run by probe-transcript over one transcript file, streamed as raw lines with
# --raw-input --null-input so a malformed line can be skipped and a file of
# tens of megabytes is never held in memory. The needles arrive as a JSON array
# in FIND_NEEDLE_NEEDLES, read from the environment rather than passed with
# --argjson so that the file compiles on its own and the compile check can load
# it. Returns one object per matching tool call, plus one marker per
# unparseable line.
#
# The needle is matched against tool call inputs, never against the whole file.
# A model quoting a path is a mention; a tool call carrying it is an event, and
# only the second is evidence that something happened.

include "lib";

def needles: (env.FIND_NEEDLE_NEEDLES // "[]") | fromjson;

def mentions($text): ($text | tostring | ascii_downcase) as $haystack
    | any(needles[]; . as $needle | $haystack | contains($needle | ascii_downcase));

def parsed($line): try ($line | fromjson) catch null;

def tool_calls: (.message.content // [])
    | if type == "array" then .[] else empty end
    | select(type == "object" and .type == "tool_use");

# Only string-valued inputs are searched: a nested object would match on its
# own field names as often as on the needle.
def matching_fields: (.input // {})
    | if type == "object" then to_entries[] else empty end
    | select(.value | type == "string")
    | select(mentions(.value));

def truncated($limit): if (. | length) > $limit
    then {input: .[0:$limit], truncated: true}
    else {input: ., truncated: false}
    end;

def event($state; $call; $field): {
    kind: "event",
    tool: ($call.name // "unknown"),
    field: $field.key,
    session_id: $state.session_id,
    cwd: $state.cwd,
    when: $state.when
} + ($field.value | truncated(2000));

def initial: {session_id: null, cwd: null, when: null, line: null};

# Session id, cwd and timestamp come from the nearest preceding record that
# carried them, which in practice is the user turn that opened the exchange.
def advance($record): if $record == null then .
    else
        .session_id = ($record.sessionId // .session_id)
        | .cwd = ($record.cwd // .cwd)
        | .when = ($record.timestamp // .when)
    end;

def outputs: . as $state
    | parsed($state.line) as $record
    | if $record == null then {kind: "malformed"}
    elif ($record.type // "") != "assistant" then empty
    else $record
        | tool_calls as $call
        | $call
        | matching_fields as $field
        | event($state; $call; $field)
    end;

foreach inputs as $line (initial;
    advance(parsed($line)) | .line = $line;
    outputs)
