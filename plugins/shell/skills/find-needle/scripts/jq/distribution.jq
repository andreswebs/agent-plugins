# Run by probe-names with --raw-input --null-input over one top-level directory
# name per matched entry. Returns the count per name, largest first, so a table
# cut to its top rows cannot hide where the rest of the matches live.

[inputs | select(length > 0)]
| group_by(.)
| map({key: .[0], value: length})
| sort_by(-.value, .key)
| from_entries
