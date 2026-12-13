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
        modes[label].append(run)

    for mode, runs in modes.items():
        print(f"## {mode} · {len(runs)} runs")
        print()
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
        goal_count = sum("goalReachedAt" in run for run in runs)
        pre_boss_goals = sum(
            run.get("goalReachedAt", float("inf")) < run["bosses"][0]["arrivedAt"]
            for run in runs if run["bosses"]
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
        print(f"- {goal_count}/{len(runs)} build goals completed. "
              f"{pre_boss_goals} completed before the first boss arrived.")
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
