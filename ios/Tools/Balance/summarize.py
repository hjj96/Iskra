#!/usr/bin/env python3
"""Summarize the Rust Wastes simulations from run.sh as Markdown."""

import argparse
import collections
import json
import statistics


def median(values):
    present = [value for value in values if value is not None]
    return f"{statistics.median(present):g}" if present else "—"


def pressure(run):
    samples = run["samples"]
    return 100 * sum(sample["healthRatio"] <= 0.25 for sample in samples) / max(1, len(samples))


def boss_stat(runs, index, field):
    return median(
        run["bosses"][index].get(field)
        for run in runs
        if len(run["bosses"]) > index
    )


def tables(report):
    modes = collections.defaultdict(list)
    for run in report["runs"]:
        label = " ".join(filter(None, (run["mode"], run.get("pacing"))))
        if "goalProfile" in run:
            label += f" · goals {run['goalProfile']} · strategy {run['strategy']}"
        modes[label].append(run)

    for mode, attempts in modes.items():
        # Older reports used decision-limit for a stuck probe. Neither is a defeat.
        runs, blocked = [], []
        for run in attempts:
            if run["outcome"] in ("blocked", "decision-limit"):
                blocked.append(run)
            else:
                runs.append(run)
        print(f"## {mode} · {len(runs)}/{len(attempts)} runs included")
        print()
        for run in blocked:
            stop = run.get("stop", {})
            message = (f"- **Blocked** {run['prototype']} seed {run['seed']} at {run['endedAt']:.2f}s"
                       f" · {stop.get('reason', run['outcome'])}")
            if stop:
                message += f" · {stop['phase']} · pending drives {', '.join(stop['pendingDrives']) or 'none'}"
                if assembly := stop.get("assembly"):
                    message += (f" · {assembly['kind']} {assembly['index']}/{assembly['count']} "
                                f"at {assembly['elapsed']:.2f}/{assembly['duration']:.2f}s")
                message += f" · {' → '.join(stop['recentCommands'])}"
            print(message)
        if blocked:
            print()
        if not runs:
            continue
        print("| Prototype | Outcomes | L2 s | Branch s | Evolution s | Boss 1 L | Boss 2 L | End L | End s | Low HP % | Peak actors |")
        print("|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
        prototypes = collections.defaultdict(list)
        for run in runs:
            prototypes[run["prototype"]].append(run)
        for prototype, group in prototypes.items():
            outcomes = collections.Counter(run["outcome"] for run in group)
            row = [prototype, ", ".join(f"{name} ×{count}" for name, count in sorted(outcomes.items()))]
            row += [median(run.get(field) for run in group)
                    for field in ("firstUpgradeAt", "firstBranchAt", "firstEvolutionAt")]
            row += [boss_stat(group, index, "levelAtDefeat") for index in (0, 1)]
            row += [median(run[field] for run in group) for field in ("finalLevel", "endedAt")]
            row += [median(map(pressure, group)), median(run["peakEnemies"] for run in group)]
            print("| " + " | ".join(row) + " |")
        print()

        parts = {piece.rsplit(":", 1)[0] for run in runs for piece in run["branches"]}
        weapon_families = {mount.split(":")[0] for run in runs for mount in run["weapons"]}
        weapon_sets = {tuple(mount.split(":")[0] for mount in run["weapons"]) for run in runs}
        first_choices = [run["firstUpgradeAt"] for run in runs if "firstUpgradeAt" in run]
        active = [run for run in runs if run.get("goal")]
        goal_count = sum("goalReachedAt" in run for run in active)
        pre_boss_goals = sum(
            run.get("goalReachedAt", float("inf")) < run["bosses"][0]["arrivedAt"]
            for run in active if run["bosses"]
        )
        editions = collections.Counter()
        early_editions = collections.Counter()
        for run in runs:
            cutoff = run["bosses"][0]["arrivedAt"] if run["bosses"] else run["endedAt"]
            for edition in run["editions"]:
                if edition["installed"]:
                    editions[edition["rarity"]] += 1
                    if edition["elapsed"] < cutoff:
                        early_editions[edition["rarity"]] += 1
        print(f"- {len(weapon_sets)} final weapon lineups using {len(weapon_families)} families and "
              f"{len(parts)} distinct chassis branches.")
        print(f"- First upgrade in {len(first_choices)}/{len(runs)} runs. "
              f"{sum(seconds <= 35 for seconds in first_choices)} within 35 seconds.")
        if active:
            print(f"- {goal_count}/{len(active)} build goals completed. "
                  f"{pre_boss_goals} completed before the first boss arrived.")
        if len(active) < len(runs):
            print(f"- {len(runs) - len(active)} runs without a build goal.")
        evolved = [run for run in runs if "firstEvolutionAt" in run]
        minute = sum(run["endedAt"] - run["firstEvolutionAt"] >= 60 for run in evolved)
        print(f"- {len(evolved)}/{len(runs)} runs reached an evolution. "
              f"{minute}/{len(runs)} had at least 60 seconds left at the first evolution.")
        if "goalProfile" in runs[0]:
            families = sum("firstFamilyAt" in run for run in runs)
            both = sum("firstFamilyAt" in run for run in evolved)
            print(f"- {families}/{len(runs)} runs reached a chassis family. "
                  f"{both}/{len(runs)} reached both a family and an evolution.")
        if all("ordinaryOffers" in run for run in runs):
            ordinary = sum(run["ordinaryOffers"] for run in runs)
            repeated = sum(run["repeatedRankOffers"] for run in runs)
            evolved_starters = sum(
                any(len(parts := item.split(":")) == 3 and parts[0] == run.get("startingWeapon")
                    for item in run["weapons"]) for run in runs
            )
            print(f"- {repeated}/{ordinary} regular choices repeated a rank-up family. "
                  f"{evolved_starters}/{len(runs)} finished with an evolved starting weapon.")
            for key, name in (("firstPairAt", "pair"), ("firstQuartetAt", "quartet")):
                times = [run[key] for run in runs if run.get(key) is not None]
                suffix = f" Median {statistics.median(times):.2f} s." if times else ""
                print(f"- {len(times)}/{len(runs)} reached a starter {name}.{suffix}")
        if runs[0].get("strategy") == "adaptive":
            starter = [run for run in runs if "firstStarterEvolutionAt" in run]
            starter_minute = sum(run["endedAt"] - run["firstStarterEvolutionAt"] >= 60 for run in starter)
            final = sum(run["familyAndStarterAtEnd"] for run in runs)
            playable = sum(run.get("firstFamilyAndStarterAt", float("inf")) < run["endedAt"] for run in runs)
            print(f"- {len(starter)}/{len(runs)} evolved the starter. "
                  f"{starter_minute}/{len(runs)} had at least 60 seconds left with it.")
            print(f"- {final}/{len(runs)} finished with a family and an evolved starter. "
                  f"{playable}/{len(runs)} had game time left with both.")
        for label, counts in (("Installed editions", editions), ("Installed before the first boss", early_editions)):
            detail = ", ".join(f"{name} ×{count}" for name, count in sorted(counts.items())) or "none"
            print(f"- {label} — {detail}.")
        print()

    print("## Edition chance per reward source")
    print()
    print("| Source | Rare | Epic | Legendary |")
    print("|---|---:|---:|---:|")
    for row in report["odds"]:
        print(f"| {row['source']} | {row['rarePercent']:g}% | {row['epicPercent']:g}% | {row['legendaryPercent']:g}% |")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=argparse.FileType())
    tables(json.load(parser.parse_args().report))


if __name__ == "__main__":
    main()
