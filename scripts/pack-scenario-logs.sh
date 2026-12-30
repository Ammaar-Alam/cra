#!/bin/bash
# Packs build/scenarios (each scenario's logs, pictures and crash reports) into build/scenario-logs.tar.gz for CI to keep.
# GitHub's artifact upload refuses the whole folder over one file name with a ? in it, and scenarios keep what a page
# posted under its address (posts/passkey?got=…): the Nightly's jobs that failed lost their logs (30 Dec 2026).
set -euo pipefail
cd "${1:-$(dirname "$0")/..}"
[ -d build/scenarios ] || { echo "no scenario logs to keep"; exit 0; }
tar -czf build/scenario-logs.tar.gz -C build scenarios
echo "scenario logs: $(du -h build/scenario-logs.tar.gz | cut -f1)"
