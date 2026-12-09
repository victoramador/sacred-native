import concurrent.futures
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/release"))
from build_android_user_modules import CLIENT, SERVER, DEFINES, FLAGS, INCLUDES, generate, select_recipe


def compiler_workers():
    cores = os.cpu_count() or 2
    if hasattr(os, "sched_getaffinity"):
        try:
            cores = len(os.sched_getaffinity(0))
        except OSError:
            pass
    try:
        available = next(int(line.split()[1]) for line in Path("/proc/meminfo").read_text().splitlines()
                         if line.startswith("MemAvailable:"))
    except (OSError, StopIteration, ValueError):
        return max(1, min(cores, 4))
    # Leave about 1.5 GiB for Android, the launcher and the linker. Clang shards vary in size.
    memory_slots = (available - 1_500_000) // 768_000
    return max(1, min(cores, memory_slots, 6))


def build(module, game, runtime, work, sysroot, resource, clang, linker, compiler_libs, jobs):
    recipe = select_recipe(module, game)
    print("Preparing", module.filename, flush=True)
    env = os.environ.copy()
    env["LD_LIBRARY_PATH"] = str(compiler_libs)
    with tempfile.TemporaryDirectory(prefix="sacred-", dir=work) as temporary:
        stage = Path(temporary)
        sources = generate(module, recipe, game, stage / "generated")
        print(f"0/{len(sources)}", flush=True)
        cc = [str(clang), "--target=aarch64-linux-android26", f"--sysroot={sysroot}", f"-resource-dir={resource}"]
        flags = [*FLAGS, *DEFINES, "-mno-outline", *(f"-I{ROOT / include}" for include in INCLUDES)]

        def compile_one(item):
            i, source = item
            output = stage / f"part-{i}.o"
            subprocess.run([*cc, *flags, "-c", source, "-o", output], env=env, check=True)
            return output

        pool = concurrent.futures.ThreadPoolExecutor(max_workers=jobs)
        with pool:
            objects = []
            pending = [pool.submit(compile_one, entry) for entry in enumerate(sources)]
            for item in concurrent.futures.as_completed(pending):
                objects.append(item.result())
                if len(objects) == len(sources) or len(objects) % 100 == 0:
                    print(f"{len(objects)}/{len(sources)}", flush=True)
        response = stage / "objects.rsp"
        response.write_text("\n".join(obj.name for obj in sorted(objects, key=lambda p: int(p.stem[5:]))),
                            encoding="ascii")
        binary = stage / module.filename
        subprocess.run([*cc, f"--ld-path={linker}", "-shared", "-Wl,--no-undefined",
                        "-Wl,--allow-shlib-undefined", "-Wl,-z,max-page-size=16384",
                        f"-Wl,-soname,{module.filename}", "-o", binary.name, "@objects.rsp",
                        str(runtime / module.bootstrap), "-lm"], cwd=stage, env=env, check=True)
        binary.chmod(0o444)
        binary.replace(work / module.filename)

if __name__ == "__main__":
    game, runtime, work, sysroot, resource, clang, linker, libs = map(Path, sys.argv[1:9])
    work.mkdir(parents=True, exist_ok=True)
    module = SERVER if len(sys.argv) > 9 and sys.argv[9] == "server" else CLIENT
    build(module, game, runtime, work, sysroot, resource, clang, linker, libs, compiler_workers())
