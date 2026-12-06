#!/usr/bin/env python3
"""The translation recipe: what generate.py needs from the Ghidra export, without any byte of the game.

generate.py reads three things from an export: each module's SHA-256, the order and length of every exported
instruction, and the basic-block leaders (where a region may be cut). The project decoder reads the instruction
bytes from the player's own files, which generate.py checks against the recipe's hash. These facts let the player
generate C from the supported executables and DLLs without opening Ghidra.

File: gzip JSON, schema "sacred-native-recipe" version 1:
  {"modules": {"sacred": {"file": "Sacred.exe", "sha256": ..., "instructions": N,
                          "runs": [[rva, "lengths"], ...], "leaders": [delta, ...]}, ...}}
  runs     the listing in export order, cut where the next instruction does not start where the previous ended:
           rva of the run's first instruction and one hex digit per instruction length (x86: 1..15 bytes)
  leaders  block-leader RVAs, sorted, as differences to the previous one (the first to 0)

  recipe.py make [--export DIR] [--out FILE]   recipe from an export (default analysis/export -> data/recipe.json.gz)
  recipe.py make-server --recovery DIR [--export DIR] [--client-recipe FILE] [--out FILE]
        produce a separate Android server recipe, using the existing recipe for TinCat
  recipe.py check RECIPE --assets DIR [--export DIR]
        the player's files match the recipe's hashes; with --export, the recipe lists exactly the export's listing
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Final

ROOT: Final = Path(__file__).resolve().parents[2]
SCHEMA: Final = "sacred-native-recipe"
VERSION: Final = 1
SCRED1_SHA256: Final = "531212e4a3a649c01899777982a08ee79323e2f627a79e64c58a45acdb386da8"
SCRED1_RECIPE: Final = "android-scred1-recipe.json.gz"
# generate.py's module names, the files they translate and the export directory each comes from.
MODULES: Final = (("sacred", "Sacred.exe", "sacred-startup"), ("granny", "granny.dll", "granny"),
                  ("tincat", "tincat2.dll", "tincat2"))


@dataclass(frozen=True, slots=True)
class Listing:
    """One module's translation facts: generate.py's whole view of an export."""
    sha256: str
    leaders: frozenset[int]                 # RVAs
    instructions: tuple[tuple[int, int], ...]  # (rva, length) in export order


def from_export(directory: Path) -> Listing:
    manifest = json.loads((directory / "manifest.json").read_text())
    leaders: set[int] = set()
    with gzip.open(directory / "blocks.jsonl.gz", "rt") as blocks:
        for line in blocks:
            leaders.update(int(entry["rva"], 16) for entry in json.loads(line)["entries"] if "rva" in entry)

    instructions = []
    with gzip.open(directory / "instructions.jsonl.gz", "rt") as stream:
        for line in stream:
            item = json.loads(line)
            instructions.append((int(item["address"]["rva"], 16), len(item["bytes"]) // 2))

    return Listing(manifest["sha256"], frozenset(leaders), tuple(instructions))


def encode(listing: Listing, filename: str) -> dict:
    runs: list[list] = []
    end = None
    for rva, length in listing.instructions:
        if not 1 <= length <= 15:
            raise SystemExit(f"{filename}: instruction at rva {rva:#x} is {length} bytes long")

        if rva != end:
            runs.append([rva, []])

        runs[-1][1].append(f"{length:x}")
        end = rva + length

    previous = 0
    deltas = []
    for rva in sorted(listing.leaders):
        deltas.append(rva - previous)
        previous = rva

    return {"file": filename, "sha256": listing.sha256, "instructions": len(listing.instructions),
            "runs": [[rva, "".join(lengths)] for rva, lengths in runs], "leaders": deltas}


def decode(entry: dict) -> Listing:
    instructions = []
    for rva, lengths in entry["runs"]:
        for digit in lengths:
            length = int(digit, 16)
            instructions.append((rva, length))
            rva += length

    if len(instructions) != entry["instructions"]:
        raise SystemExit(f"recipe: {entry['file']} lists {len(instructions)} instructions, "
                         f"its header says {entry['instructions']}")

    leaders, rva = set(), 0
    for delta in entry["leaders"]:
        rva += delta
        leaders.add(rva)

    return Listing(entry["sha256"], frozenset(leaders), tuple(instructions))


def load(path: Path) -> dict[str, tuple[str, Listing]]:
    """Module name -> (file name, listing)."""
    with gzip.open(path, "rt") as stream:
        data = json.load(stream)

    if data.get("schema") != SCHEMA or data.get("version") != VERSION:
        raise SystemExit(f"{path}: not a {SCHEMA} version {VERSION} file")

    modules = {name: (entry["file"], decode(entry)) for name, entry in data["modules"].items()}
    if path.name == SCRED1_RECIPE:
        if ("sacred" not in modules or set(modules) - {"sacred", "sacred_recovery"} or
                any(filename != "Sacred.exe" or listing.sha256 != SCRED1_SHA256
                    for filename, listing in modules.values())):
            raise SystemExit(f"{path}: invalid SCRED1 client recipe")
        return load(path.with_name("recipe.json.gz")) | modules
    return modules


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def make(export: Path, out: Path) -> None:
    modules = {name: encode(from_export(export / directory), filename) for name, filename, directory in MODULES}
    write_recipe(modules, out)


def make_server(export: Path, recovery: Path, client_recipe: Path, out: Path) -> None:
    server = from_export(export / "gameserver")
    recovered = from_export(recovery)
    if server.sha256 != recovered.sha256:
        raise SystemExit("The recovered server instructions belong to another executable")
    original = {address for address, _ in server.instructions}
    extra = Listing(recovered.sha256, recovered.leaders,
                    tuple(row for row in recovered.instructions if row[0] not in original))
    tincat_file, tincat = load(client_recipe)["tincat"]
    modules = {"server": encode(server, "GameServer.exe"), "tincat": encode(tincat, tincat_file)}
    if extra.instructions:
        modules["server_recovery"] = encode(extra, "GameServer.exe")
    write_recipe(modules, out)


def write_recipe(modules: dict, out: Path) -> None:
    data = {"schema": SCHEMA, "version": VERSION, "modules": modules}
    out.parent.mkdir(parents=True, exist_ok=True)
    # mtime=0: the same export gives the same file.
    with open(out, "wb") as raw, gzip.GzipFile(fileobj=raw, mode="wb", mtime=0) as stream:
        stream.write(json.dumps(data, separators=(",", ":")).encode())

    sizes = ", ".join(f"{name} {entry['instructions']} instructions in {len(entry['runs'])} runs"
                      for name, entry in modules.items())
    print(f"{out}: {out.stat().st_size} bytes; {sizes}")


def check(recipe: Path, assets: Path, export: Path | None) -> int:
    failed = 0
    for name, (filename, listing) in load(recipe).items():
        source = assets / filename
        if not source.is_file():
            print(f"{filename}: missing in {assets}")
            failed += 1
            continue

        if digest(source) != listing.sha256:
            print(f"{filename}: SHA-256 {digest(source)} is not the recipe's {listing.sha256} (another version?)")
            failed += 1
            continue

        if export is not None:
            directories = {n: d for n, _, d in MODULES}
            directories["server"] = "gameserver"
            directory = directories.get(name)
            if directory is None:
                # The recovery portion refers only to the extra entries from its separate export.
                continue
            if from_export(export / directory) != listing:
                print(f"{filename}: the recipe differs from {export / directory}")
                failed += 1
                continue

        print(f"{filename}: ok ({len(listing.instructions)} instructions, {len(listing.leaders)} leaders)")

    return 1 if failed else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    p = commands.add_parser("make")
    p.add_argument("--export", type=Path, default=ROOT / "analysis/export")
    p.add_argument("--out", type=Path, default=ROOT / "data/recipe.json.gz")
    p = commands.add_parser("make-server")
    p.add_argument("--export", type=Path, default=ROOT / "analysis/export")
    p.add_argument("--recovery", type=Path, required=True)
    p.add_argument("--client-recipe", type=Path, default=ROOT / "data/recipe.json.gz")
    p.add_argument("--out", type=Path, default=ROOT / "data/android-server-recipe.json.gz")
    p = commands.add_parser("check")
    p.add_argument("recipe", type=Path)
    p.add_argument("--assets", type=Path, required=True)
    p.add_argument("--export", type=Path)
    args = parser.parse_args()
    if args.command == "make":
        make(args.export, args.out)
        return 0
    if args.command == "make-server":
        make_server(args.export, args.recovery, args.client_recipe, args.out)
        return 0

    return check(args.recipe, args.assets, args.export)


if __name__ == "__main__":
    sys.exit(main())
