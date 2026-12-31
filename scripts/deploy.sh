
#!/usr/bin/env bash

set -Eeuo pipefail

# ==========================================
# ECOSORT AZURE DEPLOYMENT
# ==========================================

ZIP_NAME="${1:?ZIP filename required}"
SHA_NAME="${2:?Checksum filename required}"
EXPECTED_COMMIT="${3:?Commit SHA required}"
BUILD_ID="${4:?Build ID required}"
RUNTIME_CLIENT_ID="${5:?Runtime identity Client ID required}"
RELEASE_VERSION="${6:?Release version required}"
FAIL_AFTER_SWITCH="${7:-false}"

STORAGE_ACCOUNT="ecosortmoni13"
CONTAINER="ecosort-releases"

BASE="/var/www/ecosort"
RELEASES="$BASE/releases"
CURRENT="$BASE/current"

RELEASE_NAME="v${RELEASE_VERSION}-${EXPECTED_COMMIT}"
NEW_RELEASE="$RELEASES/$RELEASE_NAME"

WORKDIR="$(mktemp -d)"

PREVIOUS_RELEASE=""
SWITCHED=0
SUCCESS=0
CREATED=0

STARTED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# ==========================================
# LOGGING
# ==========================================

log() {
    printf '%s %s\n' \
      "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"
}

# ==========================================
# ROLLBACK
# ==========================================

rollback() {

    if [[ "$SUCCESS" -eq 1 ]]; then
        return 0
    fi

    if [[ "$SWITCHED" -eq 1 ]]; then

        log "Deployment failed after release activation"

        if [[ -n "$PREVIOUS_RELEASE" &&
              -d "$PREVIOUS_RELEASE" ]]; then

            ln -s "$PREVIOUS_RELEASE" "$CURRENT.rollback"

            mv -Tf "$CURRENT.rollback" "$CURRENT"

            log "ROLLBACK_OK previous=$PREVIOUS_RELEASE"

        else

            rm -f "$CURRENT.rollback"
            rm -f "$CURRENT"

            log "No previous release available; failed release deactivated"

        fi

    fi

    if [[ "$CREATED" -eq 1 ]]; then

        if [[ "$CURRENT" != "$NEW_RELEASE" ]]; then
            rm -rf "$NEW_RELEASE"
        fi

    fi
}

# ==========================================
# CLEANUP
# ==========================================

cleanup() {

    STATUS=$?

    if [[ "$STATUS" -ne 0 ]]; then

        rollback

        log "DEPLOYMENT_FAILED"
        log "Build=$BUILD_ID"
        log "Commit=$EXPECTED_COMMIT"
        log "Version=$RELEASE_VERSION"

    fi

    rm -rf "$WORKDIR"

    return "$STATUS"
}

trap cleanup EXIT

# ==========================================
# DEPLOYMENT START
# ==========================================

log "Starting EcoSort deployment"

log "Release version: $RELEASE_VERSION"
log "Build ID: $BUILD_ID"
log "Commit: $EXPECTED_COMMIT"
log "Started UTC: $STARTED_AT"

mkdir -p "$RELEASES"

# ==========================================
# AZURE MANAGED IDENTITY LOGIN
# ==========================================

az login \
  --identity \
  --client-id "$RUNTIME_CLIENT_ID" \
  --allow-no-subscriptions \
  --output none

log "Managed identity authentication successful"

# ==========================================
# DOWNLOAD RELEASE PACKAGE
# ==========================================

az storage blob download \
  --account-name "$STORAGE_ACCOUNT" \
  --container-name "$CONTAINER" \
  --name "$ZIP_NAME" \
  --file "$WORKDIR/$ZIP_NAME" \
  --auth-mode login \
  --output none

# Download checksum

az storage blob download \
  --account-name "$STORAGE_ACCOUNT" \
  --container-name "$CONTAINER" \
  --name "$SHA_NAME" \
  --file "$WORKDIR/$SHA_NAME" \
  --auth-mode login \
  --output none

log "Release files downloaded"

# ==========================================
# VERIFY SHA256 CHECKSUM
# ==========================================

(
    cd "$WORKDIR"

    sha256sum -c "$SHA_NAME"
)

log "SHA256 verification successful"

# ==========================================
# VALIDATE ZIP CONTENTS
# ==========================================

python3 - "$WORKDIR/$ZIP_NAME" <<'PY'
import sys
import zipfile
from pathlib import PurePosixPath

