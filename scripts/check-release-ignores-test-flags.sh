#!/bin/sh
# XCTest runs in Debug only, so this covers the other half: without -D DEBUG the
# test-only launch arguments and environment must resolve to nothing.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
cat > "$work/main.swift" <<'SWIFT'
let resolved = UITestingConfiguration.resolve(
    arguments: ["app", "--ui-testing", "--ui-testing-enable-recording"],
    environment: ["XCTestConfigurationFilePath": "x", "JUDGE_CHRONOS_CHANNEL": "macAppStore"]
)
#if DEBUG
precondition(resolved != nil, "Debug should honour test flags")
#else
precondition(resolved == nil, "Release must ignore test flags")
#endif
SWIFT
source="$root/Judge Chronos/Judge Chronos/UITestingSupport.swift"
xcrun swiftc "$source" "$work/main.swift" -o "$work/release" && "$work/release"
xcrun swiftc -D DEBUG "$source" "$work/main.swift" -o "$work/debug" && "$work/debug"
echo "OK: test flags are ignored in Release and honoured in Debug"
