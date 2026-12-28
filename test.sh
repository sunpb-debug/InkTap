#!/bin/sh
set -eu
cd "$(dirname "$0")"
scratch=$(mktemp -d)
trap 'rm -f "$scratch/Check"; rmdir "$scratch"' EXIT
xcrun swiftc -swift-version 5 Sensor.swift Tracking.swift Ink.swift RegionView.swift Checks.swift -o "$scratch/Check"
"$scratch/Check"
