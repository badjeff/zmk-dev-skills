---
name: zmk-dev-vscode
description: Set up VS Code debugging for ZMK firmware with OpenOCD/Cortex-Debug or the probe-rs DAP server - generic launch.json configurations, toolchain and SVD paths without machine-specific absolutes. Use when debugging ZMK on a board from the editor.
---

# VS Code debugging for ZMK

Use the Cortex-Debug extension with an ELF built from the exact firmware on
the board. Build with debug symbols and light optimization; do not disable
power management just to make debugging easier.

## Setup

Install the Cortex-Debug extension. Create `.vscode/launch.json` in the
workspace root:

```sh
mkdir -p .vscode
```

Use the external OpenOCD configuration (preferred):

```json
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "ZMK (external OpenOCD)",
      "type": "cortex-debug",
      "request": "launch",
      "servertype": "external",
      "gdbTarget": "localhost:3333",
      "gdbPath": "${env:ARM_GDB}",
      "device": "nRF52840_xxAA",
      "svdFile": "${workspaceFolder}/zephyrproject/modules/hal/nordic/nrfx/mdk/nrf52840.svd",
      "executable": "${workspaceFolder}/zmk/app/build/<target>/zephyr/zmk.elf",
      "overrideRestartCommands": [
        "interpreter-exec console \"monitor reset halt\"",
        "interpreter-exec console \"disconnect\"",
        "target extended-remote localhost:3333"
      ],
      "showDevDebugOutput": "raw"
    }
  ]
}
```

Paths use `${workspaceFolder}`, so nothing is tied to one machine.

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

## Keep the config portable

- Use `${workspaceFolder}` for paths inside the repo.
- Use an environment variable for the toolchain debugger, for example
  `${env:ARM_GDB}`, and set `ARM_GDB` in your shell profile or IDE environment.
  Do not commit absolute toolchain paths.
- Point `executable` at the build output of the target under test.
- Point `svdFile` at the Nordic SVD shipped with the Zephyr HAL modules in the
  workspace, adjusting the path to the chip in use.

## Preferred: external OpenOCD server

Use the skill's `openocd_probe.sh` to own OpenOCD, then attach Cortex-Debug to
it with the external configuration in Setup. This keeps a single server, makes
reset/flash/log commands available outside the editor, and stops the extension
from starting a second OpenOCD on the same probe.

```sh
../../scripts/openocd_probe.sh start flash [elf] # program + verify, then halt
../../scripts/openocd_probe.sh status            # confirm listener on :3333
```

`start flash` needs an ELF argument or `DEFAULT_ELF` set; plain `start [elf]`
programs only when an ELF is given. Normal flow: run `start flash <elf>`,
confirm with `status`, start the debug session (F5 or **Run and Debug** → play
button), then use the in-session commands below.

Useful helper commands while VS Code is attached:

```sh
../../scripts/openocd_probe.sh reset      # reset + halt only, no programming
../../scripts/openocd_probe.sh flash <elf> # reprogram in the current session
../../scripts/openocd_probe.sh clear-bp   # remove stale breakpoints via telnet
../../scripts/openocd_probe.sh stop       # reset and release the target
```

`reset` only restarts the target from the top with the firmware already on
flash. It is lighter than `start flash <elf>`, which stops and restarts
OpenOCD, programs and verifies the ELF, then halts at reset. Use `start flash
<elf>` as the normal entry when the ELF has changed; use `reset` when you only
want to rerun the current firmware from the beginning.

## Alternative: extension-managed OpenOCD

Only when you do not need the external helper, let Cortex-Debug start the
server itself. Replace `.vscode/launch.json` with:

```json
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "ZMK (OpenOCD)",
      "type": "cortex-debug",
      "request": "launch",
      "servertype": "openocd",
      "gdbPath": "${env:ARM_GDB}",
      "device": "nRF52840_xxAA",
      "svdFile": "${workspaceFolder}/zephyrproject/modules/hal/nordic/nrfx/mdk/nrf52840.svd",
      "configFiles": [
        "interface/cmsis-dap.cfg",
        "target/nrf52.cfg"
      ],
      "executable": "${workspaceFolder}/zmk/app/build/<target>/zephyr/zmk.elf",
      "showDevDebugOutput": "raw"
    }
  ]
}
```

To confirm the spawned server, open Cortex-Debug's **OpenOCD** terminal panel:
a working start shows the target detected and lines like
`Info : Listening on port 3333 for gdb connections`. Errors such as
`CMSIS-DAP command ... failed` mean the probe was not opened. While the debug
session is running you can also check from a shell:

```sh
lsof -nP -iTCP:3333 -sTCP:LISTEN
ps aux | grep '[o]penocd'
```

