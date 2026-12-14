#!/usr/bin/env bash
# Fail if a document cites a rule ID (e.g. VRB5) that the conventions
# catalogue does not define. The catalogue is the single source of truth;
# the developer guide and README only cite it.
set -euo pipefail
cd "$(dirname "$0")/.."

catalogue=skills/dartr-function-review/references/dartr-conventions.md
docs=("$@")
[ $# -eq 0 ] && docs=(docs/developer-guide.qmd README.md)

# Defined IDs: catalogue lines of the form "- **ABC1** [status] ..."
defined=$(grep -oE '^- \*\*[A-Z]+[0-9]+\*\*' "$catalogue" | sed -E 's/[-* ]//g' | sort -u)
prefixes=$(echo "$defined" | sed -E 's/[0-9]+$//' | sort -u | paste -sd'|' -)

status=0
for f in "${docs[@]}"; do
  [ -f "$f" ] || { echo "missing: $f"; status=1; continue; }
  cited=$(grep -oE "\b($prefixes)[0-9]+\b" "$f" | sort -u || true)
  missing=$(comm -23 <(echo "$cited" | sed '/^$/d') <(echo "$defined"))
  if [ -n "$missing" ]; then
    echo "$f cites rule IDs not defined in $catalogue:"
    echo "$missing" | sed 's/^/  /'
    status=1
  fi
done
[ $status -eq 0 ] && echo "OK: all cited rule IDs are defined in the catalogue."
exit $status
