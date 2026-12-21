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
grep -q "mon-campus-backend.onrender.com" /tmp/mc_strings.txt || { echo "GUARD FAIL: prod API URL missing"; exit 1; }
if grep -q "demo-api-key-local-emulator" /tmp/mc_strings.txt; then echo "GUARD FAIL: local demo key in bundle"; exit 1; fi
echo "GUARD OK: production config verified in bundle"
bash tool/package_linux.sh
rm -rf "$HOME/mon-campus-linux"
mkdir -p "$HOME/mon-campus-linux"
tar -xzf dist/mon-campus-linux-x64.tar.gz -C "$HOME"
# Guard the installed copy too: direct launch of ~/mon-campus-linux/mon_campus
# must go through the wrapper (libmpv dlopen), never the bare ELF.
head -1 "$HOME/mon-campus-linux/mon_campus" | grep -q '^#!/bin/bash' || { echo "GUARD FAIL: installed mon_campus is not the wrapper"; exit 1; }
[ -x "$HOME/mon-campus-linux/mon_campus.bin" ] || { echo "GUARD FAIL: installed mon_campus.bin missing"; exit 1; }
[ -e "$HOME/mon-campus-linux/lib/libmpv.so" ] || { echo "GUARD FAIL: installed libmpv.so missing"; exit 1; }
echo "GUARD OK: installed wrapper verified (direct launch safe)"
echo "Installed to ~/mon-campus-linux"
