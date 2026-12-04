# The size list reduced to what a restriction check needs: megabytes of
# capabilities per size are dropped, and nothing here identifies a person.
map({
    name,
    family,
    zones: ([.locationInfo[]?.zones[]?] | unique),
    restrictions: [.restrictions[]? | {type, reasonCode, zones: (.restrictionInfo.zones // [])}]
})
| sort_by(.name)
