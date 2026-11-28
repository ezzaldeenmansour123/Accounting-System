#!/usr/bin/env bash
# Generates the STABLE debug keystore (tools/debug.keystore) with the public
# Android debug credentials. Run once; commit the file so every CI build
# signs with the same certificate and installs as an update.
# (Same pattern as SUNNATI tools/debug.keystore.)
# Requires: keytool (Java 17, provided in CI by actions/setup-java).
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -f tools/debug.keystore ]; then
  echo "tools/debug.keystore already exists — refusing to overwrite."
  exit 0
fi
keytool -genkeypair -v \
  -keystore tools/debug.keystore \
  -storepass android -alias androiddebugkey -keypass android \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -dname "CN=Android Debug, O=Android, C=US"
echo "KEYSTORE_GENERATED=true" >> "${GITHUB_ENV:-/dev/null}" 2>/dev/null || true
keytool -list -v -keystore tools/debug.keystore -storepass android -alias androiddebugkey | grep -E "SHA256|Alias"
