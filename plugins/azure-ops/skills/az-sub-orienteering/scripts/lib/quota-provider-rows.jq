# Registration state of the providers behind the fixed readings ($fixed) and
# of those named by the caller ($named), both comma-separated, with how many
# of each provider's regional resource types are offered in $region. The
# provider list answers for unregistered providers; their usages do not.

def norm: ascii_downcase | gsub(" "; "");
def names($csv): $csv | split(",") | map(select(length > 0));

def row($all; $ns; $is_fixed):
    ($all | map(select((.namespace // "") | ascii_downcase == ($ns | ascii_downcase))) | .[0]) as $p
    | if $p == null then [$ns, "not in the provider list", "-", "-"]
      else
        ([$p.resourceTypes[]? | select((.locations // []) | length > 0)]) as $regional
        | ($regional | map(select(any(.locations[]; norm == ($region | norm)))) | length) as $here
        | ($p.registrationState == "Registered") as $registered
        | [
            $p.namespace,
            $p.registrationState,
            "\($here) of \($regional | length)",
            (if ($p.namespace | ascii_downcase) == "microsoft.quota" then "listed for its state only: nothing is read through it"
             elif $is_fixed and $registered then "read below"
             elif $is_fixed then "read below from an unregistered provider: not the limit it gets once registered"
             elif $registered then "not read by this script"
             else "not readable until registered"
             end)
          ]
      end;

(if type == "array" then . else (.value // []) end) as $all
| [ (names($fixed)[] as $ns | row($all; $ns; true)), (names($named)[] as $ns | row($all; $ns; false)) ]
