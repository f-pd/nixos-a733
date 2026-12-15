#!/usr/bin/env python3
"""Write the component versions into README.md from the files that pin them.

Usage: readme-versions.py [--check]

Every version shown in README.md between the markers
<!-- versions:start --> and <!-- versions:end --> (the Builds tables) and
between <!-- download:start --> and <!-- download:end --> (the commands to
write the latest image) is read from the repository: VERSION, flake.lock,
kernel/version.json, patches/index.json, bootloader/sources.json,
aic8800/sources.json and vendor/sources.json. Nothing in those blocks is edited by hand.

Without arguments the blocks are rewritten in place. With --check nothing is
written and the exit status is 1 when README.md is out of date.

Run by kernel-bump and promote.sh before they commit, and by the readme
workflow on every push to main and develop.
"""

import json
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
README = ROOT / "README.md"
REPO = "f-pd/nixos-a733"


def load(path):
    return json.loads((ROOT / path).read_text())


def commit(owner, repo, rev):
    return f"[`{rev[:7]}`](https://github.com/{owner}/{repo}/commit/{rev})"


def branch(owner, repo, name):
    return f"[`{owner}/{repo}`](https://github.com/{owner}/{repo}/tree/{name}) `{name}`"


def kernel_changelog(version):
    major = version.split(".")[0]
    return (
        f"[{version}](https://cdn.kernel.org/pub/linux/kernel/v{major}.x/"
        f"ChangeLog-{version})"
    )


def table(rows):
    out = ["| Component | Version | Source |", "|-----------|---------|--------|"]
    out += [f"| {name} | {version} | {source} |" for name, version, source in rows]
    return out


def nixpkgs_row():
    node = load("flake.lock")["nodes"]["nixpkgs"]
    locked, original = node["locked"], node["original"]
    date = datetime.fromtimestamp(locked["lastModified"], timezone.utc)
    return (
        "NixOS (nixpkgs)",
        f"`{original.get('ref', 'pinned')}` of {date:%Y-%m-%d}",
        commit(locked["owner"], locked["repo"], locked["rev"]),
    )


def patch_origins(patches):
    origins = set()
    for p in patches:
        m = re.match(
            r"https://github\.com/([^/]+)/([^/]+)/blob/([0-9a-f]{7,40})/",
            p["origin"],
        )
        if m:
            owner, repo, rev = m.groups()
            origins.add(
                f"[`{owner}/{repo}@{rev[:7]}`]"
                f"(https://github.com/{owner}/{repo}/tree/{rev})"
            )
    return ", ".join(sorted(origins)) or "this repository"


def mainline():
    kernel = load("kernel/version.json")
    patches = load("patches/index.json")["patches"]
    base = sum(p["layer"] == "base" for p in patches)
    optional = sum(p["layer"] == "optional" for p in patches)
    boot = load("bootloader/sources.json")
    rows = [
        nixpkgs_row(),
        (
            "Linux, latest stable",
            kernel_changelog(kernel["version"]),
            "kernel.org, `kernel/version.json`, moved nightly by `kernel-bump`",
        ),
        (
            "A733 patches",
            f"{base} base, {optional} optional",
            patch_origins(patches) + ", `patches/index.json`",
        ),
    ]
    for key, name in (("tf-a", "TF-A"), ("u-boot", "U-Boot")):
        s = boot[key]
        rows.append(
            (
                name,
                f"{commit(s['owner'], s['repo'], s['rev'])} + "
                f"{len(s.get('series', {}).get('patches', [])) + len(s.get('patches', []))} patches",
                # A source pinned to a commit with no branch named.
                branch(s["owner"], s["repo"], s["branch"])
                if "branch" in s
                else f"[`{s['owner']}/{s['repo']}`](https://github.com/{s['owner']}/{s['repo']})",
            )
        )
    aic = load("aic8800/sources.json")
    d, fw = aic["driver"], aic["firmware"]
    rows.append(
        (
            "Wi-Fi/BT driver (AIC8800D80)",
            f"{d['series']} @ {commit(d['owner'], d['repo'], d['rev'])} + "
            f"{len(list((ROOT / 'aic8800' / 'patches').glob('*.patch')))} patches",
            f"[`{d['owner']}/{d['repo']}`](https://github.com/{d['owner']}/{d['repo']}"
            f"/tree/{d['rev']}/{d['path']}) `{d['path']}`",
        )
    )
    rows.append(
        (
            "Wi-Fi/BT firmware (aic8800d80)",
            f"[`{fw['tag']}`]({fw['url']}/-/tree/{fw['tag']}/aic/aic8800d80)",
            f"[`linux-firmware`]({fw['url']}), `LICENSE.aic`",
        )
    )
    return table(rows)


