# Usage against limit from any of the shapes the usages endpoints answer in:
# a bare array, a {value: [...]} wrapper, or one object (Storage). Values sit
# at the top level or under .properties (Sql), as numbers or numeric strings
# (az vm list-usage). Output: rows of [label, key, used, limit], the "*" row
# first so a regional total is never read apart from the rows it caps.

# Sql answers 32.0; a whole number is shown as one.
def num:
    (if type == "string" then (tonumber? // .) else . end)
    | if type == "number" and . == floor then floor else . end;

(if type == "array" then .
 elif type == "object" and has("value") then .value
 elif type == "object" and (has("limit") or has("properties")) then [.]
 else []
 end)
| map({
    key: ((.name | if type == "object" then .value else . end) // "-"),
    label: ((.name | if type == "object" then .localizedValue else null end)
        // .properties.displayName // .localName // "-"),
    used: ((.currentValue // .properties.currentValue) | num),
    limit: ((.limit // .properties.limit) | num)
  })
| (map(select(.key == "*"))) + (map(select(.key != "*")) | sort_by(.label))
| map([.label, .key, .used, .limit])
