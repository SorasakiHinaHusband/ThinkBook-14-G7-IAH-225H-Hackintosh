#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "Usage: grant-tcc <mic|cam|screen|all> <AppPath.app | BundleID>"
  echo "Example:"
  echo "  grant-tcc mic /Applications/O+Connect.app"
  echo "  grant-tcc all /Applications/WeChat.app"
  exit 1
fi

PERM="$1"
TARGET="$2"
USER_DB="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
SYS_DB="/Library/Application Support/com.apple.TCC/TCC.db"

if [ -d "$TARGET" ]; then
  BUNDLE_ID="$(defaults read "$TARGET/Contents/Info" CFBundleIdentifier 2>/dev/null || true)"
  if [ -z "$BUNDLE_ID" ]; then
    echo "ERROR: Could not read CFBundleIdentifier from $TARGET" >&2
    exit 1
  fi
else
  BUNDLE_ID="$TARGET"
fi

grant_one() {
  local svc="$1"
  local db="$2"
  local now
  now="$(date +%s)"
  local sql="INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, csreq, policy_id, indirect_object_identifier_type, indirect_object_identifier, indirect_object_code_identity, flags, last_modified) VALUES ('$svc', '$BUNDLE_ID', 0, 2, 4, 1, NULL, NULL, 0, 'UNUSED', NULL, 0, $now);"
  if [ "$db" = "$SYS_DB" ]; then
    sudo sqlite3 "$db" "$sql"
  else
    sqlite3 "$db" "$sql"
  fi
  echo "Granted $svc -> $BUNDLE_ID"
}

case "$PERM" in
  mic)
    grant_one "kTCCServiceMicrophone" "$USER_DB"
    ;;
  cam)
    grant_one "kTCCServiceCamera" "$USER_DB"
    ;;
  screen)
    grant_one "kTCCServiceScreenCapture" "$SYS_DB"
    ;;
  all)
    grant_one "kTCCServiceMicrophone" "$USER_DB"
    grant_one "kTCCServiceCamera" "$USER_DB"
    grant_one "kTCCServiceScreenCapture" "$SYS_DB"
    ;;
  *)
    echo "ERROR: Unknown permission '$PERM' (use mic, cam, screen, or all)" >&2
    exit 1
    ;;
esac

killall tccd 2>/dev/null || true
echo "Done! Re-open the app and check System Settings -> Privacy & Security."
