#!/bin/bash
# Testuje klienta poczty na udawanym serwerze (bez prawdziwego konta).
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)"
swiftc -swift-version 5 Sources/MailClient.swift Tests/main.swift -o "$out/test"
python3 Tests/fake_server.py & server=$!
trap 'kill $server' EXIT
sleep 1
"$out/test"
