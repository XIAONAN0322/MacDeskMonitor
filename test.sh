#!/bin/bash
set -eu
cd -P "$(dirname "$0")"
tmp=$(mktemp -d -t LocalMonitorTests)
trap 'rm -f "$tmp/check"; rmdir "$tmp"' EXIT
swiftc Metrics.swift MemoryProcesses.swift ProcessCPU.swift MemoryLabels.swift MemoryModel.swift Tests/RankingTests.swift -o "$tmp/check"
"$tmp/check"
