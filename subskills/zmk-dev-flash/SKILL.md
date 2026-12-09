---
name: zmk-dev-flash
description: Deploy ZMK firmware to any number of boards over UF2/1200-baud CDC ACM or SWD/OpenOCD. Use when flashing, reflashing or recovering ZMK devices during development.
---

# ZMK firmware deployment

Pick the deployment channel per device from the access inventory. A board's
role does not determine its flash path; any role can be flashed by either path.

## Choose a path

This is a per-session decision, not a permanent label for a board. Start from
the access inventory, choose the smallest path that works, and keep a fallback.
A board's role does not force a channel; the goal is just to get the right
image onto the right physical device.

1. **Inspect tools and access now** → never decide from memory. Check installed
   versions and available flags (`west --version`, `probe-rs --version`,
   `openocd --version`, `python3 --version`), enumerate probes (`probe-rs list`),
   serial ports and bootloader volumes, and read the build's `runners.yaml`.
   A runner or flag that worked in another version may not exist here.
2. **No probe attached** → use UF2 via the 1200-baud CDC ACM trigger. A running
   app exposes the serial port; opening it at 1200 baud makes the board enter
   its own bootloader, then the UF2 is copied over USB mass storage. This is the
   unattended split-keyboard default: keep the single probe on the board under
   test and deploy the other halves over their own USB ports, one after
   another. It is also the helper when a UF2-based `west flash` has no mounted
   bootloader volume — trigger the port first, then let the copy happen.
3. **Probe attached** → use SWD directly (OpenOCD/GDB or probe-rs). It is
   deterministic and does not depend on the bootloader trigger, but one probe
   owns one target at a time. Attach it to the board being debugged; use UF2
   for the rest of the fleet.
4. **`west flash` as the front end** → treat it as a dispatcher, not a separate
   transport. The default runner in `runners.yaml` decides whether it copies
   UF2, drives SWD, or needs extra runner arguments. Add the 1200-baud trigger
   when the chosen UF2 runner needs a bootloader that is not already mounted.
5. **Multiple probes** → list them and select one per operation. probe-rs uses
   `--probe VID:PID:Serial` or `PROBE_RS_PROBE`; J-Link/pyOCD use `-i/--dev-id`;
   OpenOCD needs `adapter serial <serial>` in its config plus separate GDB,
   telnet and TCL ports per instance. `west flash` uses one build directory and
   one runner per invocation; `--domain` selects a sysbuild image, not a
   physical board. Run it once per probe with runner-specific selectors. One
   probe cannot be shared; boards without a probe stay on the UF2 path.
6. **Switching paths** → release the probe first. Only one server may own it:
   stop OpenOCD/GDB, Cortex-Debug's server, or a probe-rs DAP session before
   starting another. For the OpenOCD/GDB path, kill the stale GDB server on
   `:3333` and the telnet listener on `:4444` before opening the next session;
   a leftover listener looks like a probe failure.
7. **Confirm by observation** → a successful copy is not proof. Read the boot
   log, use a read-only verify, or attach a debug session and check the running
   target. Record which image went to which physical board.

## UF2 via 1200-baud CDC ACM trigger

Ready-made ZMK module:
`https://github.com/sekigon-gonnoc/zmk-feature-cdc-acm-bootloader-trigger.git`
(remote `sekigon-gonnoc` in `west.yml`). The config and DT requirements below
were verified against upstream commit
`37ca1ef9e42d62040387590542585da033d12571` ("Support zmk v0.4"). Check the
upstream default-branch commit before using a fresh clone; if it differs,
re-read that revision's README/Kconfig and adjust these names if needed.

Requirements:

- `CONFIG_ZMK_CDC_ACM_BOOTLOADER_TRIGGER=y`
- a `zmk,cdc-acm-bootloader-trigger` DT node
- a `zephyr,cdc-acm-uart` device (USB logging or Studio)

It triggers on the 1200-baud DTR/baud change when the port is opened. Closing
the port can make it vanish — ignore close errors. Copying a UF2 often reports
`Input/output error` because the bootloader reboots mid-write; that is expected,
so verify by reading the board's boot log instead of trusting `cp`'s status.

Script: `../../scripts/uf2_deploy.sh <uf2> <serial-port>`

- Finds the bootloader volume by `INFO_UF2.TXT`, not by label.
- `UF2_MOUNT_ROOTS` overrides mount search roots; `UF2_VOLUME` sets an explicit
  volume/drive letter. `ZMK_PYTHON` overrides the pyserial interpreter.
- If no volume exists, it triggers the 1200-baud entry first; if one already
  exists, it deploys directly.

Serial port names are OS-specific (macOS `/dev/cu.usbmodem*`, Linux
`/dev/ttyACM*`/`/dev/ttyUSB*`, Windows `COM<n>`); pass the discovered name as an
argument.

## SWD / OpenOCD

Script: `../../scripts/elf_flash.sh <elf> [interface.cfg] [target.cfg]`

Defaults are `interface/cmsis-dap.cfg` and `target/nrf52.cfg`. It kills a stale
gdb server on port 3333, then runs:

```
openocd -f <interface> -f <target> -c "init; reset halt; program <elf> verify reset exit"
```

Direct OpenOCD is preferred: helper scripts with short telnet timeouts may not
finish programming. For a persistent server, use
`../../scripts/openocd_probe.sh` from this sub-skill's directory.

A single debug probe can program only one board at a time. For more boards,
flash sequentially and record which image went to which physical device.

## SWD / probe-rs

No server is needed: probe-rs CLI commands open the probe directly. Set
`PROBE_RS_CHIP` for the target, or pass `--chip` explicitly.

```sh
probe-rs list
probe-rs info --chip "${PROBE_RS_CHIP:-nRF52840_xxAA}"
probe-rs download <elf> --chip "${PROBE_RS_CHIP:-nRF52840_xxAA}" \
  --restore-unwritten --verify --disable-progressbars
probe-rs reset --chip "${PROBE_RS_CHIP:-nRF52840_xxAA}"
```

- `--restore-unwritten` preserves flash bytes not covered by the ELF, such as
  an MBR or SoftDevice; avoid a full chip erase for those layouts.
- `probe-rs verify <elf> --chip ...` is read-only: it compares flash with the
  ELF without writing anything.
- One probe programs one board at a time; end other OpenOCD, DAP server, or
  GDB sessions first.

## Build/deploy traps

- Keep test-only automation in test build configs, not in normal shield configs.
- `CONFIG_PM=n` / `CONFIG_PM_DEVICE=n` break linking (`zmk_pm_suspend_devices`
  undefined). Add debug/RTT options instead of disabling PM.
- Some project build scripts delete stale UF2s at startup. Save a copy outside
  the build tree if the same image must be deployed again later.
- Use progressive builds unless a clean reconfigure is needed; a pristine build
  may reapply configure-time patches to upstream sources.
