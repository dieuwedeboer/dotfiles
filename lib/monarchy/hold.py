#!/usr/bin/env python3
"""The packages that have to be held with a seed package.

Reads `pacman -Qi` (installed) and `pacman -Si` (repo) output and the names
`pacman -Qu` reports, and prints one name per line. A held package keeps the
sonames its installed version needs, so a pending upgrade that would stop
providing one is held too; and a pending upgrade that needs a soname only the
new version of a held package provides cannot go in either. ADR 0012.

--needs names a file of sonames the seed links against but does not declare,
one per line in pacman's spelling (libfoo.so=6-64). The titlebars plugin
links libhyprgraphics without depending on hyprgraphics.

--unmet prints something else, "<package> <soname>" lines: each pending
upgrade and a soname it needs that nothing installed will provide once the
upgrades are in. The caller asks pacman whether a repo has it.
"""

import argparse
import sys
from pathlib import Path


def parse(text: str) -> dict[str, dict[str, set[str]]]:
    pkgs: dict[str, dict[str, set[str]]] = {}
    for block in text.split("\n\n"):
        fields: dict[str, str] = {}
        for line in block.splitlines():
            key, sep, value = line.partition(":")
            if sep:
                fields[key.strip()] = value.strip()
        name = fields.get("Name")
        # pacman -Si lists every repo that carries a name; the first is the
        # one pacman would install.
        if not name or name in pkgs:
            continue

        def sonames(field: str) -> set[str]:
            return {w for w in fields.get(field, "").split() if ".so=" in w}

        pkgs[name] = {"provides": sonames("Provides"), "depends": sonames("Depends On")}
    return pkgs


def closure(seed: str, installed, repo, pending: set[str]) -> set[str]:
    held = {seed}
    changed = True
    while changed:
        changed = False
        needed = set().union(*(installed.get(h, {}).get("depends", set()) for h in held))
        new_only = set()
        for h in held:
            if h in repo and h in installed:
                new_only |= repo[h]["provides"] - installed[h]["provides"]
        for name in sorted(pending - held):
            if name not in installed or name not in repo:
                continue
            drops = installed[name]["provides"] - repo[name]["provides"]
            if drops & needed or repo[name]["depends"] & new_only:
                held.add(name)
                changed = True
    return held


def provided_after(installed, repo, upgrading: set[str]) -> set[str]:
    after = set()
    for name, pkg in installed.items():
        after |= (repo[name] if name in upgrading and name in repo else pkg)["provides"]
    return after


def library(soname: str) -> tuple[str, str]:
    name, _, version = soname.partition("=")
    return name, version.rpartition("-")[2]


def mismatched(needs: set[str], after: set[str]) -> list[str]:
    known = {library(so) for so in after}
    return sorted(so for so in needs - after if library(so) in known)


def unmet(installed, repo, pending: set[str]) -> list[tuple[str, str]]:
    after = provided_after(installed, repo, pending)
    return [(n, so) for n in sorted(pending & repo.keys()) for so in sorted(repo[n]["depends"] - after)]


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--installed", required=True)
    p.add_argument("--repo", required=True)
    p.add_argument("--pending", required=True)
    p.add_argument("--needs")
    p.add_argument("--unmet", action="store_true")
    p.add_argument("--held", default="", help="names already held, space-separated")
    p.add_argument(
        "--mismatched",
        action="store_true",
        help="print the --needs sonames whose library will be installed in another version",
    )
    p.add_argument("seed", nargs="?")
    args = p.parse_args()
    installed = parse(Path(args.installed).read_text())
    repo = parse(Path(args.repo).read_text())
    pending = {line.split()[0] for line in Path(args.pending).read_text().splitlines() if line.strip()}
    if args.unmet:
        for name, so in unmet(installed, repo, pending):
            print(name, so)
        return 0
    extra = {w for w in Path(args.needs).read_text().split() if ".so=" in w} if args.needs else set()
    if args.mismatched:
        for so in mismatched(extra, provided_after(installed, repo, pending - set(args.held.split()))):
            print(so)
        return 0
    if not args.seed:
        p.error("a seed package is needed")
    if extra:
        seed = installed.setdefault(args.seed, {"provides": set(), "depends": set()})
        seed["depends"] = seed["depends"] | extra
    for name in sorted(closure(args.seed, installed, repo, pending)):
        print(name)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except SystemExit:
        raise
    except Exception as e:
        print(f"hold: {e}", file=sys.stderr)
        raise SystemExit(1)
