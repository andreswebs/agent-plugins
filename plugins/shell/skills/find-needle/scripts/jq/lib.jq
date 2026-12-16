# Included by every other program under this directory with `include "lib";`.
# Defines the record vocabulary the probes emit and the surface-list
# operations hunt performs on it. Returns nothing on its own.

def is_haystack: .type == "haystack";
def is_hit: .type == "hit";
def is_fact: .type == "fact";
def is_event: .type == "event";
def is_orienteering: .type == "orienteering";
def is_inference: .type == "inference";
def is_reason: .type == "reason";

# A reader who stops after register 1 has read only facts, so an inference is
# the one probe record that is not register 1. Register 3 is written by the
# agent and never arrives as a probe record.
def register: if is_inference then "2" else "1" end;

def by_register: group_by(register) | map({key: (.[0] | register), value: .}) | from_entries;

def surfaces_reachable: [.[] | select(.reachable) | .name];
def surfaces_pending: [.[] | select(.disposition == "pending") | .name];
def surfaces_searched: [.[] | select(.disposition == "searched") | .name];
def surfaces_unreachable: [.[] | select(.disposition == "unreachable") | .name];

def surface_names: [.[] | .name];
def surface_entry(name): first(.[] | select(.name == name)) // null;

def surface_mark(name; disposition):
    map(if .name == name then .disposition = disposition else . end);
