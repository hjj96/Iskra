import Foundation
import IskraCore
import SwiftUI

/// Extra benchmark readings for a single attempt. The run receipt already shows its time and kills.
struct WorkshopTrialMetricsCard: View {
    let metrics: WorkshopBenchmarkMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Показатели испытания")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            ForEach(WorkshopTrialMetric.axes(for: metrics.scenario).filter { $0 != .time && $0 != .kills }) { axis in
                let reading = axis.read(metrics)
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(axis.label).foregroundStyle(IskraStyle.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(reading?.text ?? "—")
                        .accessibilityLabel(reading?.text ?? "Нет данных")
                }
                .font(.footnote.monospacedDigit())
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workshopTrialMetrics")
    }
}

struct WorkshopTrialComparisonCard: View {
    let scenario: WorkshopPracticeScenario
    let a: BattleResult?
    let b: BattleResult?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let report = WorkshopTrialComparisonReport(scenario: scenario, a: a, b: b)
        VStack(alignment: .leading, spacing: 9) {
            Text("Результаты испытания")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if dynamicTypeSize.isAccessibilitySize {
                stacked(report)
            } else {
                table(report)
            }
            DisclosureGroup("Как считаются показатели") {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Попадания включают периодический урон. Урон и потеря прочности считаются по снятым очкам. Время контроля идёт, пока хотя бы одна цель ограничена в движении или атаке.")
                    if scenario == .boss || scenario.duelBoss != nil {
                        Text("В строке «Окна босса» указано, в скольких из открывшихся окон удалось нанести урон.")
                        if report.compares { Text("Разница долей указана в процентных пунктах.") }
                    }
                }
                .font(.footnote)
                .foregroundStyle(IskraStyle.secondary)
                .padding(.top, 5)
            }
            .font(.footnote.weight(.semibold))
            .tint(IskraStyle.cyan)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("comparisonResults")
    }

    private func table(_ report: WorkshopTrialComparisonReport) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                Text("Показатель").foregroundStyle(IskraStyle.secondary)
                Text("A").foregroundStyle(IskraStyle.cyan)
                Text("B").foregroundStyle(IskraStyle.cyan)
                if report.compares {
                    Text("B − A")
                        .foregroundStyle(IskraStyle.secondary)
                        .accessibilityLabel("Разница B минус A")
                        .accessibilityIdentifier("comparisonDeltaHeading")
                }
            }
            .font(.caption.weight(.bold))
            ForEach(report.rows) { row in
                GridRow(alignment: .top) {
                    Text(row.label).foregroundStyle(IskraStyle.secondary)
                    value(row.a, label: row.label, side: "A", hasResult: report.hasA)
                    value(row.b, label: row.label, side: "B", hasResult: report.hasB)
                    if report.compares {
                        Text(row.delta ?? "—")
                            .foregroundStyle(IskraStyle.secondary)
                            .accessibilityLabel("\(row.label), разница, \(row.delta ?? "недоступна")")
                    }
                }
                .font(.footnote.monospacedDigit())
            }
        }
    }

    private func stacked(_ report: WorkshopTrialComparisonReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(report.rows) { row in
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.label).font(.subheadline.weight(.semibold))
                    Text("A · \(row.a ?? (report.hasA ? "Нет данных" : "Нет результата"))")
                    Text("B · \(row.b ?? (report.hasB ? "Нет данных" : "Нет результата"))")
                    if let delta = row.delta { Text("B − A · \(delta)").foregroundStyle(IskraStyle.secondary) }
                }
                .font(.footnote.monospacedDigit())
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func value(_ text: String?, label: String, side: String, hasResult: Bool) -> some View {
        Text(text ?? "—")
            .accessibilityLabel("\(label), \(side), \(text ?? (hasResult ? "нет данных" : "нет результата"))")
    }
}

struct WorkshopTrialComparisonReport {
    struct Row: Identifiable {
        let id: String
        let label: String
        let a: String?
        let b: String?
        var delta: String? = nil
    }

    let rows: [Row]
    let compares: Bool
    let hasA: Bool
    let hasB: Bool

