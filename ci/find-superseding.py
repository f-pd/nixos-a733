#!/usr/bin/env python3
"""Look for the upstream commit that may have taken a patch's place.

Usage: find-superseding.py <patch> <old-version> <new-version>

When a base patch neither applies nor is already in the tree on a new
kernel release, the usual reason is that the same fix reached the stable
tree in another form (another author, reworded hunks). This lists the
stable commits between the two releases that touch the files of the patch,
ranked by what they share with it: Fixes: tags, subject, files. The result
is a hint for a human, written as Markdown; nothing is decided from it.
"""

import re
import subprocess
import sys
import tempfile

STABLE = "https://github.com/gregkh/linux"


def git(repo, *args):
    return subprocess.run(
        ["git", "-C", repo, *args], check=True, text=True, capture_output=True
    ).stdout


def patch_facts(path):
    text = open(path, encoding="utf-8", errors="replace").read()
    m = re.search(r"^Subject: (?:\[PATCH[^\]]*\] )?(.+(?:\n .+)*)", text, re.M)
    subject = re.sub(r"\s+", " ", m.group(1)).strip() if m else ""
    fixes = set(re.findall(r"^Fixes: ([0-9a-f]{12})", text, re.M))
    files = set(re.findall(r"^\+\+\+ b/(\S+)", text, re.M))
    files |= set(re.findall(r"^--- a/(\S+)", text, re.M))
    return subject, fixes, files


def main():
    patch, old, new = sys.argv[1:4]
    subject, fixes, files = patch_facts(patch)
    repo = tempfile.mkdtemp(prefix="stable-")
    git(repo, "init", "-q")
    # Commits and trees only, from the old release on: a few MB.
    git(
        repo,
        "fetch",
        "-q",
        "--filter=blob:none",
        f"--shallow-exclude=v{old}",
        STABLE,
        f"refs/tags/v{new}:refs/tags/v{new}",
    )
    log = git(
        repo,
        "log",
        "--format=%x00%H%x01%s%x01%B",
        f"v{new}",
        "--",
        *sorted(files),
    )
    # The commits at the shallow edge look as if they added every file.
    try:
        edge = set(open(f"{repo}/.git/shallow").read().split())
    except FileNotFoundError:
        edge = set()
    found = []
    for entry in log.split("\0")[1:]:
        sha, subj, body = entry.split("\x01", 2)
        if sha in edge:
            continue
        upstream = re.search(r"(?:commit |Upstream commit )([0-9a-f]{12})", body)
        shared = fixes & set(re.findall(r"^Fixes: ([0-9a-f]{12})", body, re.M))
        score = 2 * len(shared) + (3 if subj.strip() == subject else 0)
        found.append((score, sha[:12], subj.strip(), upstream, shared))
    found.sort(key=lambda f: -f[0])

    print(f"Stable commits between {old} and {new} that touch the files of the patch")
    print(f"(`{subject}`), most likely first:")
    print()
    if not found:
        print("- none: the conflict comes from elsewhere (context moved, files renamed).")
    for score, sha, subj, upstream, shared in found[:8]:
        notes = []
        if shared:
            notes.append("same Fixes: " + ", ".join(sorted(shared)))
        if upstream:
            notes.append("upstream " + upstream.group(1))
        tail = f" ({'; '.join(notes)})" if notes else ""
        print(f"- `{sha}` {subj}{tail}")


if __name__ == "__main__":
    main()
