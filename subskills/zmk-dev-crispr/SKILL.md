---
name: zmk-dev-crispr
description: CRISPR-style targeted edits, patching, sideloading and hooking to inject behavior into upstream ZMK from a module - marked CMake call-site hooks, DTS/Kconfig gating, idempotent apply/restore, force-included prototypes, and when to use a full-file override instead. Use when adding a module that must hook into or edit ZMK core, split transport, behaviors or endpoints.
---

# CRISPR-style edits to upstream ZMK from a module

A module can extend ZMK without forking it by editing upstream source files at
configure time. Keep those edits tiny, marked, reversible, and gated on an
explicit switch. Three patterns are in common use; pick the smallest one that
fits.

## Why "CRISPR"?

The workflow mirrors CRISPR-Cas9 gene editing: the unique marker/anchor is the
guide RNA, the CMake helper makes the precise cut-and-replace, and the inserted
function call is the edited gene. `unpatch_file()` is the reversal or repair
path. Non-unique anchors are the off-target risk, hence the marker checks and
the final diff review.

What it bundles is a feature or concept change in a portable patch/diff,
ingredient-sized form factor: one small, marked edit that can be applied to an
upstream ZMK checkout the way an ingredient is added to a recipe. The "genome"
is the upstream ZMK source, and the diff is the transferable ingredient.

## 1. Inline call-site patch (preferred)

- Put the algorithm in module source (`src/*.c`), never in CMake.
- Insert only a function call at each upstream site, guarded by the feature's
  Kconfig symbol.
- Mark every insertion with a unique comment such as
  `ZMK_MYFEATURE_PATCH_CENTRAL_CONNECTED_0_4`. The suffix records the ZMK
  generation the anchor was written for.
- Store `OLD` / `NEW` / `MARKER` strings in `patches_<area>.cmake`, one file per
  upstream area (`central.c`, `peripheral.c`, `ble.c`, `endpoints.c`, ...).
- Use a helper with this contract:

```cmake
function(myfeature_patch_file REL OLD NEW MARKER)
  set(_f "${APPLICATION_SOURCE_DIR}/${REL}")
  if(NOT EXISTS "${_f}")
    message(WARNING "myfeature: patch target missing: ${_f}")
    return()
  endif()
  file(READ "${_f}" _content)
  if(_content MATCHES "${MARKER}")
    return()                      # idempotent: already applied
  endif()
  string(REPLACE "${OLD}" "${NEW}" _patched "${_content}")
  if(_patched STREQUAL _content)
    message(WARNING "myfeature: patch anchor not found in ${REL}")
  else()
    file(WRITE "${_f}" "${_patched}")
    message(STATUS "myfeature: patched ${REL}")
  endif()
endfunction()
```

- Provide the inverse `myfeature_unpatch_file()` and call it when the feature
  is disabled, in reverse order of application. Both directions must be
  idempotent so repeated configures are harmless.
- Force-include the helper prototypes into the app target so each inserted line
  stays a single call:

```cmake
set_property(TARGET app APPEND PROPERTY COMPILE_OPTIONS
  -include "${ZEPHYR_CURRENT_MODULE_DIR}/include/zmk/myfeature/patches.h")
```

- Build-time switch can be a Kconfig boolean (`CONFIG_ZMK_MYFEATURE`) or a DTS
  node. For a DTS-only feature, use `dt_comp_path()` and
  `dt_node_has_status()` to decide whether to compile and patch, with no
  `CONFIG_*` option at all.

Anchor selection matters: use a short, exact snippet that is unique in the
file, and assert it still exists. A warning about a missing anchor means the
upstream code changed — fix the anchor rather than silently skipping the hook.

## 2. Append-only private API hooks

When an upstream function or variable is `static`, a module cannot call it
directly. Append a small exported pointer or wrapper to the upstream file
instead of rewriting its declaration. This is the hook for private APIs.

```cmake
file(READ "${APPLICATION_SOURCE_DIR}/src/keymap.c" CONTENTS)
if(NOT CONTENTS MATCHES "_ptr_zmk_keymap_layer_default")
  file(APPEND "${APPLICATION_SOURCE_DIR}/src/keymap.c"
       "uint8_t *_ptr_zmk_keymap_layer_default = &_zmk_keymap_layer_default;\n")
endif()
```

For a private function, append a function pointer or a plain wrapper with the
same marker discipline, then declare it `extern` in the module. No upstream
line is rewritten.

The marker check makes the append idempotent. Also provide a restore step that
removes the appended block when the feature is disabled; otherwise a stale
pointer remains in the upstream tree.

## 3. Full-file override (last resort)

When a feature needs broad changes to one upstream file, suppress the original
and compile a module-local copy.

```cmake
set_source_files_properties(
  ${APPLICATION_SOURCE_DIR}/src/split/bluetooth/peripheral.c
  TARGET_DIRECTORY app PROPERTIES HEADER_FILE_ONLY ON)
zephyr_library_sources(src/split/bluetooth/peripheral.c)
```

This is heavily coupled to one ZMK version: every upstream fix must be
manually merged into the copy. Prefer inline call-site patches; use this only
when the number of changes makes them impractical.

## Workflow

1. Identify the upstream hook points and choose the smallest pattern.
2. Define the gate (Kconfig or DTS node) and the patch markers.
3. Add the CMake helper, `patches_*.cmake` files, apply/restore calls, and
   helper prototypes via force-include.
4. Build with the feature **enabled** and check for `patched ...` messages and
   no `anchor not found` warnings.
5. Build with the feature **disabled** and confirm the upstream files are
   restored (no markers left in `zmk/app`).
6. Inspect the diff: it should contain only the marked insertions.
7. After a ZMK upgrade, reconfigure and watch for missing-anchor warnings;
   update anchors deliberately.

## Avoid

- Permanent manual edits to upstream sources.
- Algorithms embedded in CMake replacement strings.
- Non-unique anchors or unmarked insertions.
- Leaving a feature patched after it has been disabled or removed.
- Full-file copies for a one-line hook.

Configure-time patches modify the upstream working tree. Keep it under version
control so accidental or stale edits are visible and restorable.

## Related

- Showcase / working template:
  [`badjeff/zmk-feature-ble-scan-window`](https://github.com/badjeff/zmk-feature-ble-scan-window).
  It is a DTS-driven module that uses this exact pattern: all logic in
  `src/ble_scan_window.c`, one-line hook calls in upstream `central.c`, six
  marked `ZMK_BLE_SCAN_WINDOW_PATCH_*_0_4` anchors, and idempotent
  apply/restore in `patches_central.cmake`. No Kconfig switch, no full-file
  copy. Use it as a starting template for a new marked edit.
- Using test-only hooks in unattended runs: `../zmk-dev-test/SKILL.md`.
