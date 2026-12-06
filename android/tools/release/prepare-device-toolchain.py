"""Build the Android first-run preparer from pinned, public toolchain archives."""
from __future__ import annotations

import argparse
import hashlib
from io import BytesIO
import json
from pathlib import Path, PurePosixPath
import shutil
import subprocess
import tarfile
import tempfile
import urllib.request
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = Path(__file__).with_name("device-toolchain.json")
BINARIES = {
    "clang": {"clang-21": "libsetup_clang.so", "libclang-cpp.so": "libclang-cpp.so"},
    "lld": {"lld": "libsetup_lld.so"},
    "libllvm": {"libLLVM.so": "libLLVM.so"},
    "libc++": {"libc++_shared.so": "libc++_shared.so"},
    "libffi": {"libffi.so": "libffi.so"},
    "libiconv": {"libiconv.so": "libiconv.so"},
    "libxml2": {"libxml2.so.16.1.4": "libxml2.so.16"},
    "zlib": {"libz.so.1.4": "libz.so.1"},
    "zstd": {"libzstd.so.1.6.0": "libzstd.so.1"},
}
SOURCES = {
    "data/recipe.json.gz", "data/android-scred1-recipe.json.gz", "data/android-server-recipe.json.gz",
    "data/entry-targets.json", "data/entry-cpuid.json",
    "tools/release/build_android_user_modules.py", "tools/release/prepare_on_device.py",
    "tools/launcher/build_game.py", "tools/lift/generate.py", "tools/lift/promote.py",
    "tools/lift/recipe.py", "tools/lift/resolution.py", "tools/lift/resolution_sites.json", "tools/lift/x87_fast.py",
    "runtime/granny/native.c", "runtime/sacred/native.c", "runtime/modules/game_module.h",
    "runtime/modules/resolution_table.h", "third_party/recomp-kit/tools/game_config.py",
}
TERMUX_LICENSES = {"NCSA.txt", "LGPL-2.1.txt", "GPL-2.0.txt", "GPL-3.0.txt"}
PYTHON_LIBRARIES = {
    "libcrypto_python.so", "libcrypto.so", "libpython3.14.so", "libpython3.so",
    "libsqlite3_python.so", "libsqlite3.so", "libssl_python.so", "libssl.so",
}


def acquire(cache: Path, entry: dict) -> Path:
    path = cache / entry["file"]
    if not path.is_file():
        with tempfile.NamedTemporaryFile(dir=cache, delete=False) as pending:
            temporary = Path(pending.name)
            try:
                with urllib.request.urlopen(entry["url"], timeout=45) as source:
                    shutil.copyfileobj(source, pending)
            except Exception:
                pending.close()
                temporary.unlink(missing_ok=True)
                raise
        if not valid_hash(temporary, entry["sha256"]):
            temporary.unlink(missing_ok=True)
            raise ValueError(f"Unexpected download for {path.name}")
        temporary.replace(path)
    if not valid_hash(path, entry["sha256"]):
        raise ValueError(f"SHA-256 mismatch: {path.name}")
    return path


def valid_hash(path: Path, expected: str) -> bool:
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest() == expected


def payload(path: Path) -> BytesIO:
    data = path.read_bytes()
    if not data.startswith(b"!<arch>\n"):
        raise ValueError(f"Invalid Debian archive: {path.name}")
    offset = 8
    while offset + 60 <= len(data):
        header = data[offset:offset + 60]
        size = int(header[48:58].decode("ascii"))
        start = offset + 60
        if header[:16].decode("ascii").strip().rstrip("/") == "data.tar.xz":
            return BytesIO(data[start:start + size])
        offset = start + size + size % 2
    raise ValueError(f"No data.tar.xz in {path.name}")


def compiler_files(archive: ZipFile, files: dict[str, Path], out: Path) -> None:
    for package, selection in BINARIES.items():
        found = set()
        with tarfile.open(fileobj=payload(files[package]), mode="r:xz") as source:
            for member in source:
                name = PurePosixPath(member.name)
                if not member.isfile():
                    continue
                target = selection.get(name.name)
                if target and name.parent.name in {"bin", "lib"}:
                    data = source.extractfile(member).read()
                    if target.startswith("libsetup_"):
                        (out / target).write_bytes(data)
                    else:
                        archive.writestr(f"compiler/{target}", data)
                    found.add(name.name)
                elif f"/share/doc/{package}/" in member.name:
                    archive.writestr(f"licenses/{package}/{name.name}", source.extractfile(member).read())
        if found != set(selection):
            raise ValueError(f"Missing files in {files[package].name}: {set(selection) - found}")


def common_licenses(archive: ZipFile, path: Path) -> None:
    found = set()
    with tarfile.open(fileobj=payload(path), mode="r:xz") as source:
        for member in source:
            name = PurePosixPath(member.name)
            if member.isfile() and name.parent.name == "LICENSES" and name.name in TERMUX_LICENSES:
                archive.writestr(f"licenses/Termux/{name.name}", source.extractfile(member).read())
                found.add(name.name)
    if found != TERMUX_LICENSES:
        raise ValueError(f"Missing Termux licenses: {TERMUX_LICENSES - found}")