The extension-owned server lives only for that debug session and stops when
the session ends. That is why the external setup is preferred when other tools
also need the probe.

## RTT console

If the build has Segger RTT enabled, configure the extension's RTT decoder to
show channel 0 as a console. Check the Cortex-Debug version's `rttConfig`
fields; the exact schema changes between releases.

## Alternative: probe-rs debugger

Install the `probe-rs-debugger` VS Code extension and the `probe-rs` CLI. This
config can live beside the OpenOCD one in the same `launch.json`; only one
server may own the probe at a time.

```json
{
  "name": "ZMK (probe-rs)",
  "type": "probe-rs-debug",
  "request": "launch",
  "cwd": "${workspaceFolder}",
  "runtimeExecutable": "probe-rs",
  "runtimeArgs": ["dap-server"],
  "chip": "${env:PROBE_RS_CHIP}",
  "wireProtocol": "Swd",
  "connectUnderReset": false,
  "sourceFileMap": {
    "<build-host-prefix>/": "${workspaceFolder}/"
  },
  "coreConfigs": [
    {
      "coreIndex": 0,
      "programBinary": "${workspaceFolder}/zmk/app/build/<target>/zephyr/zmk.elf",
      "svdFile": "${workspaceFolder}/zephyrproject/modules/hal/nordic/nrfx/mdk/nrf52840.svd"
    }
  ],
  "consoleLogLevel": "Console"
}
```

- `request: "launch"` with **no** `flashingConfig` resets and halts the core
  over SWD at session start, then runs; it does **not** reflash the board.
  `request: "attach"` skips that reset. `connectUnderReset` uses the probe's
  physical nRESET pin and is unnecessary when SWD software reset works.
- Set `PROBE_RS_CHIP` (or put the chip name directly in the config), adjust
  the SVD path for the target, and replace `<build-host-prefix>` with the path
  recorded in DWARF if it differs from the editor path.
- The extension starts and stops its own DAP server; no terminal server is
  needed. Only one server may own the probe, so end an OpenOCD session before
  starting a probe-rs one, and vice versa.
- With `launch`, breakpoints set after the `initialized` event bind before the
  core resumes, so a breakpoint in early `SYS_INIT` code is reachable. A
  breakpoint that stops the target before USB initialisation means no USB
  device or serial logs appear until the core is resumed.
- `continue` from a breakpoint resumes normally. Some variable and `restart`
  requests in probe-rs 0.32 are answered only after the next DAP request, so
  the UI can briefly look unresponsive; see the `-O0` trick below for locals
  that the compiler optimized away. Use cortex-debug + OpenOCD server if you
  need full symbol map in breaks.

### Local variables and the `-O0` trick

`CONFIG_DEBUG_OPTIMIZATIONS=y` (`-Og`) is enough for GDB, but probe-rs 0.32
shows locals such as `mode` as "value optimized away" or an unsupported
register location, and several source lines can collapse onto one PC so a
step-over lands directly on the next breakpoint. Keep `-Og` for the firmware
and apply `-O0` only to the module that owns the code you debug, guarded by the
debug config so release builds are unaffected. For a Zephyr module:

```cmake
# in the module's CMakeLists.txt that builds the sources of interest
if(CONFIG_DEBUG_OPTIMIZATIONS)
    zephyr_library_compile_options(-O0)
endif()
```

For a single file use
`set_source_files_properties(<file>.c PROPERTIES COMPILE_OPTIONS "-O0")`
instead. Verify with `compile_commands.json` that the file shows `-Og -O0`
(last flag wins) and unrelated sources stay `-Og`.

Do **not** use `CONFIG_NO_OPTIMIZATIONS=y` globally for this: it inflates stack
usage in every thread and can end in `K_ERR_STACK_CHK_FAIL` /
`arch_system_halt()` before USB or logging initialises, which looks like a
dead board. If a stack does overflow, size that thread's stack rather than
dropping optimization for the whole firmware.

probe-rs matches breakpoint source paths against DWARF case-sensitively. If the
build recorded a differently-cased prefix (for example a lowercase checkout
path), `sourceFileMap` fixes displayed paths but not breakpoint binding:
rebuild from the canonical path casing.

## Workflow notes

- Only one server can own the probe. With the preferred setup,
  `openocd_probe.sh` owns it; stop other OpenOCD, `probe-rs`, or GDB sessions
  first, and do not let Cortex-Debug start a second server.
- A running ZMK target may not tolerate GDB function calls; prefer reading
  variables and resetting afterward.
- Keep `launch.json` in the repo with placeholders only; each developer sets
  `ARM_GDB` and the target name locally.
