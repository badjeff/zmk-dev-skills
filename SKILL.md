---
name: zmk-dev-skills
description: Umbrella ZMK hardware development workflow - choose a flash, debug and test path from the access available, for any number of boards. Use when bringing up, flashing, logging or verifying ZMK firmware on real hardware, especially unsupervised split-keyboard development with actual board-to-board communication.
---

# ZMK development workflow

Orchestration skill for ZMK hardware work. It selects the smallest viable path
from what the code agent can reach, then hands off to the focused sub-skills.

This bundle is designed for **unsupervised development with real boards talking
to each other**: deploy each role, let the central and peripheral communicate
over the actual split transport, and collect verdicts from logs instead of hand
presses. A single isolated board or a simulated path is a shortcut, not the
target case.

Make every path decision from the **current environment**, not memory: check
installed tool versions and flags, enumerate probes and ports, and read the
build metadata before choosing a flash, debug or test route.

## Sub-skills

| Sub-skill | Use for |
|---|---|
| `subskills/zmk-dev-flash/SKILL.md` | deploying firmware: UF2/1200-baud trigger, SWD/OpenOCD, build/deploy traps |
| `subskills/zmk-dev-debug/SKILL.md` | observing a running board: USB serial, RTT, GDB, capture and log filtering |
| `subskills/zmk-dev-test/SKILL.md` | unattended runtime verification: `SYS_INIT` automation, topology cases, evidence |
| `subskills/zmk-dev-crispr/SKILL.md` | CRISPR-style targeted edits/sideloading into upstream ZMK from a module: marked CMake hooks, gating, idempotent apply/restore, full-file overrides |
| `subskills/zmk-dev-vscode/SKILL.md` | VS Code / Cortex-Debug setup with portable `launch.json` configurations |

All sub-skills live inside this one skill directory. They are not separately
invocable skills; read the relevant `SKILL.md` with the file reader, using the
paths above relative to this skill's directory. Shared scripts for all of them
live in `scripts/` next to this file; from a sub-skill's directory they are at
`../../scripts/`.

The scripts reference no files outside this skill. They do call system tools:
`openocd`, `probe-rs`, `python3` (pyserial for UF2 deploy), and standard POSIX
utilities (`lsof`, `pkill`, `timeout`, `cat`, `tr`, `grep`). Where a tool is
missing, substitute a local equivalent or skip that path.

## Safety: read before you run

Read any script in `scripts/` at least once before executing it. Do not invoke
a script by name alone: open it, confirm what it touches (ports, processes,
target flash, PID files) and that it is compatible with the host OS. The
host-specific limits are collected in **Script portability** in
`subskills/zmk-dev-debug/SKILL.md`. These scripts program real hardware and
can kill a listener on the probe port, so check the port and target before
running, especially when several boards are present.

## Consent and cleanup

This workflow makes it easy to change real devices and upstream sources without
supervision. Ask for explicit consent before deploying firmware, enabling a
bootloader trigger, test automation or debug hooks, or sideloading changes into
upstream ZMK; never do it as a side effect of another task. When the overall
task is done, restore devices to production firmware and remove experiment-only
settings, hooks and patches before committing, publishing or sharing the config
publicly.

## External tools

These skills reference third-party modules and host tools. Before using a fresh
clone, check the upstream repository's current commit and docs. Where a config
example depends on an external module, the relevant sub-skill records the commit
the instructions were verified against.

## Start with an access inventory

Do not assume a fixed board count or debugger layout. For every device in the
case, check:

- USB serial device present and loggable? Which role is that board playing?
- Debug probe attached (`probe-rs list`, CMSIS-DAP)? Can it flash and
  stream RTT, or only halt for GDB?
- UF2 bootloader mount available (detected by `INFO_UF2.TXT`) and a 1200-baud
  trigger enabled?
- Host tools: pyserial, `openocd`, `probe-rs`, west/Zephyr toolchain?
- Can the board be rebooted on demand without a human?

Serial device names and mount roots are OS-specific; discover them, never
hardcode them. See `zmk-dev-debug` for the OS table.

## Roles and topology

Roles are logical, not hardware-bound. A **central** filters, scans, initiates
connections and usually owns host output; a **peripheral** advertises, bonds and
serves GATT; other roles (pointer, dongle, observer) are defined the same way.
Any physical board can take any role by building it with the corresponding
shield/config, and the same board can change roles between cases — swap the
image, not the board.

Identity (profile index, peer address, preferred endpoint) comes from the built
image, DTS and config, not from the board model or MAC. Describe a case as a set
of role/identity assignments plus expected verdicts, then assign boards and
channels to those roles for that run. Repeat the build/deploy/capture steps for
as many devices as the case has.

Flash/debug access is orthogonal to role: a central may be flashed over SWD and
logged over RTT, a peripheral over UF2 and USB serial.

## Core cycle

1. Build an image for each role with a logging backend its channel supports.
   Use the consuming project's build script; prefer progressive builds unless a
   clean reconfigure is intended.
2. Deploy every device over the channel that device exposes — see
   `zmk-dev-flash`.
3. Capture every observable channel, sequencing when channels cannot be live
   together — see `zmk-dev-debug`.
4. Evaluate logs against the feature's own state machine — see `zmk-dev-test`.

Rules that apply throughout:

- One physical probe cannot watch more than one board at a time; state which
  roles were unobserved in each window.
- A device that is also the host keyboard is a HID hazard. Mute HID output
  before any automated injection.
- If a side cannot be observed, do not claim it — extend the feature's own logs
  or add a test-only hook. No guess, verify. concisely.
