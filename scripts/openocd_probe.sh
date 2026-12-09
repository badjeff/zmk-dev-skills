#!/bin/zsh
# Minimal OpenOCD server lifecycle for ZMK debugging.
#
# Usage: openocd_probe.sh {start [elf]|flash <elf>|reset|stop|status|clear-bp}
#
# Defaults can be overridden with:
#   OPENOCD_INTERFACE   (default interface/cmsis-dap.cfg)
#   OPENOCD_TARGET      (default target/nrf52.cfg)
#   OPENOCD_ADAPTER_SPEED (default 1000)
#   OPENOCD_GDB_PORT    (default 3333)
#   OPENOCD_TELNET_PORT (default 4444)
#   DEFAULT_ELF         (used by "start flash" when no ELF is given)

TMP="${TMPDIR:-/tmp}/zmk-openocd-probe"
LOG="${TMP}/openocd.log"
PIDFILE="${TMP}/openocd.pid"
PORT="${OPENOCD_GDB_PORT:-3333}"
TELNET_PORT="${OPENOCD_TELNET_PORT:-4444}"
INTERFACE="${OPENOCD_INTERFACE:-interface/cmsis-dap.cfg}"
TARGET_CFG="${OPENOCD_TARGET:-target/nrf52.cfg}"
SPEED="${OPENOCD_ADAPTER_SPEED:-1000}"

usage() {
  cat <<EOF
usage: $0 {start [elf]|flash <elf>|reset|stop|status|clear-bp}

  start [elf]   Start OpenOCD. With an ELF: program + verify, then halt.
                Without: reset + halt, keeping firmware.
  start flash [elf]
                Start OpenOCD, program + verify the ELF, then halt.
                Uses DEFAULT_ELF when no ELF is given.
  flash <elf>   Program/verify in the running session, then reset + halt.
  reset         Reset + halt.
  stop          Reset and stop the server.
  status        Show listener PID and target state.
  clear-bp      Remove all breakpoints via telnet.

  GDB port: ${PORT}, telnet port: ${TELNET_PORT}
  Log: ${LOG}
EOF
}

listener_pid() {
  local pid
  pid="$(lsof -nP -iTCP:"${PORT}" -sTCP:LISTEN -t 2>/dev/null | head -1)"
  if [ -n "${pid}" ] && ps -p "${pid}" -o command= 2>/dev/null | grep -q openocd; then
    echo "${pid}"
  fi
}

telnet_cmd() {
  python3 - "${TELNET_PORT}" "$1" <<'PY'
import socket, sys, time
port, command = int(sys.argv[1]), sys.argv[2]
for _ in range(20):
    try:
        s = socket.create_connection(("127.0.0.1", port), timeout=0.5)
        break
    except OSError:
        time.sleep(0.1)
else:
    sys.exit("telnet port not available")
s.sendall((command + "\n").encode())
s.settimeout(1)
try:
    while True:
        data = s.recv(4096)
        if not data:
            break
        sys.stdout.buffer.write(data)
except socket.timeout:
    pass
PY
}

stop_server() {
  local pid stray
  pid="$(cat "${PIDFILE}" 2>/dev/null)"
  if [ -n "${pid}" ] && kill -0 "${pid}" 2>/dev/null; then
    if ps -p "${pid}" -o command= 2>/dev/null | grep -q openocd; then
      kill "${pid}" 2>/dev/null
      for i in {1..20}; do
        kill -0 "${pid}" 2>/dev/null || break
        sleep 0.1
      done
      kill -9 "${pid}" 2>/dev/null
    else
      echo "Ignoring stale pidfile ${pid} (not OpenOCD)"
    fi
  fi
  stray="$(listener_pid)"
  if [ -n "${stray}" ] && [ "${stray}" != "${pid}" ] && \
     ps -p "${stray}" -o command= 2>/dev/null | grep -q openocd; then
    echo "Stopping stray OpenOCD pid ${stray}"
    kill "${stray}" 2>/dev/null
    sleep 0.3
    kill -9 "${stray}" 2>/dev/null
  fi
  rm -f "${PIDFILE}"
}

wait_listener() {
  for i in {1..50}; do
    [ -n "$(listener_pid)" ] && return 0
    sleep 0.2
  done
  return 1
}

start_server() {
  local elf="$1" init_cmd
  if [ -n "${elf}" ]; then
    [ -f "${elf}" ] || { echo "ELF not found: ${elf}" >&2; exit 1; }
  fi
  mkdir -p "${TMP}"
  stop_server
  : > "${LOG}"

  if [ -n "${elf}" ]; then
    init_cmd="init; halt; program ${elf} verify; reset halt"
  else
    init_cmd="init; reset halt"
  fi

  nohup openocd \
    -f "${INTERFACE}" \
    -f "${TARGET_CFG}" \
    -c "adapter speed ${SPEED}" \
    -c "${init_cmd}" \
    -l "${LOG}" >/dev/null 2>&1 &
  echo $! > "${PIDFILE}"

  if ! wait_listener; then
    echo "OpenOCD did not start; log:" >&2
    tail -30 "${LOG}" >&2
    exit 1
  fi
  echo "OpenOCD pid $(cat "${PIDFILE}"), gdb :${PORT}, telnet :${TELNET_PORT}"

  if [ -n "${elf}" ]; then
    for i in {1..50}; do
      grep -q 'Verified OK' "${LOG}" && break
      sleep 0.2
    done
    grep -E 'Programming Finished|Verified OK|halted due' "${LOG}" | tail -4
  fi
}

case "$1" in
  start)
    if [ "${2:-}" = "flash" ]; then
      elf="${3:-${DEFAULT_ELF:-}}"
      [ -n "${elf}" ] || {
        echo "usage: $0 start flash <elf>   (or set DEFAULT_ELF)" >&2
        exit 2
      }
      start_server "${elf}"
    else
      # With an ELF: program it. Without: keep firmware and just reset.
      start_server "${2:-}"
    fi
    ;;
  flash)
    elf="${2:-}"
    [ -n "${elf}" ] && [ -f "${elf}" ] || { echo "usage: $0 flash <elf>" >&2; exit 2; }
    [ -n "$(listener_pid)" ] || { echo "OpenOCD is not running" >&2; exit 1; }
    telnet_cmd "halt; program ${elf} verify; reset halt"
    ;;
  reset)
    [ -n "$(listener_pid)" ] || { echo "OpenOCD is not running" >&2; exit 1; }
    telnet_cmd "reset halt"
    ;;
  stop)
    if [ -n "$(listener_pid)" ]; then
      telnet_cmd "reset" >/dev/null 2>&1
      sleep 0.3
    fi
    stop_server
    echo "OpenOCD stopped; target reset and running"
    ;;
  status)
    pid="$(listener_pid)"
    echo "listener pid: ${pid:-none}"
    if [ -n "${pid}" ]; then
      telnet_cmd "targets"
    fi
    tail -5 "${LOG}" 2>/dev/null || true
    ;;
  clear-bp)
    [ -n "$(listener_pid)" ] || { echo "OpenOCD is not running" >&2; exit 1; }
    telnet_cmd "rbp all"
    ;;
  *) usage ;;
esac
