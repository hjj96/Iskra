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
        section((APP / "BattleScene.swift").read_text(), "enum BattleAssemblyLayers {", "@MainActor"),
        spider[spider.index("struct ArticulatedLinkBasis {"):],
        section(assembly, "enum HeroAttachmentMotion {", "@MainActor"),
        section((APP / "ArmoryRigModel.swift").read_text(),
                "struct WorkshopModuleSample:", "struct WorkshopAssemblyProjection:"),
        section((APP / "ArmoryRigModel.swift").read_text(),
                "struct HangarStagePose: Equatable {", "@MainActor"),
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
        section(mesh, "        private var colors: PaintColors", "        private func exclude("),
        section(mesh, "        func paintFacets(", "        func draw(in context:"),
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
        subprocess.run(["swiftc", "-I", core, core / "IskraCore.o", APP / ("WorldMachine.swift" if args.world else "LiveMixedHeroFit.swift"),
                        source, "-o", executable], check=True)
        if args.export:
            args.export.mkdir(parents=True, exist_ok=True)
        command = [executable, args.assets, args.export or ""]
        if args.starters:
            command.append("--starters")
        if args.showcase:
            command.append("--showcase")
        if args.installation:
            command.append("--installation")
        if args.style:
            command.append("--style")
        if args.movie:
            command.append("--movie")
        if args.reactor:
            command.append("--reactor")
        if args.mechanisms:
            command.append("--mechanisms")
        if args.collection:
            command.append("--collection")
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
