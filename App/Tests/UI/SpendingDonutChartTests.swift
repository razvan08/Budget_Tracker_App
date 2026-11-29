import BudgetCore
import SwiftUI
import Testing
@testable import Budget

@MainActor
@Suite("SpendingDonutChart selecție")
struct SpendingDonutChartTests {
    private func row(_ minor: Int64) -> SpendingRow {
        SpendingRow(
            id: .merchant(UUID()), title: "T", color: .gray, total: Money(minorUnits: minor),
            percentText: "0%", countText: "1 tranzacție", destination: nil, isMerchant: true)
    }

    @Test func angleMapsToSlices() {
        let rows = [row(100), row(300)]
        #expect(SpendingDonutChart.row(atAngle: nil, in: rows) == nil)
        #expect(SpendingDonutChart.row(atAngle: 0, in: rows)?.id == rows[0].id)
        #expect(SpendingDonutChart.row(atAngle: 100, in: rows)?.id == rows[0].id)
        #expect(SpendingDonutChart.row(atAngle: 101, in: rows)?.id == rows[1].id)
        #expect(SpendingDonutChart.row(atAngle: 400, in: rows)?.id == rows[1].id)
        #expect(SpendingDonutChart.row(atAngle: 401, in: rows) == nil)
    }
}