    init(scenario: WorkshopPracticeScenario, a: BattleResult?, b: BattleResult?) {
        let sideA = Self.matching(a, scenario: scenario)
        let sideB = Self.matching(b, scenario: scenario)
        hasA = sideA != nil
        hasB = sideB != nil
        let showDelta = Self.canCompare(sideA?.workshopBenchmarkMetrics, sideB?.workshopBenchmarkMetrics)
        compares = showDelta
        let outcome = Row(id: "outcome", label: "Исход", a: sideA.map { Self.outcome($0, limit: scenario.duration) },
                          b: sideB.map { Self.outcome($0, limit: scenario.duration) })
        rows = [outcome] + WorkshopTrialMetric.axes(for: scenario).map { axis in
            let first = sideA.flatMap(axis.read), second = sideB.flatMap(axis.read)
            let delta = showDelta ? axis.delta(first, second) : nil
            return Row(id: axis.rawValue, label: axis.label, a: first?.text, b: second?.text, delta: delta)
        }
    }

    private static func matching(_ result: BattleResult?, scenario: WorkshopPracticeScenario) -> BattleResult? {
        guard let result, result.map == scenario.map else { return nil }
        if let metrics = result.workshopBenchmarkMetrics,
           metrics.scenario != scenario || metrics.seed != scenario.seed { return nil }
        return result
    }

    private static func canCompare(_ a: WorkshopBenchmarkMetrics?, _ b: WorkshopBenchmarkMetrics?) -> Bool {
        guard let a, let b else { return false }
        return a.scenario == b.scenario && a.seed == b.seed && a.outcome != .withdrawn && b.outcome != .withdrawn
    }

    private static func outcome(_ result: BattleResult, limit: Double) -> String {
        if let metrics = result.workshopBenchmarkMetrics {
            switch metrics.outcome {
            case .complete: return "Цель выполнена"
            case .timeout: return "Время вышло"
            case .defeat: return "Робот выбыл"
            case .withdrawn: return "Завершено вручную"
            }
        }
        switch result.phase {
        case .victory: return "Цель выполнена"
        case .defeated: return "Робот выбыл"
        case .withdrawn: return result.elapsed + 1e-8 >= limit ? "Время вышло" : "Завершено вручную"
        default: return "В процессе"
        }
    }
}

private enum WorkshopTrialMetric: String, CaseIterable, Identifiable {
    case time, hits, damage, hpLost, controlTime, kills, windows, interceptions

    var id: String { rawValue }

    var label: String {
        switch self {
        case .time: "Время боя"
        case .hits: "Попадания"
        case .damage: "Урон по целям"
        case .hpLost: "Потеря прочности"
        case .controlTime: "Время контроля"
        case .kills: "Уничтожено"
        case .windows: "Окна босса"
        case .interceptions: "Снарядов перехвачено"
        }
    }

    static func axes(for scenario: WorkshopPracticeScenario) -> [Self] {
        allCases.filter { axis in
            switch axis {
            case .windows: scenario == .boss || scenario.duelBoss != nil
            case .interceptions: scenario == .crossfire
            default: true
            }
        }
    }

    struct Reading {
        let text: String
        let value: Double?
    }

    func read(_ result: BattleResult) -> Reading? {
        if let metrics = result.workshopBenchmarkMetrics { return read(metrics) }
        switch self {
        case .time: return quantity(result.elapsed)
        case .kills: return quantity(Double(result.kills))
        default: return nil
        }
    }

    func read(_ metrics: WorkshopBenchmarkMetrics) -> Reading? {
        switch self {
        case .time: return quantity(metrics.seconds)
        case .hits: return quantity(Double(metrics.hits))
        case .damage: return quantity(metrics.damage)
        case .hpLost: return quantity(metrics.hpLost)
        case .controlTime: return quantity(metrics.controlTime)
        case .kills: return quantity(Double(metrics.kills))
        case .windows:
            let rate = metrics.openingsSeen > 0 ? 100 * Double(metrics.openingsUsed) / Double(metrics.openingsSeen) : nil
            return Reading(text: "\(metrics.openingsUsed) из \(metrics.openingsSeen)", value: rate)
        case .interceptions: return metrics.interceptions.map { quantity(Double($0)) }
        }
    }

    func delta(_ a: Reading?, _ b: Reading?) -> String? {
        guard let a = a?.value, let b = b?.value else { return nil }
        let difference = ((b - a) * 10).rounded() / 10
        let sign = difference > 0 ? "+" : difference < 0 ? "−" : ""
        let suffix = self == .windows ? " п.п." : unit
        return sign + format(abs(difference)) + suffix
    }

    private var unit: String { self == .time || self == .controlTime ? " с" : "" }

    private func quantity(_ amount: Double) -> Reading {
        Reading(text: format(amount) + unit, value: amount)
    }

    private func format(_ amount: Double) -> String {
        amount.formatted(.number.locale(Locale(identifier: "ru_RU")).precision(.fractionLength(0...1)))
    }
}
