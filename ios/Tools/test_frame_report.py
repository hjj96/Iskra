import unittest

from frame_report import report, summary, windows


def log(n=20, late=1, slow=1, mean=17.92, peak=42, name="wave-0", actors=12, heat="fair"):
    return (f"2026-10-10 14:15:18.221 Iskra[888:aa] IskraFrame {name} n={n} avg={mean} p95=16.67 max={peak} ms"
            f" overBudget={late} over25={slow} over33={slow} over50=0 peakEnemies=28 peakShots=4"
            f" worstEnemies={actors} worstShots=3 thermal={heat}\n")


class ReportTests(unittest.TestCase):
    def test_counts_intervals_and_keeps_context_of_longest(self):
        result = summary(windows(["ignore", log(actors=21, heat="serious"),
                                  log(n=80, mean=16.67, peak=16.67, late=0, slow=0)]))
        self.assertIn("wave-0\t100\t99.00%\t16.92\t42.00\t1\t0\t21\t3\tserious", result)
        self.assertIn("сильным нагревом — 1", result)

    def test_actual_presentations_and_updates_do_not_share_counts(self):
        shown = log(n=15, mean=19.75).replace("IskraFrame", "IskraPresent")
        text = report([log(n=42), shown])
        self.assertIn("Показ на экране", text)
        self.assertIn("Всего\t15\t93.33%\t19.75", text)
        self.assertIn("Всего\t42\t97.62%\t17.92", text)
        self.assertNotIn("Всего\t57", text)
        self.assertNotIn("не измерена", text)
        self.assertIn("не измерена", report([log()]))
        self.assertIn("Показ на экране", report([shown]))
        with self.assertRaises(ValueError):
            report([log(), shown.replace("over33=1", "")])

    def test_retains_stages(self):
        result = summary(windows([log(), log(name="boss-hive"), log(name="wreck")]))
        self.assertIn("boss-hive\t20", result)
        self.assertIn("wreck\t20", result)
        self.assertIn("Всего\t60\t95.00%", result)

    def test_invalid_or_missing_windows_cannot_report_success(self):
        for line in ["", log(n=0), log(late=0), log(peak="nan"), log(slow=3),
                     log(heat="bad"), log().replace("over33=1", "")]:
            with self.subTest(line=line), self.assertRaises(ValueError):
                summary(windows([line]))
