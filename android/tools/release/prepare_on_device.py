import concurrent.futures
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/release"))
from build_android_user_modules import CLIENT, SERVER, DEFINES, FLAGS, INCLUDES, RECIPE, generate, select_recipe

def build(module, game, runtime, work, sysroot, resource, clang, linker, compiler_libs, jobs):
    recipe = select_recipe(module, game)
    if RECIPE.check(recipe, game, None):
        raise SystemExit("Game files incompatible with the local translation recipe")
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
            for item in pool.map(compile_one, enumerate(sources)):
                objects.append(item)
                if len(objects) == len(sources) or len(objects) % 100 == 0:
                    print(f"{len(objects)}/{len(sources)}", flush=True)
        response = stage / "objects.rsp"
        response.write_text("\n".join(obj.name for obj in objects), encoding="ascii")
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
    build(module, game, runtime, work, sysroot, resource, clang, linker, libs, 4)
