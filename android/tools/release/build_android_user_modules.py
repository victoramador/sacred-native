#!/usr/bin/env python3
"""Build a private ARM64 module ZIP from your supported Sacred Gold installation.

Requires Python 3.10+ and Android NDK r28 or newer. Use the runtime APK from the
same release as these sources. Add --host to include the optional LAN server.
Import the resulting ZIP into the Android app and keep it for personal use.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LIFT = ROOT / "tools/lift"
sys.path.insert(0, str(ROOT / "tools/launcher"))
from build_game import DEFINES, FLAGS, INCLUDES, RECIPE  # noqa: E402


@dataclass(frozen=True)
class Module:
    name: str
    bootstrap: str
    recipe: str
    server: bool = False

    @property
    def filename(self) -> str:
        return f"lib{self.name}.so"

    @property
    def entry(self) -> str:
        return "sacred_server_module" if self.server else "sacred_game_module"


CLIENT = Module("sacred_game", "libmain.so", "recipe.json.gz")
SERVER = Module("sacred_server_game", "libsacred_server.so", "android-server-recipe.json.gz", server=True)


def ndk_bin(ndk: Path) -> Path:
    properties = ndk / "source.properties"
    version = re.search(r"(?m)^Pkg\.Revision\s*=\s*(\d+)", properties.read_text(encoding="utf-8"))
    if not version or int(version[1]) < 28:
        raise ValueError("Android NDK r28 or newer is required")
    host = {"Windows": "windows-x86_64", "Linux": "linux-x86_64", "Darwin": "darwin-x86_64"}.get(platform.system())
    if host is None:
        raise ValueError(f"Unsupported NDK host: {platform.system()}")
    return ndk / "toolchains/llvm/prebuilt" / host / "bin"


def tool(bin_dir: Path, name: str) -> Path:
    executable = bin_dir / (name + ".exe" if os.name == "nt" else name)
    if not executable.is_file():
        raise ValueError(f"NDK tool not found: {executable}")
    return executable


def output(*args: Path | str) -> str:
    return subprocess.check_output(args, text=True, encoding="utf-8")


def has_symbol(nm: Path, binary: Path, symbol: str) -> bool:
    return any(line.rsplit(maxsplit=1)[-1] == symbol
               for line in output(nm, "-D", "--defined-only", binary).splitlines() if line.strip())


def dynamic_library(readelf: Path, binary: Path, tag: str, name: str) -> bool:
    return any(f"({tag})" in line and f"[{name}]" in line for line in output(readelf, "-d", binary).splitlines())


def extract_bootstrap(apk: zipfile.ZipFile, module: Module, directory: Path, nm: Path, readelf: Path) -> Path:
    member = f"lib/arm64-v8a/{module.bootstrap}"
    bootstrap = directory / module.bootstrap
    with apk.open(member) as source, bootstrap.open("xb") as target:
        shutil.copyfileobj(source, target)
    if (not dynamic_library(readelf, bootstrap, "SONAME", bootstrap.name)
            or not has_symbol(nm, bootstrap, "recomp_run") or has_symbol(nm, bootstrap, module.entry)):
        raise ValueError(f"{member} is not the expected runtime-only library")
    return bootstrap


def select_recipe(module: Module, assets: Path) -> Path:
    if not module.server and RECIPE.digest(assets / "Sacred.exe") == RECIPE.SCRED1_SHA256:
        return ROOT / "data" / RECIPE.SCRED1_RECIPE
    return ROOT / "data" / module.recipe


def generate(module: Module, recipe: Path, assets: Path, generated: Path) -> list[Path]:
    env = os.environ.copy()
    env.pop("SACRED_EXPORT_DIR", None)
    env.pop("SACRED_SERVER_RECOVERY_DIR", None)
    env.update(SACRED_ASSETS=str(assets), SACRED_RECIPE=str(recipe), SACRED_GENERATED_DIR=str(generated))
    command = [sys.executable, "-B", str(LIFT / "generate.py")]
    if module.server:
        command.append("--server-only")
    subprocess.run(command, cwd=ROOT, env=env, check=True)
    sources = sorted(generated.rglob("*.c"))
    if not sources:
        raise ValueError(f"No C sources were generated for {module.name}")
    if not module.server and recipe.name != RECIPE.SCRED1_RECIPE:
        sources.append(ROOT / "runtime/sacred/native.c")
    return sources


def build_module(module: Module, assets: Path, bootstrap: Path, bin_dir: Path, jobs: int) -> Path:
    nm = tool(bin_dir, "llvm-nm")
    readelf = tool(bin_dir, "llvm-readelf")
    compiler = [str(tool(bin_dir, "clang")), "--target=aarch64-linux-android26"]
    directory = bootstrap.parent
    recipe = select_recipe(module, assets)
    print(f"Generating {module.filename}", flush=True)
    sources = generate(module, recipe, assets, directory / "generated")
    compile_flags = [*FLAGS, *DEFINES, "-mno-outline", *(f"-I{ROOT / include}" for include in INCLUDES)]

    def compile_source(item: tuple[int, Path]) -> Path:
        index, source = item
        obj = directory / f"m{index}.o"
        subprocess.run([*compiler, *compile_flags, "-c", source, "-o", obj], check=True)
        return obj

    objects = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        for obj in pool.map(compile_source, enumerate(sources)):
            objects.append(obj)
            if len(objects) == len(sources) or len(objects) % 25 == 0:
                print(f"Compiled {len(objects)} of {len(sources)} sources for {module.filename}", flush=True)

    # Build directories may contain spaces and Windows command lines are size-limited.
    response = directory / "objects.rsp"
    response.write_text("\n".join(obj.name for obj in objects), encoding="ascii")
    library = directory / module.filename
    subprocess.run([*compiler, "-shared", "-Wl,--no-undefined", "-Wl,--allow-shlib-undefined",
                    "-Wl,-z,max-page-size=16384", f"-Wl,-soname,{library.name}",
                    "-o", library.name, "@objects.rsp", bootstrap.name, "-lm"], cwd=directory, check=True)
    if not (has_symbol(nm, library, module.entry) and dynamic_library(readelf, library, "NEEDED", bootstrap.name)):
        raise ValueError(f"{library.name} is missing the module entry or runtime dependency")
    return library


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--assets", type=Path, required=True, help="directory of your English Sacred Gold GOG installation")
    parser.add_argument("--ndk", type=Path, required=True, help="Android NDK installation directory")
    parser.add_argument("--runtime-apk", type=Path, required=True, help="runtime APK from the corresponding release")
    parser.add_argument("--out", type=Path, required=True, help="path for the personal ZIP")
    parser.add_argument("--host", action="store_true", help="include the optional GameServer module")
    parser.add_argument("--jobs", type=int, default=min(8, os.cpu_count() or 2), help="parallel compiler jobs")
    args = parser.parse_args()
    destination = args.out.resolve()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    if destination.suffix.lower() != ".zip" or destination == args.runtime_apk.resolve():
        parser.error("--out must name a separate .zip file")
    try:
        bin_dir = ndk_bin(args.ndk.resolve())
        nm = tool(bin_dir, "llvm-nm")
        readelf = tool(bin_dir, "llvm-readelf")
        assets = args.assets.resolve()
        modules = (CLIENT, SERVER) if args.host else (CLIENT,)
        for module in modules:
            if RECIPE.check(select_recipe(module, assets), assets, None):
                raise ValueError("The original files do not match a supported release")

        destination.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(args.runtime_apk) as apk, tempfile.TemporaryDirectory(
                prefix="sacred-modules-", dir=destination.parent) as temp:
            work = Path(temp)
            bootstraps = []
            for module in modules:
                directory = work / module.name
                directory.mkdir()
                bootstraps.append(extract_bootstrap(apk, module, directory, nm, readelf))

            libraries = [build_module(module, assets, bootstrap, bin_dir, args.jobs)
                         for module, bootstrap in zip(modules, bootstraps)]
            package = work / "modules.zip"
            with zipfile.ZipFile(package, "w", zipfile.ZIP_DEFLATED, compresslevel=1) as archive:
                for library in libraries:
                    archive.write(library, library.name)
            package.replace(destination)
    except (OSError, ValueError, KeyError, zipfile.BadZipFile, subprocess.CalledProcessError) as error:
        print(f"Module build failed: {error}", file=sys.stderr)
        return 1
    print(f"Private module ZIP: {destination}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
