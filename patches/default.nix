# Reads patches/index.json and checks it, so a broken index fails at
# evaluation time instead of halfway through a kernel build.
#
# supersededIn = { version; by; } marks a patch whose fix reached the kernel
# in a different form (another author, reworked hunks): from that kernel
# version on it is left out. Patches merged as they are need no entry: the
# build detects them (kernel/source.nix).
{ lib }:
let
  index = lib.importJSON ./index.json;
  layers = [
    "base"
    "optional"
    "board"
  ];

  check =
    entry:
    let
      path = ./. + "/${entry.layer}/${entry.file}";
    in
    if !(lib.elem entry.layer layers) then
      throw "patches/index.json: ${entry.file} has unknown layer '${entry.layer}'"
    else if !(entry ? origin) || entry.origin == "" then
      throw "patches/index.json: ${entry.file} has no origin"
    else if !(builtins.pathExists path) then
      throw "patches/index.json: ${entry.layer}/${entry.file} does not exist"
    else if entry ? supersededIn && !(entry.supersededIn ? version && entry.supersededIn ? by) then
      throw "patches/index.json: ${entry.file} has supersededIn without version or by"
    else
      entry // { inherit path; };

  all = map check index.patches;
in
{
  inherit all;
  base = lib.filter (p: p.layer == "base") all;
  optional = lib.filter (p: p.layer == "optional") all;
  # Board device trees and their bindings: applied only where the device
  # trees are built (kernel/dtbs.nix), never to the kernel source, so a
  # change to a board leaves the kernel and its binary cache entry as they are.
  board = lib.filter (p: p.layer == "board") all;
}
