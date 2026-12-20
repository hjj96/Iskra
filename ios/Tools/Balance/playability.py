#!/usr/bin/env python3
"""Compare matched quick sorties, never aggregate different start sets."""
import argparse
from collections import Counter
import json
from pathlib import Path
from statistics import median

STRATEGIES = {
    "stock": "Приоритет оружия", "first": "Первая карточка", "hint": "Подсказки формы",
    "brake": "Подсказки и остановка", "pair": "Пара и оружие",
    "pair-hint": "Пара и подсказки", "guided": "Смена цели",
    "pair-guided": "Пара и смена цели", "form-first": "Форма, затем орудие",
    "pair-form": "Пара, форма, орудие",
}


def stage(rows, field):
    return [r[field] for r in rows if field in r and r[field] < r["endedAt"]]


def middle(values):
    return round(median(values), 1) if values else None


def load(directory, name):
    data = json.loads((directory / (name + ".json")).read_text(encoding="utf-8"))
    if data["map"] != "rust" or data["secondsPerDecision"] != 0.1:
        raise ValueError(f"{name}: wrong map or step")
    rows = {}
    for r in data["runs"]:
        key = (r["prototype"], r["seed"], r["startingWeapon"])
        if key in rows:
            raise ValueError(f"{name}: duplicate start {key}")
        if (r["strategy"] != name or r["mode"] != "quick" or r["pacing"] != "release"
                or r["goalProfile"] != ("starter" if name in {"guided", "pair-guided", "form-first", "pair-form"} else "none")):
            raise ValueError(f"{name}: wrong configuration for {key}")
        timed_out = r["outcome"] == "withdrawn" and abs(r["endedAt"] - 420) < 0.001
        if r["outcome"] not in {"defeat", "clear"} and not timed_out:
            raise ValueError(f"{name}: incomplete start {key}: {r['outcome']}")
        rows[key] = r
    if not rows:
        raise ValueError(f"{name}: empty series")
    return rows


def metrics(series):
    rows = list(series.values())
    counts = Counter(r["firstActiveRecipe"] for r in rows if r.get("firstFamilyAt", r["endedAt"]) < r["endedAt"])
    moves = Counter(r["firstMove"] for r in rows if r.get("firstMoveAt", r["endedAt"]) < r["endedAt"])
    result = {
        "runs": len(rows),
        "wins": sum(r["outcome"] == "clear" for r in rows),
        "defeats": sum(r["outcome"] == "defeat" for r in rows),
        "expired": sum(r["outcome"] == "withdrawn" for r in rows),
        "medians": {
            "battle": middle([r["endedAt"] for r in rows]),
            "choices": middle([len(r["choiceTimes"]) for r in rows]),
            "assemblies": middle([r["assemblies"] for r in rows]),
            "nominalAssemblySeconds": middle([r["assemblySeconds"] for r in rows]),
            "firstBossArrival": middle([r["bosses"][0]["arrivedAt"] for r in rows if r["bosses"]]),
            "firstBossDefeat": middle([r["bosses"][0]["defeatedAt"] for r in rows
                                       if r["bosses"] and "defeatedAt" in r["bosses"][0]]),
        },
        "copyOnFirstScreen": sum(r.get("starterOfferedAt") == r.get("firstOfferAt")
                                 and "starterOfferedAt" in r for r in rows),
        "families": dict(sorted(counts.items())),
        "firstSignals": dict(sorted(moves.items())),
    }
    for name in ("firstOfferAt", "firstCoreAt", "firstBranchAt", "firstPairAt", "firstFormHintAt",
                 "firstFamilyAt", "firstMoveAt", "firstReleaseAttemptAt", "firstTurnDashAt",
                 "firstStarterEvolutionAt", "firstFamilyAndStarterAt"):
        values = stage(rows, name)
        result[name] = len(values)
        result["medians"][name] = middle(values)
    for name in ("firstFamilyAt", "firstFamilyAndStarterAt"):
        left = [r["endedAt"] - r[name] for r in rows if name in r and r[name] < r["endedAt"]]
        result[name + "MinuteLeft"] = sum(x >= 60 for x in left)
        result["medians"][name + "Remaining"] = middle(left)
    result["familyBy60"] = sum(x <= 60 for x in stage(rows, "firstFamilyAt"))
    return result


def compare(directory):
    reference, result = set(), {}
    for name in STRATEGIES:
        series = load(directory, name)
        if reference and reference != series.keys():
            raise ValueError(f"{name}: starts do not match stock")
        reference = set(series)
        result[name] = metrics(series)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    result = compare(args.directory)
    if args.json:
        print(json.dumps(result, indent=2, ensure_ascii=False))
        return
    print("| Выбор | Вылазок | Победы | Пара | Форма | Приём* | Эволюция орудия | Обе ≥ 60 с |")
    print("|---|---:|---:|---:|---:|---:|---:|---:|")
    for mode, r in result.items():
        fields = ("runs", "wins", "firstPairAt", "firstFamilyAt", "firstMoveAt",
                  "firstStarterEvolutionAt", "firstFamilyAndStarterAtMinuteLeft")
        print("|", STRATEGIES[mode], "|", " | ".join(str(r[k]) for k in fields), "|")
    print("\n* Первое срабатывание. У «Перехватчика» учитывается открытие второго рывка.")
    print("Последний столбец учитывает первое сочетание формы с эволюцией стартового орудия,")
    print("если в этот момент оставалась как минимум минута боя.")


if __name__ == "__main__":
    main()
