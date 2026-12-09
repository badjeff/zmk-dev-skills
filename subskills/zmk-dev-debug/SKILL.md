---
name: zmk-dev-debug
description: Observe ZMK devices through USB serial, SWD/RTT or GDB, with OS-specific port discovery and synchronized log capture. Use when logging, inspecting state or diagnosing firmware on any number of boards.
---

# ZMK observation and debugging

Observation channel is independent of role: log whichever board the channel
reaches. Sequence captures when one probe or one serial port must serve several
boards, and state explicitly which roles were unobserved.

## Debug build config

Add these to the shield `.conf` used for the debug build:

```conf
# Ensure debug info is generated
CONFIG_DEBUG=y
CONFIG_DEBUG_INFO=y
# Tell Zephyr to keep thread information for the debugger
CONFIG_DEBUG_THREAD_INFO=y
# Use less aggressive optimization so variables don't "disappear"
CONFIG_DEBUG_OPTIMIZATIONS=y
# Keep device awake while debugging
CONFIG_PM=n
CONFIG_PM_DEVICE=n
# Ensure the clock stays active
CONFIG_NRF_RTC_TIMER=y
# Keep the trace/debug port alive
CONFIG_USE_SEGGER_RTT=y
```

If `CONFIG_PM=n` / `CONFIG_PM_DEVICE=n` cause an undefined
`zmk_pm_suspend_devices` link error in your ZMK version, leave power management
enabled and keep the remaining options.

## OS-specific port and mount naming

`/dev/cu.usbmodem*` and `/Volumes/*` are macOS only. Discover local names.

| OS | Serial device pattern | How to list | UF2 volume |
|---|---|---|---|
| macOS | `/dev/cu.usbmodem*`, `/dev/tty.usbmodem*` | `ls /dev/cu.*` | `/Volumes/*`, detected by `INFO_UF2.TXT` |
| Linux | `/dev/ttyACM*`, `/dev/ttyUSB*` | `ls /dev/ttyACM* /dev/ttyUSB*` | `/media/$USER/*`, `/mnt/*`, `/run/media/$USER/*`, detected by `INFO_UF2.TXT` |
| Windows | `COM<n>` | PowerShell `[System.IO.Ports.SerialPort]::GetPortNames()` | drive letter such as `E:\`, detected by `INFO_UF2.TXT` |

Rules:

- Pass the discovered port to scripts as an argument; nothing assumes a fixed name.
- Detect bootloader volumes by `INFO_UF2.TXT`, not by label.
- Linux may require `dialout` membership; on Windows use the reported COM number.

## Capture

Script: `../../scripts/capture.sh <serial-port> <elf> [seconds] [prefix]`

It records one USB serial channel and one RTT channel from the matching ELF in
one window. For more boards, run it again with a distinct prefix, or sequence
windows. Outputs: `<prefix>.serial.log` and `<prefix>.rtt.log`.

- `probe-rs run` spends roughly 15 s downloading before RTT starts; use a
  window of at least 75-90 s when early boot logs matter.
- `probe-rs attach` skips the download but fails while an OpenOCD gdb server
  holds port 3333; the script kills it first.
- Without `--scan-region ram`, RTT often shows no log lines at all.
- Override the chip with `PROBE_RS_CHIP`; `GDB_PORT` and `OPENOCD_INTERFACE`
  control the stale-server cleanup.

## GDB state inspection

GDB function calls execute in the halted thread context and can hard-fault a
running ZMK target. Prefer reading variables directly; if a call is needed,
expect to reset the board afterward. `probe-rs run` resets on download, so do
not use it to observe the first seconds after a synchronized boot.

## Log evaluation helper

Script: `../../scripts/filter_log.sh <logfile> [extra-pattern]`

ZMK serial logs are CR-only; normalize with `tr '\r' '\n'` (the script does
this) before grepping, or lines overwrite each other. Add feature-specific
terms as the extra pattern instead of assuming a universal keyword list.

## Script portability

The scripts are POSIX-shell oriented (macOS/Linux). `uf2_deploy.sh` accepts a
Windows COM port but needs `UF2_VOLUME` set to the mounted drive letter. On
Windows, use a pyserial/PowerShell reader instead of `capture.sh` (which uses
`cat`), and the local equivalents of `lsof`/`pkill` used by `elf_flash.sh`.

## Evidence discipline

If a side cannot be observed, do not claim it. Extend the feature's own logs
or add a test-only hook at the first layer where evidence stops.
