import Testing
import Foundation
@testable import BudgetCore

@Suite struct MoneyFormatterTests {
    @Test(arguments: [
        (0, "0,00 lei"), (5, "0,05 lei"), (4599, "45,99 lei"), (-1200, "-12,00 lei"),
        (123_456, "1.234,56 lei"), (100_000_000, "1.000.000,00 lei"), (-123_456_789, "-1.234.567,89 lei"),
        (99_999, "999,99 lei"), (100_000, "1.000,00 lei"),
    ] as [(Int64, String)])
    func ron(minor: Int64, expected: String) {
        #expect(MoneyFormatter.format(Money(minorUnits: minor)) == expected)
    }

    @Test func otherCurrencies() {
        #expect(MoneyFormatter.format(Money(minorUnits: 1050, currency: .eur)) == "10,50 €")
        #expect(MoneyFormatter.format(Money(minorUnits: 1050, currency: .usd)) == "10,50 $")
        #expect(MoneyFormatter.format(Money(minorUnits: 1050, currency: .gbp)) == "10,50 £")
        #expect(MoneyFormatter.format(Money(minorUnits: 1050, currency: "CHF")) == "10,50 CHF")
    }

    @Test func zeroDecimalCurrencies() {
        #expect(MoneyFormatter.format(Money(minorUnits: 5000, currency: .huf)) == "5.000 Ft")
        #expect(MoneyFormatter.format(Money(minorUnits: -1_234_567, currency: .huf)) == "-1.234.567 Ft")
        #expect(MoneyFormatter.format(Money(minorUnits: 0, currency: .huf)) == "0 Ft")
        #expect(MoneyFormatter.format(Money(minorUnits: 1500, currency: "JPY")) == "1.500 JPY")
    }

    @Test func showSign() {
        #expect(MoneyFormatter.format(Money(minorUnits: 4599), showSign: true) == "+45,99 lei")
        #expect(MoneyFormatter.format(Money(minorUnits: -4599), showSign: true) == "-45,99 lei")
        #expect(MoneyFormatter.format(Money(minorUnits: 0), showSign: true) == "0,00 lei")
    }

    @Test func amountString() {
        #expect(MoneyFormatter.amountString(Money(minorUnits: 123_456)) == "1.234,56")
        #expect(MoneyFormatter.amountString(Money(minorUnits: -5)) == "-0,05")
        #expect(MoneyFormatter.amountString(Money(minorUnits: Int64.min)) == "-92.233.720.368.547.758,08")
    }

    @Test(arguments: [
        (0, "0"), (95_000, "950"), (99_949, "999"), (99_950, "1k"), (100_000, "1k"),
        (120_000, "1,2k"), (124_999, "1,2k"), (125_000, "1,3k"), (1_200_000, "12k"),
        (99_950_000, "999,5k"), (99_995_000, "1M"), (150_000_000, "1,5M"), (-150_000_000, "-1,5M"),
        (-95_000, "-950"), (-20, "0"), (-120_000, "-1,2k"), (1_000_000_000, "10M"),
    ] as [(Int64, String)])
    func compact(minor: Int64, expected: String) {
        #expect(MoneyFormatter.compact(Money(minorUnits: minor)) == expected)
    }

    @Test func compactZeroDecimal() {
        #expect(MoneyFormatter.compact(Money(minorUnits: 12_500, currency: .huf)) == "12,5k")
    }
}
