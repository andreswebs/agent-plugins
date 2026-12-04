# The activity log reduced to the events that bear on a quota request: quota
# operations, provider registrations, and writes that failed. The caller
# becomes its kind, and anything shaped like an address is scrubbed from the
# free text, so the result can enter a shared record.

def scrub:
    if type == "string" then gsub("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}"; "(address removed)") else . end;

def caller_kind:
    if . == null or . == "" then "unknown"
    elif test("@") then "user"
    elif test("^[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}$") then "service principal"
    else "unknown"
    end;

(if type == "array" then . else (.value // []) end)
| map(
    (.operationName.value // "") as $op
    | (.status.value // "") as $status
    | select(
        ($op | test("^Microsoft\\.Quota/|/(un)?register/action$"; "i"))
        or (($status | IN("Failed", "Forbidden", "Unauthorized")) and ($op | test("/write$"; "i")))
      )
    | {
        time: .eventTimestamp,
        operation: $op,
        status: $status,
        subStatus: (.subStatus.value // null),
        resource: ((.resourceId // "") | scrub),
        caller: (.caller | caller_kind),
        message: ((.properties.statusMessage // null) | scrub | if type == "string" then .[:300] else . end)
      }
  )
| sort_by(.time)
| reverse
