#!/bin/zsh
# Reboot a ZMK board into its UF2 bootloader (1200-baud CDC ACM trigger) and
# deploy a firmware image. Generic: no board-specific paths or addresses.
#
# Usage: uf2_deploy.sh <firmware.uf2> <serial-port>
#
# Requires pyserial in ZMK_PYTHON (default: <cwd>/zephyrproject/.venv/bin/python,
# else python3). The target board must have the CDC ACM bootloader trigger
# enabled: https://github.com/sekigon-gonnoc/zmk-feature-cdc-acm-bootloader-trigger
# A bootloader volume is detected by INFO_UF2.TXT.

set -e
UF2="$1"
PORT="$2"
[ -n "$UF2" ] && [ -f "$UF2" ] || { echo "usage: $0 <firmware.uf2> <serial-port>" >&2; exit 2; }
[ -n "$PORT" ] || { echo "usage: $0 <firmware.uf2> <serial-port>" >&2; exit 2; }

ZMK_ROOT="${ZMK_ROOT:-$(pwd)}"
PY="${ZMK_PYTHON:-${ZMK_ROOT}/zephyrproject/.venv/bin/python}"
[ -x "$PY" ] || PY=python3

# Mount roots differ by OS. Override with UF2_MOUNT_ROOTS, or set UF2_VOLUME
# to a known volume/drive letter (Windows) to skip auto-detection.
MOUNT_ROOTS="${UF2_MOUNT_ROOTS:-/Volumes /media/$USER /mnt /run/media/$USER}"
if [ -n "$ZSH_VERSION" ]; then
  setopt NULL_GLOB
fi

find_bootloader() {
  if [ -n "$UF2_VOLUME" ] && [ -f "$UF2_VOLUME/INFO_UF2.TXT" ]; then
    echo "$UF2_VOLUME"
    return 0
  fi
  for root in ${=MOUNT_ROOTS}; do
    for v in "$root"/*; do
      if [ -f "$v/INFO_UF2.TXT" ]; then
        echo "$v"
        return 0
      fi
    done
  done
  return 1
}

VOL="$(find_bootloader || true)"
if [ -z "$VOL" ]; then
  # A path-style port (Unix) must exist; Windows COM names are not files.
  case "$PORT" in
    /*) [ -e "$PORT" ] || { echo "No serial port $PORT and no bootloader volume" >&2; exit 1; } ;;
  esac
  echo "Triggering 1200-baud bootloader entry on $PORT"
  "$PY" - "$PORT" <<'PY'
import serial, sys, time
port = sys.argv[1]
s = serial.Serial(port, baudrate=1200, timeout=0.2)
print(f"  opened {port} at {s.baudrate} baud")
time.sleep(0.8)
try:
    s.close()
except Exception as e:
    # A successful trigger can make the port vanish before close().
    print(f"  close ignored ({e})")
PY
  for i in {1..30}; do
    VOL="$(find_bootloader || true)"
    [ -n "$VOL" ] && break
    sleep 0.5
  done
fi
[ -n "$VOL" ] || { echo "Bootloader volume did not appear" >&2; exit 1; }
echo "Bootloader mounted at $VOL"

# The bootloader reboots while the file is written; cp's I/O error is expected.
cp "$UF2" "$VOL/" 2>/dev/null || true
for i in {1..30}; do
  [ ! -d "$VOL" ] && break
  sleep 0.5
done
echo "Deployed $UF2. Board should be running the new firmware."
