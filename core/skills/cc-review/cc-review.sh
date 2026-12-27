#!/bin/bash
# cc-review.sh - review the current branch before the merge with cc-reviewer (#465)
# COSTS TOKENS: calls the client "claude". Options and exit codes: cc-review.sh --help
# and steps/cc_review.py.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
for tool in git python3; do
    command -v "$tool" > /dev/null || { echo "cc-review: ${tool} is missing" >&2; exit 2; }
done
exec python3 -I "${HERE}/steps/cc_review.py" "$@"
