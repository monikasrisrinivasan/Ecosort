#!/usr/bin/env bash
set -Eeuo pipefail

# Arguments are supplied by the reviewed GitHub Actions deployment job.
ZIP_NAME="${1:?ZIP filename required}"
SHA_NAME="${2:?Checksum filename required}"
EXPECTED_COMMIT="${3:?Commit SHA required}"
BUILD_ID="${4:?Build ID required}"
RUNTIME_CLIENT_ID="${5:?Runtime identity Client ID required}"

STORAGE_ACCOUNT="ecosortmoni13"
CONTAINER="ecosort-releases"

BASE="/var/www/ecosort"
RELEASES="$BASE/releases"
CURRENT="$BASE/current"

RELEASE_NAME="v1.0.0-${EXPECTED_COMMIT}"
NEW_RELEASE="$RELEASES/$RELEASE_NAME"

WORKDIR="$(mktemp -d)"
PREVIOUS_RELEASE=""
SWITCHED=0
SUCCESS=0

STARTED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

log() {
    printf '%s %s\n' \
      "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"
}

rollback() {
    if [[ "$SUCCESS" -eq 0 && "$SWITCHED" -eq 1 ]]; then
        log "Deployment failed after switching release"

        if [[ -n "$PREVIOUS_RELEASE" && -d "$PREVIOUS_RELEASE" ]]; then
            ln -s "$PREVIOUS_RELEASE" "$CURRENT.rollback"
            mv -Tf "$CURRENT.rollback" "$CURRENT"

            log "ROLLBACK_OK previous=$PREVIOUS_RELEASE"
        else
            log "ROLLBACK_FAILED no previous release available"
        fi
    fi
}

cleanup() {
    status=$?

    if [[ "$status" -ne 0 ]]; then
        rollback
        log "DEPLOYMENT_FAILED build=$BUILD_ID commit=$EXPECTED_COMMIT"
    fi

    rm -rf "$WORKDIR"
}

trap cleanup EXIT

log "Starting EcoSort deployment"
log "Build ID: $BUILD_ID"
log "Commit: $EXPECTED_COMMIT"
log "Started UTC: $STARTED_AT"

mkdir -p "$RELEASES"

# Authenticate with the VM runtime identity.
az login \
  --identity \
  --client-id "$RUNTIME_CLIENT_ID" \
  --allow-no-subscriptions \
  --output none

log "Managed identity authentication successful"

# Download the release package.
az storage blob download \
  --account-name "$STORAGE_ACCOUNT" \
  --container-name "$CONTAINER" \
  --name "$ZIP_NAME" \
  --file "$WORKDIR/$ZIP_NAME" \
  --auth-mode login \
  --output none

# Download the checksum.
az storage blob download \
  --account-name "$STORAGE_ACCOUNT" \
  --container-name "$CONTAINER" \
  --name "$SHA_NAME" \
  --file "$WORKDIR/$SHA_NAME" \
  --auth-mode login \
  --output none

log "Release files downloaded"

# Verify the checksum before extraction.
(
    cd "$WORKDIR"
    sha256sum -c "$SHA_NAME"
)

log "SHA256 verification successful"

# Refuse to replace an existing release directory.
if [[ -e "$NEW_RELEASE" ]]; then
    log "Release already exists: $NEW_RELEASE"
    exit 1
fi

mkdir -p "$NEW_RELEASE"

# Reject unsafe ZIP paths before extraction.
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

print("ZIP path validation passed")
PY

unzip -q "$WORKDIR/$ZIP_NAME" -d "$NEW_RELEASE"

# Verify required application files.
for file in \
    index.html \
    app.js \
    logic.js \
    styles.css \
    health.json \
    version.json
do
    test -s "$NEW_RELEASE/$file"
done

# Verify release metadata.
python3 - "$NEW_RELEASE/version.json" "$EXPECTED_COMMIT" <<'PY'
import json
import sys

path, expected_commit = sys.argv[1:]

with open(path, encoding="utf-8") as f:
    data = json.load(f)

assert data.get("version") == "1.0.0", "Incorrect release version"
assert data.get("commit") == expected_commit, "Incorrect commit SHA"

print("Release metadata verified")
PY

python3 -m json.tool "$NEW_RELEASE/health.json" >/dev/null

log "Pre-switch validation passed"

# Save the previous working release.
if [[ -L "$CURRENT" ]]; then
    PREVIOUS_RELEASE="$(readlink -f "$CURRENT")"
fi

log "Previous release: ${PREVIOUS_RELEASE:-none}"

# Atomically activate the new release.
ln -s "$NEW_RELEASE" "$CURRENT.next"
mv -Tf "$CURRENT.next" "$CURRENT"
SWITCHED=1

log "Activated release: $NEW_RELEASE"

# Post-switch HTTP validation.
curl --fail --silent --show-error \
  http://127.0.0.1/ \
  -o /dev/null

curl --fail --silent --show-error \
  http://127.0.0.1/app.js \
  -o /dev/null

curl --fail --silent --show-error \
  http://127.0.0.1/logic.js \
  -o /dev/null

curl --fail --silent --show-error \
  http://127.0.0.1/styles.css \
  -o /dev/null

curl --fail --silent --show-error \
  http://127.0.0.1/health.json \
  -o /dev/null

# Verify the actual served version, not only the extracted file.
curl --fail --silent --show-error \
  http://127.0.0.1/version.json \
  -o "$WORKDIR/served-version.json"

python3 - "$WORKDIR/served-version.json" "$EXPECTED_COMMIT" <<'PY'
import json
import sys

path, expected_commit = sys.argv[1:]

with open(path, encoding="utf-8") as f:
    data = json.load(f)

assert data.get("version") == "1.0.0"
assert data.get("commit") == expected_commit

print("Active HTTP release verified")
PY

SUCCESS=1

log "Current release: $NEW_RELEASE"
log "Previous release: ${PREVIOUS_RELEASE:-none}"
log "Completed UTC: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
log "Deployment status: SUCCESS"

echo "ECOSORT_DEPLOY_SUCCESS:$EXPECTED_COMMIT"
