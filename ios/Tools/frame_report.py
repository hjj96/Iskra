#!/usr/bin/env python3
"""Summarize IskraFrame updates and IskraPresent display intervals independently."""
import argparse
from collections import defaultdict
from dataclasses import dataclass
import math
from pathlib import Path
import re
import sys


@dataclass(frozen=True)
class Window:
    phase: str
    count: int
    mean: float
    maximum: float
    late: int
    slow: int
    stalled: int
    enemies: int
    shots: int
    thermal: str


def windows(lines, source="IskraFrame"):
    for line_no, line in enumerate(lines, start=1):
        marker = re.search(r"\b" + re.escape(source) + r" ([\w-]+)\s+n=", line)
        if not marker:
            continue
        fields = dict(re.findall(r"(\w+)=([^\s,;]+)", line[marker.start():]))
        try:
            n, late, mid, slow, stalled, foes, shots = (
                int(fields[key]) for key in ("n", "overBudget", "over25", "over33", "over50",
                                              "worstEnemies", "worstShots"))
            mean, p95, maximum = (float(fields[key]) for key in ("avg", "p95", "max"))
            thermal = fields["thermal"]
            if not (n > 0 and n >= late >= mid >= slow >= stalled >= 0 and min(foes, shots) >= 0
                    and all(math.isfinite(v) and 0 <= v <= maximum for v in (mean, p95, maximum))
                    and thermal in {"nominal", "fair", "serious", "critical", "unknown"}):
                raise ValueError
        except (KeyError, ValueError):
            raise ValueError(f"Строка {line_no} содержит неполную или неверную запись {source}") from None
        yield Window(marker[1], n, mean, maximum, late, slow, stalled, foes, shots, thermal)


def summary(samples, source="IskraFrame"):
    groups = defaultdict(list)
    for window in samples:
        groups[window.phase].append(window)
    if not groups:
        raise ValueError("Нет записей IskraFrame. Включите аргумент запуска -IskraFrameReport.")
    rows = ["Сцена\tИнтервалы\t≤16,7 мс\tСреднее, мс\tМакс., мс\t>33 мс\t>50 мс\tВраги*\tСнаряды*\tНагрев*"]
    groups["Всего"] = [s for group in groups.values() for s in group]
    for phase, group in groups.items():
        worst = max(group, key=lambda x: x.maximum)
        total = sum(s.count for s in group)
        within = total - sum(s.late for s in group)
        mean = sum(s.mean * s.count for s in group) / total
        slow = sum(s.slow for s in group)
        stalled = sum(s.stalled for s in group)
        rows.append(f"{phase}\t{total}\t{100 * within / total:.2f}%\t{mean:.2f}\t{worst.maximum:.2f}"
                    f"\t{slow}\t{stalled}\t{worst.enemies}\t{worst.shots}\t{worst.thermal}")
    rows.append("* Враги и снаряды в самом длинном кадре. Нагрев измеряется в конце его окна.")
    if source == "IskraPresent":
        rows.append("Интервалы между показанными кадрами по отметкам Metal presentedTime.")
    else:
        rows.append("Интервалы между вызовами обновления игровой сцены.")
    hot = sum(s.thermal in {"serious", "critical"} for s in groups["Всего"])
    if hot:
        rows.append(f"Число окон с сильным нагревом — {hot}.")
    return "\n".join(rows)


def report(lines):
    collected = [line for line in lines if "IskraPresent " in line or "IskraFrame " in line]
    sections = []
    for source, title in (("IskraPresent", "Показ на экране"), ("IskraFrame", "Обновление игры")):
        samples = list(windows(collected, source))
        if samples:
            sections.append(title + "\n" + summary(samples, source))
    if not sections:
        raise ValueError("Нет записей. Включите аргумент запуска -IskraFrameReport.")
    if not any(s.startswith("Показ на экране") for s in sections):
        sections.append("Нет отметок показа Metal. Плавность вывода на экран не измерена.")
    return "\n\n".join(sections)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", nargs="?", type=Path, help="Один лог Xcode или стандартный ввод")
    options = parser.parse_args()
    try:
        if options.log:
            with options.log.open(encoding="utf-8-sig", errors="replace") as source:
                print(report(source))
        else:
            print(report(sys.stdin))
    except (OSError, ValueError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
