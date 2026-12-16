# Run by hunt confirm over a stat run's records. Returns the path of every
# reason record, which is every member of the set the probe could not read.

include "lib";

select(is_reason) | .path
