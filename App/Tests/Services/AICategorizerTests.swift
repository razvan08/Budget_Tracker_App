import BudgetCore
import Foundation
import SwiftData
import Testing
@testable import Budget

/// Fals `CategorySuggesting`: răspunsuri fixe pe comerciant normalizat, numără apelurile.
private actor FakeSuggester: CategorySuggesting {
    private let answers: [String: CategorySuggestion]
    private(set) var calls: [String] = []

    init(_ answers: [String: CategorySuggestion] = [:]) { self.answers = answers }

    func suggest(merchant: String, catalog: [CategoryCatalog.Entry]) async -> CategorySuggestion? {
        calls.append(merchant)
        return answers[MerchantNormalizer.normalize(merchant)]
    }
}

@Suite("AICategorizer")
struct AICategorizerTests {
    private let id1 = UUID(), id2 = UUID()
    private var catalog: [CategoryCatalog.Entry] {
        [.init(id: id1, name: "Supermarket", parentName: "Mâncare"), .init(id: id2, name: "Cafenea", parentName: "Mâncare")]
    }

    private func sugg(_ id: UUID, _ c: Double, _ s: CategorySuggestion.Source) -> CategorySuggestion {
        CategorySuggestion(categoryID: id, confidence: c, source: s)
    }

    @Test func heuristicIgnoresCategoriesMissingFromCatalog() async {
        // „Lidl” → Supermarket (seed C0A7E600-…-000101), absent din catalogul de test.
        let result = await HeuristicCategorizer().suggest(merchant: "Lidl", catalog: catalog)
        #expect(result == nil)
        let seeded = CategoryCatalog.Entry(
            id: UUID(uuidString: "C0A7E600-0000-4000-8000-000000000101")!, name: "Supermarket")
        let ok = await HeuristicCategorizer().suggest(merchant: "Lidl", catalog: [seeded])
        #expect(ok?.categoryID == seeded.id)
    }

    @Test func brandHeuristicBeatsModel() async {
        let seeded = CategoryCatalog.Entry(
            id: UUID(uuidString: "C0A7E600-0000-4000-8000-000000000101")!, name: "Supermarket")
        let model = FakeSuggester(["lidl": sugg(id2, 0.95, .model)])
        let result = await AICategorizer(model: model).suggest(merchant: "Lidl", catalog: [seeded] + catalog)
        #expect(result?.source == .heuristic)
        #expect(result?.categoryID == seeded.id)
        #expect(await model.calls.isEmpty)
    }

    @Test func modelBeatsGenericHeuristic() async {
        let farmacie = CategoryCatalog.Entry(
            id: UUID(uuidString: "C0A7E600-0000-4000-8000-000000000501")!, name: "Farmacie")
        let model = FakeSuggester(["farmacia nova": sugg(id1, 0.8, .model)])
        let result = await AICategorizer(model: model).suggest(merchant: "Farmacia Nova", catalog: [farmacie] + catalog)
        #expect(result?.source == .model)
        #expect(result?.categoryID == id1)
    }

    @Test func genericHeuristicWhenModelMissingOrNil() async {
        let farmacie = CategoryCatalog.Entry(
            id: UUID(uuidString: "C0A7E600-0000-4000-8000-000000000501")!, name: "Farmacie")
        let noModel = await AICategorizer(model: nil).suggest(merchant: "Farmacia Nova", catalog: [farmacie])
        #expect(noModel?.source == .heuristic)
        let nilModel = await AICategorizer(model: FakeSuggester()).suggest(merchant: "Farmacia Nova", catalog: [farmacie])
        #expect(nilModel?.categoryID == farmacie.id)
        let none = await AICategorizer(model: nil).suggest(merchant: "Xyzzy Qwerty", catalog: [farmacie])
        #expect(none == nil)
    }

    @Test func softTimeoutReturnsNilWhenOperationIsSlow() async {
        let slow: Int? = await withSoftTimeout(seconds: 0.05) {
            try? await Task.sleep(for: .seconds(5))
            return 1
        }
        #expect(slow == nil)
        let fast: Int? = await withSoftTimeout(seconds: 5) { 7 }
        #expect(fast == 7)
    }
}

