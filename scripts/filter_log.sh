#!/bin/zsh
# Normalize CR-only ZMK serial logs and print interesting self-test lines.
# Usage: filter_log.sh <logfile> [extra grep -E pattern]

LOG="$1"
EXTRA="$2"
[ -n "$LOG" ] && [ -f "$LOG" ] || { echo "usage: $0 <logfile> [pattern]" >&2; exit 2; }

# Generic categories only. Pass feature-specific module/API names as $2.
PATTERN='Booting|Welcome|init|enabled|started|test|work|timer|request|state|select|active|changed|mode|scan|advert|discover|connect|disconnect|link|found|pair|bond|security|keys|allocate|slot|result|success|fail|error|reject|timeout|errno|warn'
[ -n "$EXTRA" ] && PATTERN="${PATTERN}|${EXTRA}"
tr '\r' '\n' < "$LOG" | grep -aiE "$PATTERN" || true
