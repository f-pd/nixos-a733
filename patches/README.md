# Kernel patches

Patches are applied on top of the latest stable kernel.org release, in the order
they appear in `index.json`, in three layers:

| Layer | Directory | Scope | When it does not apply |
|-------|-----------|-------|------------------------|
| base | `base/` | boot, clocks, pinctrl, MMC, PCIe, USB, networking, security | the build fails and CI opens an issue |
| optional | `optional/` | display, GPU, NPU, audio and the rest | the patch is skipped, the build goes on and CI opens an issue |
| board | `board/` | board device trees and their bindings | the device tree build fails |

The base and optional layers make the kernel source (`kernel/source.nix`). The board
layer is applied on top of that source only to build the device trees (`kernel/dtbs.nix`),
so a change to a board's device tree does not rebuild the kernel: the kernel keeps its
binary cache entry and only the device tree is built again.

Every patch needs an entry in `index.json`:

```json
{
  "patches": [
    {
      "file": "0001-clk-sunxi-ng-add-a733-ccu.patch",
      "layer": "base",
      "origin": "https://lore.kernel.org/...",
      "description": "A733 clock controller"
    }
  ]
}
```

- `file`: name of the file inside the layer directory.
- `layer`: `base`, `optional` or `board`.
- `origin`: where the patch comes from (mailing list thread, vendor tree commit).
- `description`: one line on what it does.

A patch file without an entry is ignored, and an entry without a file fails
evaluation. Patches apply with `patch -p1` from the root of the kernel tree.

Before a patch is applied, `kernel/source.nix` checks whether the tree already
holds it: when the patch does not apply forward but applies in reverse with no
fuzz, every line it adds is already there, so it was merged upstream. It is
left out and listed in `.a733-upstreamed` at the root of the patched source,
and CI keeps an issue with the list. A patch that is only partly upstream
passes neither check: a base patch then fails the build, an optional one is
skipped.

When the fix of a patch reached the kernel in another form (another author,
reworked hunks), neither check sees it. Mark the entry by hand:

```json
"supersededIn": { "version": "7.3.7", "by": "e35e360bd668 (\"mmc: sunxi: ...\")" }
```

From that kernel version on the patch is left out and listed with the others.
`import-stack.py` keeps the note across re-imports. When `kernel-bump` meets a
base patch that neither applies nor is upstream, its issue lists the stable
commits that may have taken the patch's place (`ci/find-superseding.py`).

## Where the patches come from

The numbered files are a vendored copy of `DockSeed/a7s-linux-mainline`, written by
`import-stack.py` together with their index entries (which carry a `stack` field); do not
edit them by hand. The `zero3w-*` files are ours and make the board layer; the unnumbered
files in `base/` are ours too, on top of the stack.
`docs/kernel-zero3w.md` has the details, the split into layers and how to refresh the copy.
