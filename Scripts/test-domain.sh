#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export TZ=Asia/Shanghai
swiftc -swift-version 5 Shared/Models.swift Shared/Attachment.swift Shared/StudyDomain.swift Shared/ScheduleMerge.swift Tests/main.swift -o "$tmp/domain-tests"
"$tmp/domain-tests" "$PWD/docs/course-template.json" "$@"
