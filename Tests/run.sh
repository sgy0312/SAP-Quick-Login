#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
sources=()
for file in Sources/*.swift; do
  if [[ "$file" != Sources/SAPQuickLoginApp.swift ]]; then sources+=("$file"); fi
done
swiftc -parse-as-library -swift-version 5 "${sources[@]}" Tests/Regression.swift -o build/Regression
build/Regression
node --test Tests/*.test.cjs