@MainActor
@Suite("PendingAutoCategorizer")
struct PendingAutoCategorizerTests {
    private func makeContainer() throws -> ModelContainer {
        try PersistenceController.makeContainer(inMemory: true)
    }

    @discardableResult
    private func addTx(_ ctx: ModelContext, raw: String?, status: TransactionStatus = .pending,
                       category: BudgetCategory? = nil, merchant: BudgetMerchant? = nil) -> BudgetTransaction {
        let tx = BudgetTransaction(amountMinor: 1000, status: status, rawMerchant: raw)
        ctx.insert(tx)
        tx.category = category
        tx.merchant = merchant
        return tx
    }

    private func suggestion(_ id: UUID) -> CategorySuggestion {
        CategorySuggestion(categoryID: id, confidence: 0.9, source: .model)
    }

    @Test func assignsSuggestionAndKeepsPendingWithoutLearning() async throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        let food = BudgetCategory(name: "Mâncare"); ctx.insert(food)
        let shop = BudgetCategory(name: "Supermarket"); ctx.insert(shop); shop.parent = food
        let a = addTx(ctx, raw: "LIDL 123"), b = addTx(ctx, raw: "Lidl")
        try ctx.save()
        let fake = FakeSuggester([MerchantNormalizer.normalize("Lidl"): suggestion(shop.id)])

        let n = await PendingAutoCategorizer.run(container: container, categorizer: fake)

        #expect(n == 2)
        #expect(a.category?.id == shop.id && b.category?.id == shop.id)
        #expect(a.status == .pending && b.status == .pending)
        #expect(try ctx.fetchCount(FetchDescriptor<StoredCategorizationRule>()) == 0)
        #expect(await fake.calls.count == 1)  // un singur apel pentru același comerciant normalizat
    }

    @Test func skipsCategorizedConfirmedAndMerchantless() async throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        let cat = BudgetCategory(name: "Altele"); ctx.insert(cat)
        let target = BudgetCategory(name: "Cafenea"); ctx.insert(target)
        let withCat = addTx(ctx, raw: "Starbucks", category: cat)
        let confirmed = addTx(ctx, raw: "Starbucks", status: .confirmed)
        let noName = addTx(ctx, raw: nil)
        try ctx.save()
        let fake = FakeSuggester(["starbucks": suggestion(target.id)])

        let n = await PendingAutoCategorizer.run(container: container, categorizer: fake)

        #expect(n == 0)
        #expect(withCat.category?.id == cat.id)
        #expect(confirmed.category == nil)
        #expect(noName.category == nil)
        #expect(await fake.calls.isEmpty)
    }

    @Test func ignoresSuggestionForDeletedCategory() async throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        ctx.insert(BudgetCategory(name: "Altele"))
        let tx = addTx(ctx, raw: "Glovo")
        try ctx.save()
        let fake = FakeSuggester(["glovo": suggestion(UUID())])  // id inexistent în store

        let n = await PendingAutoCategorizer.run(container: container, categorizer: fake)

        #expect(n == 0)
        #expect(tx.category == nil)
        #expect(tx.status == .pending)
    }

    @Test func respectsPerRunLimit() async throws {
        let container = try makeContainer()
        let ctx = container.mainContext
        let cat = BudgetCategory(name: "Altele"); ctx.insert(cat)
        for i in 0..<(PendingAutoCategorizer.maxPerRun + 5) { addTx(ctx, raw: "Magazin \(i)x") }
        try ctx.save()
        let fake = FakeSuggester(Dictionary(uniqueKeysWithValues:
            (0..<(PendingAutoCategorizer.maxPerRun + 5)).map {
                (MerchantNormalizer.normalize("Magazin \($0)x"), suggestion(cat.id))
            }))
        let n = await PendingAutoCategorizer.run(container: container, categorizer: fake)
        #expect(n == PendingAutoCategorizer.maxPerRun)
    }
}
