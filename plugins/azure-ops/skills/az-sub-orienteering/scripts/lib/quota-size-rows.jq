# One row per size named in $sizes (comma-separated), from the size extract.
# A size absent from the list is not offered in the region at all, which is a
# different answer from a size that is offered and closed to the subscription.

def zone_list: if length == 0 then "none" else join(", ") end;

def status:
    if . == null then "not offered in this region"
    elif any(.restrictions[]; .type == "Location") then
        "closed to the subscription in the region ("
        + ([.restrictions[] | select(.type == "Location") | .reasonCode] | unique | join(", ")) + ")"
    elif any(.restrictions[]; .type == "Zone") then
        ([.restrictions[] | select(.type == "Zone") | .zones[]] | unique) as $closed
        | "closed in zones " + ($closed | zone_list) + "; open in zones " + ((.zones - $closed) | zone_list)
    else "available" + (if (.zones | length) > 0 then "; zones " + (.zones | zone_list) else "" end)
    end;

. as $all
| [ ($sizes | split(",") | map(select(length > 0)))[] as $size
    | ($all | map(select((.name // "") | ascii_downcase == ($size | ascii_downcase))) | .[0]) as $sku
    | [($sku.name // $size), ($sku.family // "-"), ($sku | status)] ]
