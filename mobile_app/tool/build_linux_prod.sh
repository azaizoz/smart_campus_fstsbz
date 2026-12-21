#!/bin/bash
# Production Linux build — ALWAYS production defines. Never ship a
# bundle built with local/emulator defaults (login breaks).
set -euo pipefail
cd "$(dirname "$0")/.."
API_KEY=$(python3 - <<'PY'
import json
data=json.load(open('android/app/google-services.json'))
for c in data.get('client',[]):
    if c.get('client_info',{}).get('android_client_info',{}).get('package_name')=='tn.fstsbz.moncampus':
        print(c['api_key'][0]['current_key']); break
PY
)
[ -n "$API_KEY" ] || { echo "ERROR: Firebase API key not found"; exit 1; }
flutter build linux --release \
  --dart-define=USE_EMULATOR=false \
  --dart-define=API_BASE_URL=https://mon-campus-backend.onrender.com/api \
  --dart-define=FIREBASE_API_KEY="$API_KEY" \
  --dart-define=FIREBASE_APP_ID=1:143692948289:android:26b7b1355cebb000f537c0 \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=143692948289
# Guard: bundle must talk to production, never local defaults.
LIB=build/linux/x64/release/bundle/lib/libapp.so
strings "$LIB" > /tmp/mc_strings.txt
grep -q "https://mon-campus-backend.onrender.com/api" || { echo "GUARD FAIL: prod API URL missing"; exit 1; }
if strings "$LIB" > /tmp/mc_strings.txt
grep -q "demo-api-key-local-emulator"; then echo "GUARD FAIL: local demo key in bundle"; exit 1; fi
if strings "$LIB" > /tmp/mc_strings.txt
grep -q "http://10.0.2.2:4001"; then echo "GUARD FAIL: local API URL in bundle"; exit 1; fi
echo "GUARD OK: production config verified in bundle"
bash tool/package_linux.sh
rm -rf "$HOME/mon-campus-linux"
mkdir -p "$HOME/mon-campus-linux"
tar -xzf dist/mon-campus-linux-x64.tar.gz -C "$HOME" 
echo "Installed to ~/mon-campus-linux"