def vendor():
    v = load("vendor/sources.json")
    k, u, fw, pk = v["kernel"], v["u-boot"], v["firmware"], v["packages"]
    files = pk["files"]
    pkg_src = branch(pk["owner"], pk["repo"], pk["branch"]) + " @ " + commit(
        pk["owner"], pk["repo"], pk["rev"]
    )
    rows = [
        (
            "Linux",
            f"{k['version']} @ {commit(k['owner'], k['repo'], k['rev'])}",
            branch(k["owner"], k["repo"], k["branch"]),
        ),
        (
            "U-Boot",
            f"{u['version']} @ {commit(u['owner'], u['repo'], u['rev'])}",
            branch(u["owner"], u["repo"], u["branch"]),
        ),
        (
            "Wi-Fi/BT firmware (aic8800d80)",
            commit(fw["owner"], fw["repo"], fw["rev"]),
            f"[`{fw['owner']}/{fw['repo']}`](https://github.com/{fw['owner']}/{fw['repo']})",
        ),
    ]
    for key, name in (
        ("libcedarc", "Video engine (libcedarc)"),
        ("gst-omx", "GStreamer OMX"),
        ("libAWIspApi", "Camera ISP (libAWIspApi)"),
        ("gpu", "GPU drivers (PowerVR)"),
    ):
        if key in files and files[key].get("version"):
            rows.append((name, files[key]["version"], pkg_src))
    if pk.get("npuVersion"):
        rows.append(("NPU runtime (viplite)", f"`{pk['npuVersion']}`", pkg_src))
    return table(rows)


def versions_block():
    version = (ROOT / "VERSION").read_text().strip()
    return [
        f"nixos-a733 **{version}**. These tables are written by `ci/readme-versions.py`",
        "from the files that pin each component, so they always match the branch they",
        "are on: on `main` the latest release, on",
        f"[`develop`](https://github.com/{REPO}/blob/develop/README.md#builds) what the",
        "next release will ship.",
        "",
        "### Mainline",
        "",
        "Runs on the Orange Pi Zero 3W. Published under Releases.",
        "",
        *mainline(),
        "",
        "### Vendor",
        "",
        "The manufacturer's kernel, boot chain, firmware and drivers: see",
        "[vendor/README.md](vendor/README.md). Published under Releases.",
        "",
        *vendor(),
    ]


def download_block():
    tag = "v" + (ROOT / "VERSION").read_text().strip()
    lines = ["```"]
    for comment, img in (
        ("# mainline", f"nixos-a733-{tag}.img.zst"),
        ("# or vendor", f"nixos-a733-vendor-{tag}.img.zst"),
    ):
        lines += [
            comment,
            f"sha256sum -c {img}.sha256",
            f"zstd -dc {img} | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress",
        ]
    return lines + ["```"]


def replace(text, name, lines):
    start, end = f"<!-- {name}:start -->", f"<!-- {name}:end -->"
    pattern = re.compile(re.escape(start) + r".*?" + re.escape(end), re.S)
    if len(pattern.findall(text)) != 1:
        sys.exit(f"README.md: expected one {start} ... {end} block")
    body = "\n".join([start, *lines, end])
    return pattern.sub(lambda _: body, text)


def main():
    check = sys.argv[1:] == ["--check"]
    old = README.read_text()
    new = replace(old, "versions", versions_block())
    new = replace(new, "download", download_block())
    if new == old:
        return 0
    if check:
        print("README.md is out of date: run ci/readme-versions.py", file=sys.stderr)
        return 1
    README.write_text(new)
    print("README.md updated", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
