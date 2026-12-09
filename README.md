# zmk-dev-skills

Agent skills for flashing, debugging, testing and sideloading behavior into ZMK firmware on real hardware.

A recap of hands-off, unattended ZMK development techniques learned with AI assistance, focused get tasks done unsupervised.

These skills are for rapid, automated prototyping of fringe and experimental ideas — getting an idea onto real hardware and verified with minimal hand interaction. They are not designed for maintaining a production keymap/config or for preparing contributions or pull requests to ZMK itself. The upstream hooks they describe are temporary experiments, not upstreamable changes.

## Why

The goal is a hands-off loop: tell the code agent the chip model number, go to
sleep, and have a ready-to-use prototype waiting when you wake up. Everything
here — build, flash, observe, test, sideload — is meant to run without someone
pressing keys or babysitting a debugger. The target case is a real split
keyboard: separate boards running their assigned roles and communicating over
the actual transport, with verdicts read from logs. Single-board or simulated
runs are shortcuts for isolating a fault, not the end goal. That is why the
workflow is driven by public APIs, log-based verdicts and scripts instead of
manual steps.

## Layout

- `SKILL.md` — entry point; choose a path based on the access you have.
- `scripts/` — shared UF2, OpenOCD, capture and log-filter scripts.
- `subskills/zmk-dev-flash/` — firmware deployment.
- `subskills/zmk-dev-debug/` — serial, RTT and GDB observation.
- `subskills/zmk-dev-test/` — unattended runtime tests.
- `subskills/zmk-dev-crispr/` — CRISPR-style targeted edits / sideloading into upstream ZMK from a module.
- `subskills/zmk-dev-vscode/` — VS Code debugging setup.

## Use

Load the umbrella `SKILL.md`, then read the relevant sub-skill file listed in it.

## License

MIT. See `LICENSE`.
