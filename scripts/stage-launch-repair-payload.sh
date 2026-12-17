#!/bin/bash
set -euo pipefail

STAGE="${THEOS_STAGING_DIR:-}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -z "${STAGE}" || ! -d "${STAGE}" ]]; then
  echo "THEOS_STAGING_DIR is not a directory: ${STAGE}" >&2
  exit 1
fi

APP="$(find "${STAGE}" -name "AppBackup.app" -type d -print -quit)"
if [[ -z "${APP}" ]]; then
  echo "Could not find AppBackup.app under ${STAGE}" >&2
  exit 1
fi

BIN="${APP}/AppBackup"
if [[ ! -f "${BIN}" ]]; then
  echo "Missing AppBackup binary at ${BIN}" >&2
  exit 1
fi

cp -f "${ROOT}/entitlements.plist" "${APP}/Entitlements.plist"
gzip -9 -c "${BIN}" > "${APP}/AppBackup.body.gz"
chmod 644 "${APP}/Entitlements.plist" "${APP}/AppBackup.body.gz"
echo "Staged launch repair payload in ${APP}"