def python_files(archive: ZipFile, source: Path, stage: Path) -> Path:
    includes = stage / "include"
    libraries = stage / "lib"
    includes.mkdir()
    libraries.mkdir()
    stdlib = PurePosixPath("prefix/lib/python3.14")
    with tarfile.open(source, "r:gz") as payload, ZipFile(stage / "python314.zip", "w", ZIP_DEFLATED) as standard:
        for member in payload:
            name = PurePosixPath(member.name)
            if not member.isfile():
                continue
            if name.parent == PurePosixPath("prefix/include/python3.14") and name.suffix == ".h":
                (includes / name.name).write_bytes(payload.extractfile(member).read())
            elif name.parent == PurePosixPath("prefix/include/python3.14/cpython") and name.suffix == ".h":
                (includes / "cpython").mkdir(exist_ok=True)
                (includes / "cpython" / name.name).write_bytes(payload.extractfile(member).read())
            elif name.parent == PurePosixPath("prefix/lib") and name.name in PYTHON_LIBRARIES:
                data = payload.extractfile(member).read()
                archive.writestr(f"python/lib/{name.name}", data)
                if name.name == "libpython3.14.so":
                    (libraries / name.name).write_bytes(data)
            elif name.is_relative_to(stdlib):
                relative = name.relative_to(stdlib)
                if relative == PurePosixPath("LICENSE.txt"):
                    archive.writestr("licenses/CPython.txt", payload.extractfile(member).read())
                elif relative.parts[0] == "lib-dynload" and relative.suffix == ".so":
                    archive.writestr(f"python/lib/python3.14/{relative}", payload.extractfile(member).read())
                elif relative.suffix == ".py" and not {"test", "tests"}.intersection(relative.parts):
                    standard.writestr(relative.as_posix(), payload.extractfile(member).read())
    archive.write(stage / "python314.zip", "python/lib/python314.zip")
    return includes


def runtime_inputs(archive: ZipFile, ndk: Path, toolchain: Path) -> None:
    files = set(SOURCES)
    for folder, pattern in (("third_party/recomp-kit/tools/recomp", "*.py"),
                            ("third_party/recomp-kit/runtime", "*.h"), ("runtime/cpu", "*.h")):
        files.update(p.relative_to(ROOT).as_posix() for p in (ROOT / folder).glob(pattern))
    for name in sorted(files):
        archive.write(ROOT / name, f"sources/{name}")
    resources = toolchain / "lib/clang/21"
    for folder, name in ((toolchain / "sysroot/usr/include", "sysroot/usr/include"),
                         (toolchain / "sysroot/usr/lib/aarch64-linux-android/26", "sysroot/usr/lib/aarch64-linux-android/26"),
                         (resources / "include", "resource/include")):
        if not folder.is_dir():
            raise ValueError(f"Missing Android NDK r30 inputs: {folder}")
        for path in sorted(folder.rglob("*")):
            if path.is_file():
                archive.write(path, f"{name}/{path.relative_to(folder).as_posix()}")
    for directory, name, pattern in (
        (toolchain / "sysroot/usr/lib/aarch64-linux-android", "sysroot/usr/lib/aarch64-linux-android", "*.a"),
        (resources / "lib/linux", "resource/lib/linux", "libclang_rt.builtins-aarch64-android.a"),
    ):
        for path in sorted(directory.glob(pattern)):
            archive.write(path, f"{name}/{path.name}")
    archive.write(resources / "lib/linux/aarch64/libunwind.a", "resource/lib/linux/aarch64/libunwind.a")
    for name in ("NOTICE", "NOTICE.toolchain"):
        archive.write(ndk / name, f"licenses/Android-NDK-{name}.txt")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ndk", required=True, type=Path)
    parser.add_argument("--cache", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    args.out.mkdir(parents=True, exist_ok=True)
    toolchain = args.ndk / "toolchains/llvm/prebuilt/windows-x86_64"
    files = {name: acquire(args.cache, entry) for name, entry in json.loads(MANIFEST.read_text()).items()}
    with tempfile.TemporaryDirectory(dir=args.out) as temp:
        stage = Path(temp)
        with ZipFile(stage / "android-preparer.zip", "w", ZIP_DEFLATED, compresslevel=2) as archive:
            compiler_files(archive, files, stage)
            common_licenses(archive, files["termux-licenses"])
            includes = python_files(archive, files["python"], stage)
            runtime_inputs(archive, args.ndk, toolchain)
        subprocess.run([toolchain / "bin/clang.exe", "--target=aarch64-linux-android26",
                        f"-I{includes}", Path(__file__).with_name("device-python.c"),
                        f"-L{stage / 'lib'}", "-lpython3.14", "-Wl,-z,max-page-size=16384",
                        "-o", stage / "libsetup_python.so"], check=True)
        for name in ("android-preparer.zip", "libsetup_python.so", "libsetup_clang.so", "libsetup_lld.so"):
            (stage / name).replace(args.out / name)


if __name__ == "__main__":
    main()
