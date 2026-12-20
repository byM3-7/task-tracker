#!/bin/zsh
# Smoke checks for the core logic (sheet parsing, durations, Obsidian log, OAuth JSON).
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --product TaskTrackerChecks
"$(swift build --show-bin-path)/TaskTrackerChecks"
