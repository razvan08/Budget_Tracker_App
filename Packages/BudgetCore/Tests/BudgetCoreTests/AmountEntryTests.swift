import Foundation
import Testing
@testable import BudgetCore

@Suite("AmountEntry")
struct AmountEntryTests {
    func type(_ s: String, currency: Currency = .ron) -> AmountEntry {
        var e = AmountEntry(currency: currency)
        for ch in s {
            if ch == "," { e.press(.decimalSeparator) } else if let d = ch.wholeNumberValue { e.press(.digit(d)) }
        }
        return e
    }

    @Test(arguments: [
        ("45,99", "45,99", 4599), ("12,5", "12,5", 1250), ("0,05", "0,05", 5), ("7", "7", 700),
    ])
    func typing(input: String, text: String, minor: Int64) {
        let e = type(input)
        #expect(e.text == text)
        #expect(e.money == Money(minorUnits: minor))
    }

    @Test func emptyAndZero() {
        #expect(type("").money == nil)
        #expect(type("").displayText == "0")
        #expect(type("0").money == nil)
        #expect(type("0,00").money == nil)
    }

    @Test func separatorOnEmptyGivesZeroComma() {
        var e = AmountEntry()
        do { let r = e.press(.decimalSeparator); #expect(r) }
        #expect(e.text == "0,")
        #expect(e.displayText == "0,")
        #expect(e.money == nil)
    }

    @Test func rejections() {
        var e = type("1,5")
        do { let r = e.press(.decimalSeparator); #expect(r == false) }
        do { let r = e.press(.digit(0)); #expect(r) }
        do { let r = e.press(.digit(1)); #expect(r == false) }
        #expect(e.text == "1,50")
        var big = type("123456789")
        do { let r = big.press(.digit(1)); #expect(r == false) }
        #expect(big.text == "123456789")
        do { let r = big.press(.decimalSeparator); #expect(r) }
        do { let r = big.press(.digit(5)); #expect(r) }
        var e2 = AmountEntry()
        do { let r = e2.press(.digit(10)); #expect(r == false) }
        do { let r = e2.press(.digit(-1)); #expect(r == false) }
    }

    @Test func leadingZeros() {
        var e = AmountEntry()
        do { let r = e.press(.digit(0)); #expect(r) }
        do { let r = e.press(.digit(0)); #expect(r == false) }
        #expect(e.text == "0")
        do { let r = e.press(.digit(5)); #expect(r) }
        #expect(e.text == "5")
    }

    @Test func hufHasNoSeparator() {
        var e = AmountEntry(currency: .huf)
        do { let r = e.press(.decimalSeparator); #expect(r == false) }
        e.press(.digit(1)); e.press(.digit(5)); e.press(.digit(0))
        #expect(e.money == Money(minorUnits: 150, currency: .huf))
    }

    @Test func backspaceAndClear() {
        var e = type("12,5")
        do { let r = e.press(.backspace); #expect(r) }; #expect(e.text == "12,")
        do { let r = e.press(.backspace); #expect(r) }; #expect(e.text == "12")
        do { let r = e.press(.backspace); #expect(r) }; #expect(e.text == "1")
        e.press(.backspace); #expect(e.text == "")
        do { let r = e.press(.backspace); #expect(r == false) }
        var f = type("99,9")
        do { let r = f.press(.clear); #expect(r) }; #expect(f.text == "")
        do { let r = f.press(.clear); #expect(r == false) }
    }

    @Test func displayGrouping() {
        #expect(type("1234,5").displayText == "1.234,5")
        #expect(type("1234567").displayText == "1.234.567")
        #expect(type("123").displayText == "123")
        #expect(type("12345,").displayText == "12.345,")
    }

    @Test(arguments: [(1200, "12"), (1250, "12,50"), (1205, "12,05"), (5, "0,05"), (0, "")] as [(Int64, String)])
    func fromMoney(minor: Int64, text: String) {
        let e = AmountEntry(money: Money(minorUnits: minor))
        #expect(e.text == text)
        #expect(e.money == (minor == 0 ? nil : Money(minorUnits: minor)))
    }

    @Test func fromMoneyKeepsCurrencyAndAllowsEditing() {
        var e = AmountEntry(money: Money(minorUnits: 1250, currency: .eur))
        #expect(e.currency == .eur)
        e.press(.backspace)
        #expect(e.text == "12,5")
        let h = AmountEntry(money: Money(minorUnits: 2000, currency: .huf))
        #expect(h.text == "2000")
    }
}
