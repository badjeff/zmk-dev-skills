#!/bin/zsh
# Synchronized log capture: one USB serial channel plus one RTT channel from
# a probed board running the matching ELF. Roles are arbitrary.
#
# Usage: capture.sh <serial-port> <probed-board.elf> [seconds] [output-prefix]
# Defaults: seconds=75, prefix=/tmp/zmk-dev
# Env: PROBE_RS_CHIP (default nRF52840_xxAA), PROBE_RS (default probe-rs),
#      GDB_PORT (default 3333), OPENOCD_INTERFACE (default interface/cmsis-dap.cfg)
#
# probe-rs run downloads the firmware first (~15 s), so the peripheral boots
# later than the central. Keep the window longer than the download when you
# need both boot logs.

PORT="$1"
ELF="$2"
SECS="${3:-75}"
PREFIX="${4:-/tmp/zmk-dev}"
[ -n "$PORT" ] && [ -n "$ELF" ] || { echo "usage: $0 <serial-port> <elf> [seconds] [prefix]" >&2; exit 2; }

PROBE_RS="${PROBE_RS:-probe-rs}"
CHIP="${PROBE_RS_CHIP:-nRF52840_xxAA}"
GDB_PORT="${GDB_PORT:-3333}"
IFACE="${OPENOCD_INTERFACE:-interface/cmsis-dap.cfg}"

# Free the debug probe from any stale OpenOCD gdb server.
lsof -nP -iTCP:"${GDB_PORT}" -sTCP:LISTEN -t 2>/dev/null | xargs -r kill -9
pkill -f "openocd -f ${IFACE}" 2>/dev/null || true
sleep 1

echo "Capturing $PORT + RTT($ELF) for ${SECS}s"
(timeout "$SECS" cat "$PORT" > "${PREFIX}.serial.log" 2>&1 &)
timeout "$SECS" "$PROBE_RS" run --chip "$CHIP" --scan-region ram "$ELF" \
  > "${PREFIX}.rtt.log" 2>&1 || true
sleep 2
echo "Logs: ${PREFIX}.serial.log  ${PREFIX}.rtt.log"
