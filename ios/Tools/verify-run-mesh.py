#!/usr/bin/env python3
"""Check the iOS live hero rig with swiftc, including on Linux without an iOS SDK.

    python3 ios/Tools/verify-run-mesh.py
    python3 ios/Tools/verify-run-mesh.py --sweep
    python3 ios/Tools/verify-run-mesh.py --export /tmp/hero-poses

The optional export contains idle geometry and a projected view with y-up
points, CSS color ramps and the spatial buffers shared by the GPU. No rasterization
is done. All builds are temporary. To reuse an existing build of this revision, pass
--core-dir containing matching IskraCore.swiftmodule and IskraCore.o files.
"""

import argparse
import os
from pathlib import Path
import subprocess
import tempfile

TOOLS = Path(__file__).resolve().parent
IOS = TOOLS.parent
APP = IOS / "IskraIOS"


def portable_renderer():
    # Keep the actual pose, material and vertex code intact. The verifier
    # includes private types in its compilation unit for inspection only.
    def source(name):
        return (APP / (name + ".swift")).read_text()

    return "\n".join([
        source("BattleWorldPresentation").split("final class SpatialArena", 1)[0].rstrip().removesuffix("@MainActor"),
        source("SpatialWorkbench").split("@MainActor", 1)[0],
        source("SpatialCatalog").split("    static func hero(", 1)[0] + "}",
        source("LiveHeroMeshPresentation").replace("private extension LiveHeroMeshPresentation",
                                                    "extension LiveHeroMeshPresentation"),
        (TOOLS / "VerifyRunMesh" / "Graphics.swift").read_text(),
    ])


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--core-dir", type=Path, help="directory with prebuilt IskraCore.o and IskraCore.swiftmodule")
    parser.add_argument("--assets", type=Path, default=APP / "Assets.xcassets", help="asset catalog to check")
    parser.add_argument("--export", type=Path, help="write one projected three-quarter view per case as JSON")
    parser.add_argument("--workshop-only", action="store_true", help="limit checks to workshop presets and swaps")
    parser.add_argument("--sweep", action="store_true", help="also check catalog mounts, chassis ranks and form families")
    parser.add_argument("--movie", action="store_true", help="check the 216 moving projections of a two-cut film")
    parser.add_argument("--collection", action="store_true", help="exercise the live rig of every form and hybrid")
    parser.add_argument("--reactor", action="store_true", help="check the six reactor ranks and all hull families")
    parser.add_argument("--mechanisms", action="store_true", help="check the 6-arm deployment and 3D saw throw")
    parser.add_argument("--starters", action="store_true", help="check the six starter models through one full turn")
    parser.add_argument("--showcase", action="store_true", help="check the six workshop frames, ignition and moving poses")
    parser.add_argument("--installation", action="store_true", help="test folding tools and cinematic camera fit")
    parser.add_argument("--style", action="store_true", help="check the field silhouettes, actors, creases and equipment marks")
    parser.add_argument("--world", action="store_true", help="check the articulated map fixtures and hazard timing")
    args = parser.parse_args()
    if args.world and any(vars(args)[key] for key in ["starters", "showcase", "style", "movie", "reactor",
                                                    "mechanisms", "collection", "installation", "sweep", "workshop_only"]):
        parser.error("--world runs independently of the rig suites")
    with tempfile.TemporaryDirectory(prefix="verify-run-mesh-") as folder:
        tmp = Path(folder)
        source = tmp / "main.swift"
        sources = [(TOOLS / "VerifyRunMesh" / "World.swift").read_text()] if args.world else [portable_renderer()]
        if not args.world:
            for name in ("Check.swift", "Sweep.swift", "Validation.swift", "Export.swift", "Style.swift"):
                sources.append((TOOLS / "VerifyRunMesh" / name).read_text())
        source.write_text("\n".join(sources))
        core = args.core_dir or tmp
        if not args.core_dir:
            subprocess.run([
                "swiftc", "-module-name", "IskraCore", "-parse-as-library", "-whole-module-optimization",
                "-emit-module", "-emit-module-path", core / "IskraCore.swiftmodule",
                "-emit-object", "-o", core / "IskraCore.o", *sorted((IOS / "Sources" / "IskraCore").rglob("*.swift")),
            ], check=True)
        executable = tmp / "verify-run-mesh"
        files = ["WorldMachine"] if args.world else [
            "LiveMixedHeroFit", "SpatialGeometry", "SpatialData", "AssemblyArt", "BattleEffects"
        ]
        run_core = [core / "IskraCore.o"]
        if not run_core[0].is_file() and (core / "libIskraCore.so").is_file():
            run_core = ["-L", core, "-lIskraCore", "-Xlinker", "-rpath", "-Xlinker", core]
        subprocess.run(["swiftc", "-swift-version", "5", "-O", "-whole-module-optimization", "-I", core, *run_core,
                        *(APP / (name + ".swift") for name in files), source, "-o", executable], check=True)
        if args.export:
            args.export.mkdir(parents=True, exist_ok=True)
        # The Swift entry point exits after an individual suite. Run each
        # requested suite with fresh caches, sharing the compiled binary.
        os.environ["ISKRA_ASSETS"] = str(args.assets.resolve())
        command = [executable, args.assets, args.export or ""]
        suites = ("starters", "showcase", "style", "movie", "reactor", "mechanisms", "collection", "installation")
        modes = [["--" + name] for name in suites if getattr(args, name)]
        if args.sweep or args.workshop_only or not modes:
            modes.append((["--workshop-only"] if args.workshop_only else []) + (["--sweep"] if args.sweep else []))
        failures = []
        for flags in modes:
            print("Checking", ", ".join(flags) or ("world" if args.world else "standard fits"), flush=True)
            result = subprocess.run([*command, *flags], check=False)
            if result.returncode:
                failures.append(flags or ["standard"])
        if failures:
            parser.exit(1, f"Failed checks: {failures}\n")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.returncode)
