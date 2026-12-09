---
name: zmk-dev-test
description: Unattended runtime verification of ZMK features on any number of boards using SYS_INIT automation, topology cases and log-based evidence. Use when testing pairing, scan windows, endpoints, HID behavior or other runtime flows without hand presses.
---

# ZMK unattended runtime testing

Drive the feature from its public APIs on a timer, then decide pass/fail from
logs. This works with one board or many; the topology defines how many roles
and verdicts the case has.

The target case is real inter-board communication: the central and peripheral
run on separate physical boards and the verdict depends on what they exchange
over the actual split transport. Single-board or simulated runs are shortcuts
for isolating a fault, not a substitute for the live topology.

## Topology cases

Describe a case as a set of **role/identity assignments plus expected
verdicts**, for example `(central: bundle A, peripheral: advertises bundle A →
accept)` and `(central: bundle A, peripheral: advertises bundle B → reject)`.
Assign physical boards and observation channels to those roles for the run.
To test the swapped topology, rebuild with roles reversed and compare verdicts,
not hardware models.

## Safe automation from `SYS_INIT`

A periodic `SYS_INIT(..., APPLICATION, ...)` work item can drive the feature
fully automatically. Critical rule: never raise `zmk_position_state_changed`
on a USB device for testing. Those events pass through the keymap and become
real HID keystrokes on the host. Call the feature's public APIs directly
instead — prefer APIs that do not raise keymap/HID events, and confirm no
position events are emitted.

If a test must exercise keymap/HID paths, mute HID output first. ZMK sends
keyboard and consumer reports through `zmk_endpoint_send_report()` and mouse
reports through `zmk_endpoint_send_mouse_report()`. Insert a test-only hook at
those two functions: returning `true` ("handled") tells ZMK the report was
already consumed, so the real HID send is skipped. How to insert that hook is
in `../zmk-dev-crispr/SKILL.md`. This blocks every report
passing through them, whatever its source — including real key presses — which
is why the hook must be gated on a test-only Kconfig symbol (`default n`,
`depends on` the feature) and enabled only in test build configs. Log a clear
marker at init (for example `HID muted`) so the test image is identifiable; if
needed, check it with `strings <elf> | grep 'HID muted'`.

Generic template — replace `feature_*` with the public APIs under test and
mirror the canonical behavior call path:

```c
#define TEST_PERIOD_MS 15000

static void test_work_fn(struct k_work *work) {
  if (feature_needs_reset()) {
    feature_select(TEST_STATE);
  }
  int rc = feature_request_action();
  LOG_INF("test: action requested (state %d) -> %d", feature_active_state(), rc);
  k_work_reschedule(&test_work, K_MSEC(TEST_PERIOD_MS));
}

static int test_init(const struct device *dev) {
  k_work_init_delayable(&test_work, test_work_fn);
  k_work_reschedule(&test_work, K_MSEC(1000));
  LOG_INF("test automation started (period %d ms, HID muted)", TEST_PERIOD_MS);
  return 0;
}
SYS_INIT(test_init, APPLICATION, 95);
```

On a peripheral that must start from clean state, do the reset in a delayed
work item (after settings load), not from `SYS_INIT` directly.

## Evidence

Derive evidence from the feature's own state machine, not a fixed keyword list.
For each automated action, write down:

1. the trigger was observed (test hook fired on schedule),
2. the intended state transition happened,
3. the peer (if any) observed the same event,
4. the underlying API returned success, not an error or timeout.

Build grep patterns from the feature's log module names and public API names,
plus generic outcome vocabulary: `init`, `enabled`, `state`, `select`, `scan`,
`advert`, `connect`, `pair`, `bond`, `result`, `fail`, `error`, `reject`,
`timeout`, errno strings. Add feature-specific terms with
`../../scripts/filter_log.sh <logfile> '<extra-pattern>'`.

Ask the same four questions of every observed role. A connectivity feature may
be proven by a connect event; a HID/state-machine feature may be proven by
report counts or transitions and never mention a connection. If an expected
event is missing, walk back through test action → feature API → transport →
peer state and add a targeted log where evidence stops. Test-only hooks are
fine for this.

## Test-only traps

- Instrumenting a shared buffer with a parser that consumes it (for example
  Zephyr `bt_data_parse`) can break the next parser. Parse a copy.
- A bonded peer may advertise without payload; a filter must decide explicitly
  whether a payload-less ad is acceptable.
- Scan/start helpers often return `-EALREADY` if called twice; guard state
  transitions instead of assuming the call always starts something.
- Bond/resource slots fill up across repeated runs. Reset stale test state after
  settings load, and make sure cleanup clears both the bond and its slot.

## Related

- Upstream hook mechanics: `../zmk-dev-crispr/SKILL.md`.
