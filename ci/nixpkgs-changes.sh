#!/usr/bin/env bash
# Markdown for the release notes: what moved in nixpkgs since the previous
# release, as the mainline image sees it.
#
#   - the packages of the system whose version changed (nix store
#     diff-closures of the previous release's system and this one);
#   - the CVEs that nixpkgs commits between the two locks name, for those
#     packages. A version bump often fixes CVEs that its commit does not
#     name, so the first list is the complete one.
#
# Usage: nixpkgs-changes.sh <previous tag>
# Needs nix with the project's caches, git, jq and python3. Never fails the
# release: what cannot be found is said in the output.
set -uo pipefail

prev=${1:?no previous tag}
attr=nixosConfigurations.generic.config.system.build.toplevel
work=$(mktemp -d)
trap 'git worktree remove --force "$work/prev" > /dev/null 2>&1; rm -rf "$work"' EXIT

git fetch -q --depth=1 origin "refs/tags/$prev:refs/tags/$prev" 2> /dev/null || true
if ! old_lock=$(git show "$prev:flake.lock" 2> /dev/null); then
  echo "nixpkgs: the lock of $prev could not be read."
  exit 0
fi
old=$(jq -r .nodes.nixpkgs.locked.rev <<< "$old_lock")
new=$(jq -r .nodes.nixpkgs.locked.rev flake.lock)
branch=$(jq -r '.nodes.nixpkgs.original.ref // "nixpkgs"' flake.lock)

echo "### nixpkgs"
echo
if [ "$old" = "$new" ]; then
  echo "\`$branch\` unchanged since $prev (\`${new:0:12}\`)."
  exit 0
fi
echo "\`$branch\` moved since $prev:" \
  "[\`${old:0:12}\` → \`${new:0:12}\`](https://github.com/NixOS/nixpkgs/compare/$old...$new)."
echo

# The previous system comes from the caches only: nothing is built for it.
: > "$work/closure.txt"
git worktree add -q --detach "$work/prev" "$prev" 2> /dev/null
if old_top=$(nix build --no-link --print-out-paths --max-jobs 0 "$work/prev#$attr" 2> "$work/old.log") &&
  new_top=$(nix build --no-link --print-out-paths ".#$attr" 2> "$work/new.log"); then
  nix store diff-closures "$old_top" "$new_top" | sed 's/\x1b\[[0-9;]*m//g' | grep '→' > "$work/closure.txt"
  closure=ok
else
  closure=missing
fi

# Commit messages between the two locks, without trees or files.
since=$(($(jq -r .nodes.nixpkgs.locked.lastModified <<< "$old_lock") - 3 * 86400))
git init -q "$work/nixpkgs"
if GIT_NO_LAZY_FETCH=1 git -C "$work/nixpkgs" fetch -q --filter=tree:0 \
  --shallow-since="@$since" https://github.com/NixOS/nixpkgs "$new" 2> /dev/null &&
  git -C "$work/nixpkgs" merge-base --is-ancestor "$old" "$new" 2> /dev/null; then
  git -C "$work/nixpkgs" log --format='%x1e%s%n%b' "$old..$new" > "$work/log.txt"
  log=ok
else
  : > "$work/log.txt"
  log=missing
fi

CLOSURE=$closure LOG=$log python3 - "$work/closure.txt" "$work/log.txt" << 'EOF'
import os, re, sys

closure_file, log_file = sys.argv[1:3]
changed = {}
for line in open(closure_file, encoding="utf-8", errors="replace"):
    name, _, rest = line.strip().partition(": ")
    if name and "→" in rest:
        changed[name] = rest.split(",")[0].strip()

cves = {}
named = {}
other = set()
for msg in open(log_file, encoding="utf-8", errors="replace").read().split("\x1e"):
    found = sorted(set(re.findall(r"CVE-\d{4}-\d+", msg)))
    if not found:
        continue
    subject = re.sub(r"^\[Backport [^\]]*\]\s*", "", msg.strip().splitlines()[0])
    pkg = subject.split(":")[0].strip().split(".")[-1]
    named.setdefault(pkg, set()).update(found)
    if pkg in changed:
        cves.setdefault(pkg, set()).update(found)
    else:
        other.update(found)

def link(c):
    return f"[{c}](https://nvd.nist.gov/vuln/detail/{c})"

if os.environ["CLOSURE"] != "ok":
    print("The system of the previous release is not in the caches: no package list.")
elif not changed:
    print("No package of the system changed version.")
else:
    print(f"Packages of the system that changed version ({len(changed)}):")
    print()
    print("| Package | Version | Security fixes named in nixpkgs |")
    print("|---|---|---|")
    for name in sorted(changed):
        fixes = ", ".join(link(c) for c in sorted(cves.get(name, ())))
        print(f"| {name} | {changed[name]} | {fixes} |")
print()
if os.environ["LOG"] != "ok":
    print("The nixpkgs history could not be read: no CVE list.")
elif os.environ["CLOSURE"] != "ok":
    print("CVEs named by nixpkgs commits in this range, in this system or not:")
    print()
    for name in sorted(named):
        print(f"- {name}: " + ", ".join(link(c) for c in sorted(named[name])))
else:
    print(f"CVEs named by nixpkgs commits for packages outside this system: {len(other)}.")
EOF
