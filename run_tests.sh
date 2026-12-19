#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
BUILD_DIR="${FORTRESS_BUILD_DIR:-$HOME/Developer/Builds/Fortress}"
mkdir -p "$BUILD_DIR"
swift test --scratch-path "$BUILD_DIR/.build"
