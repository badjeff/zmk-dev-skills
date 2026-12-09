#!/bin/zsh
# Program a ZMK ELF over CMSIS-DAP with direct OpenOCD commands.
# Uses `program ... verify reset exit`, unlike helper scripts with short
# telnet timeouts that can leave programming incomplete.
#
# Usage: elf_flash.sh <firmware.elf> [interface.cfg] [target.cfg]
# Defaults: interface/cmsis-dap.cfg, target/nrf52.cfg
# Env: OPENOCD (default `openocd`).

set -e
ELF="$1"
[ -n "$ELF" ] && [ -f "$ELF" ] || { echo "usage: $0 <firmware.elf> [interface] [target]" >&2; exit 2; }
IFACE="${2:-interface/cmsis-dap.cfg}"
TARGET_CFG="${3:-target/nrf52.cfg}"
OPENOCD="${OPENOCD:-openocd}"

# A stale gdb server on 3333 makes probe-rs / new OpenOCD fail to open the probe.
lsof -nP -iTCP:3333 -sTCP:LISTEN -t 2>/dev/null | xargs -r kill -9
pkill -f "openocd -f $IFACE" 2>/dev/null || true
sleep 1

echo "Flashing $ELF with $IFACE / $TARGET_CFG"
$OPENOCD -f "$IFACE" -f "$TARGET_CFG" \
  -c "init; reset halt; program $ELF verify reset exit"
