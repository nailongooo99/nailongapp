#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then echo "Core Data integration test requires macOS"; exit 1; fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 Shared/Models.swift Shared/Attachment.swift Shared/StudyDomain.swift Shared/ScheduleMerge.swift \
 App/Core/EntityPersistence.swift Tests/Persistence/main.swift -o "$tmp/persistence-tests"
"$tmp/persistence-tests"
