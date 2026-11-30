import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

@MainActor
@Suite("Produse (unire / redenumire)")
struct ProductMergeModelTests {
    @Test func renameDraftValidation() {
        #expect(!ProductRenameDraft(name: "   ", variant: "").isValid)
        #expect(ProductRenameDraft(name: " Lapte ", variant: "").trimmedName == "Lapte")
        #expect(ProductRenameDraft(name: "Lapte", variant: "  ").normalizedVariant == nil)
        #expect(ProductRenameDraft(name: "Lapte", variant: " 1 L ").normalizedVariant == "1 L")
    }

    @Test func loadExcludesTargetAndTogglesSelection() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        let target = BudgetProduct(canonicalName: "Țintă")
        let other = BudgetProduct(canonicalName: "Sursă")
        context.insert(target)
        context.insert(other)
        try context.save()

        let model = ProductMergeModel(targetID: target.id, targetTitle: "Țintă")
        model.loadCandidates(context: context)
        #expect(model.candidates.map(\.id) == [other.id])
        #expect(!model.canContinue)
        model.toggle(other.id)
        #expect(model.canContinue)
        model.toggle(other.id)
        #expect(!model.canContinue)
    }

    @Test func preselectedSourcesSurviveLoadAndSearchFilters() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        let target = BudgetProduct(canonicalName: "Existent")
        let current = BudgetProduct(canonicalName: "Pâine")
        context.insert(target)
        context.insert(current)
        try context.save()

        let model = ProductMergeModel(targetID: target.id, targetTitle: "Existent", preselected: [current.id])
        model.loadCandidates(context: context)
        #expect(model.selected == [current.id])
        model.query = "paine"
        #expect(model.visibleCandidates.count == 1)
        model.query = "zzz"
        #expect(model.visibleCandidates.isEmpty)
    }

    @Test func mergeMovesSourceIntoTarget() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        let target = BudgetProduct(canonicalName: "Țintă")
        let source = BudgetProduct(canonicalName: "Sursă")
        context.insert(target)
        context.insert(source)
        let point = BudgetPricePoint(date: .now, unitPriceMinor: 500)
        context.insert(point)
        point.product = source
        try context.save()

        let model = ProductMergeModel(targetID: target.id, targetTitle: "Țintă", preselected: [source.id],
                                      makeStore: { ProductStore(context: $0, premergeSnapshot: {}) })
        model.loadCandidates(context: context)
        model.goToConfirmation(context: context)
        #expect(model.phase == .confirming)
        #expect(model.pricePoints == 1)
        #expect(model.deletionText.contains("«Sursă»"))
        #expect(model.confirm(context: context))
        let remaining = try ProductStore(context: context).products()
        #expect(remaining.map(\.id) == [target.id])
    }
}