with zipfile.ZipFile(sys.argv[1]) as archive:

    for item in archive.infolist():

        name = item.filename
        path = PurePosixPath(name)

        if (
            path.is_absolute()
            or ".." in path.parts
            or "\\" in name
            or ((item.external_attr >> 16) & 0o170000) == 0o120000
        ):
            raise SystemExit(f"Unsafe ZIP entry: {name}")

print("ZIP path validation successful")
PY

# ==========================================
# CREATE VERSION-SPECIFIC RELEASE
# ==========================================

if [[ -e "$NEW_RELEASE" ]]; then

    log "Release already exists: $NEW_RELEASE"

    exit 1

fi

mkdir -p "$NEW_RELEASE"
CREATED=1

unzip -q "$WORKDIR/$ZIP_NAME" -d "$NEW_RELEASE"

# ==========================================
# VERIFY REQUIRED FILES
# ==========================================

for file in \
    index.html \
    app.js \
    logic.js \
    styles.css \
    health.json \
    version.json
do

    test -s "$NEW_RELEASE/$file"

    log "Verified: $file"

done

# ==========================================
# VERIFY RELEASE METADATA
# ==========================================

python3 - \
  "$NEW_RELEASE/version.json" \
  "$EXPECTED_COMMIT" \
  "$RELEASE_VERSION" <<'PY'

import json
import sys

path, expected_commit, expected_version = sys.argv[1:]

with open(path, encoding="utf-8") as file:
    data = json.load(file)

assert data.get("version") == expected_version, \
    "Incorrect release version"

assert data.get("commit") == expected_commit, \
    "Incorrect commit SHA"

print("Release metadata verified")
PY

python3 -m json.tool \
  "$NEW_RELEASE/health.json" > /dev/null

log "Pre-deployment validation successful"

# ==========================================
# SAVE PREVIOUS RELEASE
# ==========================================

if [[ -L "$CURRENT" ]]; then

    PREVIOUS_RELEASE="$(readlink -f "$CURRENT" || true)"

fi

log "Previous release: ${PREVIOUS_RELEASE:-none}"

# ==========================================
# ATOMIC RELEASE SWITCH
# ==========================================

ln -s "$NEW_RELEASE" "$CURRENT.next"

mv -Tf "$CURRENT.next" "$CURRENT"

SWITCHED=1

log "New release activated: $NEW_RELEASE"
# Controlled automatic rollback test
if [[ "$FAIL_AFTER_SWITCH" == "true" ]]; then
    log "TEST: Simulating post-switch validation failure"
    exit 1
fi

# ==========================================
# HTTP VALIDATION
# ==========================================

for file in \
    / \
    /index.html \
    /app.js \
    /logic.js \
    /styles.css \
    /health.json \
    /version.json
do

    curl \
      --fail \
      --silent \
      --show-error \
      "http://127.0.0.1$file" \
      -o /dev/null

    log "HTTP validation passed: $file"

done

# ==========================================
# VERIFY SERVED HEALTH JSON
# ==========================================

curl \
  --fail \
  --silent \
  --show-error \
  http://127.0.0.1/health.json \
  -o "$WORKDIR/served-health.json"

python3 -m json.tool \
  "$WORKDIR/served-health.json" > /dev/null

log "Health endpoint verified"

# ==========================================
# VERIFY ACTUAL SERVED VERSION
# ==========================================

curl \
  --fail \
  --silent \
  --show-error \
  http://127.0.0.1/version.json \
  -o "$WORKDIR/served-version.json"

python3 - \
  "$WORKDIR/served-version.json" \
  "$EXPECTED_COMMIT" \
  "$RELEASE_VERSION" <<'PY'

import json
import sys

path, expected_commit, expected_version = sys.argv[1:]

with open(path, encoding="utf-8") as file:
    data = json.load(file)

assert data.get("version") == expected_version, \
    "Incorrect active version"

assert data.get("commit") == expected_commit, \
    "Incorrect active commit"

print("Active HTTP release verified")
PY

# ==========================================
# DEPLOYMENT SUCCESS
# ==========================================

SUCCESS=1

COMPLETED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

log "=========================================="
log "ECOSORT DEPLOYMENT SUCCESS"
log "=========================================="

log "Version: $RELEASE_VERSION"
log "Build ID: $BUILD_ID"
log "Commit: $EXPECTED_COMMIT"
log "Current release: $NEW_RELEASE"
log "Previous release: ${PREVIOUS_RELEASE:-none}"
log "Started UTC: $STARTED_AT"
log "Completed UTC: $COMPLETED_AT"
log "Status: SUCCESS"

echo "ECOSORT_DEPLOY_SUCCESS:$EXPECTED_COMMIT"
