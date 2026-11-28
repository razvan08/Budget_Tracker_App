import Foundation
import Testing
@testable import BudgetCore

@Suite("AmountParser")
struct AmountParserTests {
    @Test(arguments: [
        ("45,99 RON", 4599, "RON"),
        ("RON 45.99", 4599, "RON"),
        ("1.234,56 lei", 123_456, "RON"),
        ("1,234.56 USD", 123_456, "USD"),
        ("€12.50", 1250, "EUR"),
        ("12,5 EUR", 1250, "EUR"),
        ("-12,00", 1200, "RON"),
        ("45", 4500, "RON"),
        ("1.234", 123_400, "RON"),
        ("1\u{00A0}234,00 RON", 123_400, "RON"),
    ])
    func parsesCommonFormats(input: String, minor: Int64, currency: String) throws {
        let money = try #require(AmountParser.parse(input))
        #expect(money.minorUnits == minor)
        #expect(money.currency == Currency(rawValue: currency))
    }

    @Test(arguments: ["", "abc", "RON", "12a,00"])
    func rejectsGarbage(input: String) {
        #expect(AmountParser.parse(input) == nil)
    }
}

@Suite("Money")
struct MoneyTests {
    // Decimal(string:) — literalii float trec prin Double și pierd precizie.
    @Test func bankersRoundingFromDecimal() throws {
        #expect(Money(decimal: try #require(Decimal(string: "1.005"))).minorUnits == 100)
        #expect(Money(decimal: try #require(Decimal(string: "1.015"))).minorUnits == 102)
    }

    @Test func arithmetic() {
        let a = Money(minorUnits: 1000), b = Money(minorUnits: 250)
        #expect((a + b).minorUnits == 1250)
        #expect((a - b).minorUnits == 750)
        #expect(b < a)
    }

    @Test func conversion() throws {
        let eur = Money(minorUnits: 1000, currency: .eur)
        let ron = eur.converted(to: .ron, rate: try #require(Decimal(string: "4.97")))
        #expect(ron.minorUnits == 4970)
        #expect(ron.currency == .ron)
    }

    @Test func zeroDecimalCurrency() {
        #expect(Currency.huf.minorUnitScale == 1)
        #expect(Money(decimal: 1500, currency: .huf).minorUnits == 1500)
    }
}
