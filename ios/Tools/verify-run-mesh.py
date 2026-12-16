#!/usr/bin/env python3
"""Check the iOS live hero rig with swiftc, including on Linux without an iOS SDK.

    python3 ios/Tools/verify-run-mesh.py
    python3 ios/Tools/verify-run-mesh.py --sweep
    python3 ios/Tools/verify-run-mesh.py --export /tmp/hero-poses

The optional export contains idle geometry and a projected view with y-up
points, CSS color ramps, face draw order and occlusion masks. No rasterization
is done. All builds are temporary. To reuse an existing build of this revision, pass
--core-dir containing matching IskraCore.swiftmodule and IskraCore.o files.
"""

import argparse
from pathlib import Path
import subprocess
import tempfile

TOOLS = Path(__file__).resolve().parent
IOS = TOOLS.parent
APP = IOS / "IskraIOS"


def section(source, first, after):
    """Fail loudly if presentation changes invalidate an extraction boundary."""
    start = source.index(first)
    return source[start:source.index(after, start)]


def portable_renderer():
    mesh = (APP / "LiveHeroMeshPresentation.swift").read_text()
    battle = (APP / "BattleArmoryPresentation.swift").read_text()
    spider = (APP / "SpiderChassisArt.swift").read_text()
    assembly = (APP / "AssemblyArt.swift").read_text()
    # Keep production decoding, composition, mesh validation, pose sampling and
    # projection together. Only SpriteKit resource and drawing code is omitted.
    return "\n".join([
        "import Foundation\nimport IskraCore",
        (TOOLS / "VerifyRunMesh" / "Graphics.swift").read_text(),
        spider[spider.index("struct ArticulatedLinkBasis {"):],
        section(assembly, "enum HeroAttachmentMotion {", "@MainActor"),
        section((APP / "ArmoryRigModel.swift").read_text(),
                "struct WorkshopModuleSample:", "struct WorkshopAssemblyProjection:"),
        "enum BattleArmoryPresentation {",
        section(battle, "    static func requiredLiveSockets(", "    @discardableResult"),
        "}",
        section(mesh, "struct LiveMeshPieceAnimation {", "@MainActor"),
        "enum LiveHeroMeshPresentation {",
        section(mesh, "    enum AssetFamily:", "    private let sprite ="),
        section(mesh, "    typealias Point3 =", "    @MainActor enum MeshCatalog"),
        "    enum MeshCatalog {",
        section(mesh, "        struct Asset: Decodable", "        private static var fittedMeshes"),
        "    }",
        section(mesh, "    final class Mesh:", "        func wreckFragments(limit:"),
        section(mesh, "        struct Occlusion {", "        private func exclude("),
        "    }\n}",
        mesh[mesh.index("private extension LiveHeroMeshPresentation.Geometry {"):],
    ])


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--core-dir", type=Path, help="directory with prebuilt IskraCore.o and IskraCore.swiftmodule")
    parser.add_argument("--assets", type=Path, default=APP / "Assets.xcassets", help="asset catalog to check")
    parser.add_argument("--export", type=Path, help="write one projected three-quarter view per case as JSON")
    parser.add_argument("--workshop-only", action="store_true", help="limit checks to workshop presets and swaps")
    parser.add_argument("--sweep", action="store_true", help="also check catalog mounts, chassis ranks and form families")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="verify-run-mesh-") as folder:
        tmp = Path(folder)
        source = tmp / "main.swift"
        sources = [portable_renderer()]
        for name in ("Check.swift", "Sweep.swift", "Validation.swift", "Export.swift"):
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
        subprocess.run(["swiftc", "-I", core, core / "IskraCore.o", APP / "LiveMixedHeroFit.swift",
                        source, "-o", executable], check=True)
        if args.export:
            args.export.mkdir(parents=True, exist_ok=True)
        command = [executable, args.assets, args.export or ""]
        if args.workshop_only:
            command.append("--workshop-only")
        if args.sweep:
            command.append("--sweep")
        subprocess.run(command, check=True)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.returncode)
