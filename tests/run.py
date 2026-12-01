"""Runs the offline Lua tests under Lua 5.1 via lupa (pip install lupa).

    python tests/run.py

Equivalent to `lua tests/sorting_spec.lua` when a Lua binary is installed.
"""
import os
import sys

from lupa.lua51 import LuaRuntime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPECS = ["tests/sorting_spec.lua", "tests/roles_spec.lua", "tests/load_spec.lua",
         # load_spec again with a too-old / missing NyteCore (clean disable)
         ("tests/load_spec.lua", "old"), ("tests/load_spec.lua", "missing"),
         # an old (0.18) saved file moving onto NyteCore's NewDB
         ("tests/load_spec.lua", "migrate"),
         # NyteCore before 0.8.0 (build 7): the fallback paths
         ("tests/load_spec.lua", "build7")]


def main():
    if not os.path.exists(os.path.join(ROOT, "Libs", "NyteCore", "embed.xml")):
        print("Libs/NyteCore is missing: link it first, e.g. in PowerShell from the repo root:\n"
              "  New-Item -ItemType Junction -Path Libs\\NyteCore -Target ..\\NyteCore")
        sys.exit(1)
    failed = 0
    for spec in SPECS:
        core = None
        if isinstance(spec, tuple):
            spec, core = spec
        path = os.path.join(ROOT, spec)
        if not os.path.exists(path):
            continue
        lua = LuaRuntime(unpack_returned_tuples=True)
        # Give the spec a Lua-style arg[0] so it can find the repo root.
        lua.execute("arg = { [0] = ... }", path.replace("\\", "/"))
        lua.execute("os.exit = nil")
        if core:
            lua.execute("NF_TEST_CORE = ...", core)
        try:
            result = lua.execute(f"return dofile([[{path}]])")
        except Exception as e:  # spec raised
            print(f"{spec}: ERROR {e}")
            failed += 1
            continue
        if result:
            failed += int(result)
    # the translation template must list every L["..."] key in the code
    import subprocess
    if subprocess.call([sys.executable, os.path.join(ROOT, "tools", "locale_keys.py"), "--check"]) != 0:
        failed += 1
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
