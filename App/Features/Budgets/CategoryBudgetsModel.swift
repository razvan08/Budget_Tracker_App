import BudgetCore
import Foundation
import Observation
import SwiftData
import SwiftUI

/// Starea unui buget în funcție de progres: verde/cyan sub 80%, amber de la 80%, roșu de la 100%.
enum BudgetLevel: Equatable {
    case ok
    case warning
    case over

    init(progress: Decimal) {
        if progress >= 1 {
            self = .over
        } else if progress * 10 >= 8 {
            self = .warning
        } else {
            self = .ok
        }
    }

    var color: Color {
        switch self {
        case .ok: Neon.cyan
        case .warning: Neon.amber
        case .over: Neon.red
        }
    }

    /// Decimal → Double doar pentru afișare (bară/procent); raport, nu bani. Minim 0.
    static func ratio(_ progress: Decimal) -> Double {
        max(0, NSDecimalNumber(decimal: progress).doubleValue)
    }
}

/// O categorie afișabilă (culoare derivată ca în `SpendingModel`).
struct CategoryOption: Identifiable, Equatable {
    var id: UUID
    var name: String
    var parentName: String?
    var icon: String
    var color: Color

    var displayName: String {
        parentName.map { "\($0) › \(name)" } ?? name
    }

    /// Categoriile care nu au încă buget (cele cu buget nu apar în picker).
    static func available(_ all: [CategoryOption], excluding budgeted: Set<UUID>) -> [CategoryOption] {
        all.filter { !budgeted.contains($0.id) }
    }
}

/// Un rând din listă: statusul din BudgetCore + categoria.
struct CategoryBudgetRow: Identifiable, Equatable {
    var status: CategoryBudgetStatus
    var option: CategoryOption

    var id: UUID { status.categoryID }
    var categoryID: UUID { status.categoryID }
    var level: BudgetLevel { BudgetLevel(progress: status.progress) }
    var ratio: Double { BudgetLevel.ratio(status.progress) }
    var isOver: Bool { status.remaining.minorUnits < 0 }

    /// Procent rotunjit în jos (79,6% nu devine „80%”, ca să nu contrazică culoarea).
    var percentText: String {
        var scaled = status.progress * 100
        var floored = Decimal()
        NSDecimalRound(&floored, &scaled, 0, .down)
        let value = NSDecimalNumber(decimal: floored).doubleValue
        return "\(Int(min(max(value, 0), 9_999)))%"
    }

    var spentOfLimitText: String {
        let spent = MoneyFormatter.format(status.spent)
        let limit = MoneyFormatter.format(status.limit)
        return String(localized: "\(spent) din \(limit)")
    }

    var remainingText: String {
        let currency = status.remaining.currency
        if isOver {
            let over = MoneyFormatter.format(Money(minorUnits: -status.remaining.minorUnits, currency: currency))
            return String(localized: "Depășit cu \(over)")
        }
        let left = MoneyFormatter.format(status.remaining)
        return String(localized: "Rămân \(left)")
    }

    var projectionExceedsLimit: Bool { status.projectedMonthEnd.map { $0 > status.limit } ?? false }

    /// `nil` în primele zile ale lunii (proiecția nu e încă relevantă) — rândul se ascunde.
    var projectionText: String? {
        guard let projectedMonthEnd = status.projectedMonthEnd else { return nil }
        let projected = MoneyFormatter.format(projectedMonthEnd)
        return String(localized: "Proiecție la final de lună: \(projected)")
    }

    var accessibilityText: String {
        let name = option.displayName
        let amounts = spentOfLimitText
        let remaining = remainingText
        return String(localized: "\(name), \(amounts), \(remaining)")
    }
}

/// Ce primește editorul: categoria + limitele existente (recurentă / doar luna curentă).
struct BudgetEditorTarget: Identifiable {
    var categoryID: UUID
    var name: String
    var monthKey: String
    var recurring: Money?
    var monthOverride: Money?

    var id: UUID { categoryID }
}

/// Starea ecranului „Bugete pe categorii”. Calculele vin din `CategoryBudgetStore` / BudgetCore.
@MainActor @Observable
final class CategoryBudgetsModel {
    private(set) var rows: [CategoryBudgetRow] = []
    private(set) var options: [CategoryOption] = []
    private(set) var monthKey: String = ""
    private(set) var loadError: String?
    private var candidates: [CategoryBudgetCandidate] = []

    /// Categoriile fără buget în luna curentă.
    var availableOptions: [CategoryOption] {
        CategoryOption.available(options, excluding: Set(rows.map(\.categoryID)))
    }

    /// Cele mai apropiate 3 de limită (statusurile vin deja sortate după progres desc).
    var topRows: [CategoryBudgetRow] { Array(rows.prefix(3)) }

    func reload(context: ModelContext, today: Date = .now, calendar: Calendar = .current) {
        do {
            let store = CategoryBudgetStore(context: context)
            let statuses = try store.statuses(today: today, calendar: calendar)
            let loaded = try store.candidates()
            let categories = try context.fetch(FetchDescriptor<BudgetCategory>())
            let all = Self.makeOptions(categories)
            let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            rows = statuses.compactMap { status -> CategoryBudgetRow? in
                byID[status.categoryID].map { CategoryBudgetRow(status: status, option: $0) }
            }
            options = all
            candidates = loaded
            monthKey = MonthPeriod(containing: today, calendar: calendar).key
            loadError = nil
        } catch {
            loadError = String(localized: "Nu am putut încărca bugetele. Încearcă din nou.")
        }
    }

    func target(for option: CategoryOption) -> BudgetEditorTarget {
        let mine = candidates.filter { $0.categoryID == option.id }
        let recurring = mine.filter { $0.month == nil }.min { $0.id.uuidString < $1.id.uuidString }?.limit
        let override = mine.filter { $0.month == monthKey }.min { $0.id.uuidString < $1.id.uuidString }?.limit
        return BudgetEditorTarget(
            categoryID: option.id, name: option.displayName, monthKey: monthKey,
            recurring: recurring, monthOverride: override)
    }

    private static func makeOptions(_ categories: [BudgetCategory]) -> [CategoryOption] {
        let built = categories.map { category -> CategoryOption in
            CategoryOption(
                id: category.id, name: category.name, parentName: category.parent?.name,
                icon: category.icon, color: Neon.color(forCategory: category.id, hex: category.colorHex))
        }
        return built.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }
}
