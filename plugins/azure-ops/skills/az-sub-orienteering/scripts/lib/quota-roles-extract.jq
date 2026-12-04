# Role assignments without the principals' names: who can register a provider
# or file for the subscription is a question of role and kind of principal.
def scope_kind:
    if . == "/" then "tenant root"
    elif test("/managementGroups/"; "i") then "management group"
    elif test("^/subscriptions/[^/]+$"; "i") then "subscription"
    else "below subscription"
    end;

(if type == "array" then . else (.value // []) end)
| map({role: (.roleDefinitionName // "-"), principalType: (.principalType // "-"), scope: ((.scope // "") | scope_kind)})
| group_by([.role, .principalType, .scope])
| map(.[0] + {count: length})
