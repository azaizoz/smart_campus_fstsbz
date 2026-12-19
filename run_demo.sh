#!/usr/bin/env bash
# Mon Campus - local demo launcher (emulators only: no deploy, no paid service).
# Usage:  ./run_demo.sh            -> everything (emulators, backend, dashboard, seed, Android app)
#         ./run_demo.sh --no-app   -> everything except the Android app
# Env:    AVD=Pixel_9a ./run_demo.sh   (choose the Android emulator name)
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOGS="$ROOT/.demo-logs"
AVD="${AVD:-Pixel_9a}"
ADB="$HOME/Android/Sdk/platform-tools/adb"
RUN_APP=1
[ "${1:-}" = "--no-app" ] && RUN_APP=0
PIDS=()
mkdir -p "$LOGS"

port_open() { ss -ltn 2>/dev/null | grep -qE ":$1[[:space:]]"; }

wait_port() { # name port timeout_seconds
  local name="$1" port="$2" t="${3:-120}" i=0
  while ! port_open "$port"; do
    i=$((i + 1))
    if [ "$i" -ge "$t" ]; then
      echo "ERROR: $name did not open port $port in ${t}s. See $LOGS/"
      exit 1
    fi
    sleep 1
  done
  echo "  OK  $name (port $port)"
}

start_bg() { # name port command...
  local name="$1" port="$2"; shift 2
  if port_open "$port"; then
    echo "  --  $name already running (port $port), reusing it"
    return
  fi
  echo "  ..  starting $name"
  setsid "$@" > "$LOGS/$name.log" 2>&1 &
  PIDS+=("$!")
}

cleanup() {
  trap - EXIT INT TERM
  echo
  echo "Stopping services started by this script..."
  for pid in "${PIDS[@]:-}"; do
    [ -n "$pid" ] && kill -TERM -- "-$pid" 2>/dev/null
  done
  # Give the emulators time to export their data on exit (up to 30s),
  # otherwise the export is cut off and the data is lost.
  for i in $(seq 1 30); do
    sleep 1
    alive=0
    for pid in "${PIDS[@]:-}"; do
      if [ -n "$pid" ] && kill -0 -- "-$pid" 2>/dev/null; then alive=1; fi
    done
    [ "$alive" = "0" ] && break
  done
  for pid in "${PIDS[@]:-}"; do
    [ -n "$pid" ] && kill -KILL -- "-$pid" 2>/dev/null
  done
  echo "Done. (The Android emulator window is left open.)"
  exit 0
}
trap cleanup EXIT INT TERM

echo "== Mon Campus demo =="
echo "[1/5] Firebase Emulators"
start_bg emulators 9099 npm --prefix "$ROOT/firebase" run emulators
wait_port "Auth emulator" 9099 120
wait_port "Firestore emulator" 8080 120

echo "[2/5] Backend"
start_bg backend 4001 npm --prefix "$ROOT/backend" run dev
wait_port "Backend" 4001 60

echo "[3/5] Demo data (seed)"
ACCOUNTS_JSON="$(curl -s "http://127.0.0.1:9099/emulator/v1/projects/mon-compus/accounts")"
if echo "$ACCOUNTS_JSON" | grep -q "admin@moncampus.local" && echo "$ACCOUNTS_JSON" | grep -q "club.air@moncampus.local"; then
  echo "  --  demo accounts already exist, skipping seed"
else
  echo "  ..  running seed"
  if ! npm --prefix "$ROOT/backend" run seed > "$LOGS/seed.log" 2>&1; then
    echo "ERROR: seed failed. See $LOGS/seed.log"
    exit 1
  fi
  echo "  OK  seed completed"
fi

echo "[4/5] Admin dashboard"
start_bg dashboard 5173 npm --prefix "$ROOT/admin_web" run dev
wait_port "Dashboard" 5173 60
xdg-open "http://localhost:5173" >/dev/null 2>&1 || true

echo
echo "Dashboard : http://localhost:5173   (admin@moncampus.local)"
echo "Emulator UI: http://127.0.0.1:4000"
echo "Backend    : http://localhost:4001/health"
echo "Password (demo only): DemoPassword2026!"
echo "Logs       : $LOGS/"
echo

if [ "$RUN_APP" -eq 0 ]; then
  echo "[5/5] Skipped Android app (--no-app). Press Ctrl+C to stop everything."
  while true; do sleep 3600 & wait $!; done
fi

echo "[5/5] Android app"
DEVICE="$("$ADB" devices 2>/dev/null | awk '/^emulator-[0-9]+[[:space:]]+device$/ {print $1; exit}')"
if [ -z "$DEVICE" ]; then
  echo "  ..  launching Android emulator: $AVD"
  flutter emulators --launch "$AVD" >/dev/null 2>&1
  i=0
  while [ -z "$DEVICE" ]; do
    i=$((i + 1))
    if [ "$i" -ge 180 ]; then
      echo "ERROR: Android emulator did not start in 180s."
      exit 1
    fi
    sleep 1
    DEVICE="$("$ADB" devices 2>/dev/null | awk '/^emulator-[0-9]+[[:space:]]+device$/ {print $1; exit}')"
  done
  until [ "$("$ADB" -s "$DEVICE" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do
    sleep 2
  done
fi
echo "  OK  device: $DEVICE"

cd "$ROOT/mobile_app" || exit 1
flutter run -d "$DEVICE"
