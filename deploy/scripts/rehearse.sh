#!/usr/bin/env bash
# Run only the supplied artifacts with a disposable DB, private networks and test credentials.
set -euo pipefail
exec env -i PATH="$PATH" HOME="$HOME" python3 -B "$(dirname "$0")/../rehearsal/run.py" "$@"
