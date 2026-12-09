#!/usr/bin/env python3
"""Build a private ARM64 iOS Simulator module from supported Sacred Gold files."""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ANDROID = Path(__file__).resolve().parents[1] / "android"
sys.path.insert(0, str(ANDROID / "tools/launcher"))
from build_game import DEFINES, FLAGS, INCLUDES, RECIPE  # noqa: E402

TARGET = "arm64-apple-ios15.0-simulator"
LIBRARY = "libsacred_game.dylib"


def executable(name: str) -> str:
    found = shutil.which(name)
    if not found and os.name == "nt":
        found = shutil.which(name + ".exe")
    if not found:
        raise ValueError(f"Tool not found: {name}")
    return found


def build(assets: Path, output: Path, headers: Path, clang: str, linker: str, nm: str, jobs: int) -> None:
    scred1 = RECIPE.digest(assets / "Sacred.exe") == RECIPE.SCRED1_SHA256
    recipe = ANDROID / "data" / (RECIPE.SCRED1_RECIPE if scred1 else "recipe.json.gz")
    if not (headers / "setjmp.h").is_file() or not (headers / "math.h").is_file():
        raise ValueError("Provide the Darwin C headers directory, such as Zig's lib/libc/include/any-macos-any")
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="sacred-objects-", dir=output) as temp:
        work = Path(temp)
        generated = work / "generated"
        environment = os.environ.copy()
        for key in ("SACRED_EXPORT_DIR", "SACRED_SERVER_RECOVERY_DIR"):
            environment.pop(key, None)
        environment.update(SACRED_ASSETS=str(assets), SACRED_RECIPE=str(recipe), SACRED_GENERATED_DIR=str(generated))
        # The generator checks the original files against the hashes in the selected recipe.
        subprocess.run([sys.executable, "-B", str(ANDROID / "tools/lift/generate.py")],
                       cwd=ANDROID, env=environment, check=True)
        sources = sorted(generated.rglob("*.c"))
        if not (generated / "register.c").is_file() or not sources:
            raise ValueError("The game module sources were not generated")
        if not scred1:
            sources.append(ANDROID / "runtime/sacred/native.c")

        flags = [clang, f"--target={TARGET}", *DEFINES, *FLAGS, "-mno-outline", "-isystem", str(headers)]
        flags.extend(f"-I{ANDROID / include}" for include in INCLUDES)

        def compile_source(item: tuple[int, Path]) -> str:
            index, source = item
            name = f"object-{index}.o"
            subprocess.run([*flags, "-c", str(source), "-o", name], cwd=work, check=True)
            return name

        with ThreadPoolExecutor(max_workers=jobs) as pool:
            objects = [""] * len(sources)
            pending = {pool.submit(compile_source, item): item[0] for item in enumerate(sources)}
            for done, task in enumerate(as_completed(pending), 1):
                objects[pending[task]] = task.result()
                if done % 100 == 0 or done == len(sources):
                    print(f"Compiled {done} of {len(sources)} sources", flush=True)

        response = work / "objects.rsp"
        response.write_text("\n".join(objects), encoding="ascii")
        # The app provides the runtime helpers. The simulator process already loads Darwin's system libraries.
        subprocess.run([linker, "-dylib", "-arch", "arm64", "-platform_version", "ios-simulator", "15.0", "15.0",
                        "-undefined", "dynamic_lookup", "-adhoc_codesign", "-install_name", f"@rpath/{LIBRARY}",
                        "-exported_symbol", "_sacred_game_module", "-o", LIBRARY, "@objects.rsp"],
                       cwd=work, check=True)
        symbols = subprocess.check_output([nm, "-g", "--defined-only", str(work / LIBRARY)], text=True)
        if not any(row.endswith(" _sacred_game_module") for row in symbols.splitlines()):
            raise ValueError("The compiled library is missing its game module entry")
        (work / LIBRARY).replace(output / LIBRARY)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--assets", required=True, type=Path, help="your private original Sacred Gold folder")
    parser.add_argument("--out", required=True, type=Path, help="private output directory")
    parser.add_argument("--darwin-headers", required=True, type=Path)
    parser.add_argument("--clang", default="clang")
    parser.add_argument("--linker", default="ld64.lld")
    parser.add_argument("--nm", default="llvm-nm")
    parser.add_argument("--jobs", default=min(8, os.cpu_count() or 2), type=int)
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    try:
        build(args.assets.resolve(), args.out.resolve(), args.darwin_headers.resolve(),
              executable(args.clang), executable(args.linker), executable(args.nm), args.jobs)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Private module build failed: {error}", file=sys.stderr)
        return 1
    print(f"Private module: {args.out.resolve() / LIBRARY}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
