import Foundation
import Testing
@testable import BudgetCore

@Suite struct CategoryHierarchyTests {
    static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))! }
    static let food = CategoryNode(id: id(1), name: "Mâncare", parentID: nil, sortOrder: 0)
    static let groceries = CategoryNode(id: id(2), name: "Alimente", parentID: id(1), sortOrder: 0)
    static let fun = CategoryNode(id: id(3), name: "Distracție", parentID: nil, sortOrder: 1)
    static let all = [fun, groceries, food]

    @Test func validCreate() {
        #expect(CategoryHierarchy.validate(name: "Transport", parentID: nil, editing: nil, in: Self.all) == nil)
    }

    @Test(arguments: ["", "   ", "\n"])
    func emptyName(_ name: String) {
        #expect(CategoryHierarchy.validate(name: name, parentID: nil, editing: nil, in: Self.all) == .emptyName)
    }

    @Test func nameLength() {
        let ok = String(repeating: "a", count: 40)
        #expect(CategoryHierarchy.validate(name: ok, parentID: nil, editing: nil, in: []) == nil)
        #expect(CategoryHierarchy.validate(name: ok + "a", parentID: nil, editing: nil, in: []) == .nameTooLong)
    }

    @Test(arguments: ["mancare", "MÂNCARE", "  Mancare  ", "mâncare"])
    func duplicateAmongSiblings(_ name: String) {
        #expect(CategoryHierarchy.validate(name: name, parentID: nil, editing: nil, in: Self.all) == .duplicateName)
    }

    @Test func sameNameDifferentParentAllowed() {
        #expect(CategoryHierarchy.validate(name: "Mâncare", parentID: Self.fun.id, editing: nil, in: Self.all) == nil)
    }

    @Test func editingSelfNotDuplicate() {
        #expect(CategoryHierarchy.validate(name: "MANCARE", parentID: nil, editing: Self.food.id, in: Self.all) == nil)
    }

    @Test func selfParent() {
        #expect(CategoryHierarchy.validate(name: "X", parentID: Self.food.id, editing: Self.food.id, in: Self.all) == .selfParent)
    }

    @Test func parentNotFound() {
        #expect(CategoryHierarchy.validate(name: "X", parentID: Self.id(99), editing: nil, in: Self.all) == .parentNotFound)
    }

    @Test func parentIsChild() {
        #expect(CategoryHierarchy.validate(name: "X", parentID: Self.groceries.id, editing: nil, in: Self.all) == .parentIsChild)
    }

    @Test func parentWithChildrenCannotBecomeChild() {
        #expect(CategoryHierarchy.validate(name: "Mâncare", parentID: Self.fun.id, editing: Self.food.id, in: Self.all) == .wouldOrphanChildrenDepth)
    }

    @Test func leafCanBecomeChild() {
        #expect(CategoryHierarchy.validate(name: "Distracție", parentID: Self.food.id, editing: Self.fun.id, in: Self.all) == nil)
    }

    @Test func orderedGroupsChildrenUnderParents() {
        let result = CategoryHierarchy.ordered(Self.all)
        #expect(result.map(\.node.id) == [Self.food.id, Self.groceries.id, Self.fun.id])
        #expect(result.map(\.depth) == [0, 1, 0])
    }

    @Test func orderedSortsBySortOrderThenName() {
        let a = CategoryNode(id: Self.id(10), name: "Zeta", parentID: nil, sortOrder: 0)
        let b = CategoryNode(id: Self.id(11), name: "Ăla", parentID: nil, sortOrder: 0)
        let c = CategoryNode(id: Self.id(12), name: "Alfa", parentID: nil, sortOrder: -1)
        let result = CategoryHierarchy.ordered([a, b, c]).map(\.node.name)
        #expect(result == ["Alfa", "Ăla", "Zeta"])
    }

    @Test func orphanChildAppearsAsRoot() {
        let orphan = CategoryNode(id: Self.id(20), name: "Orfan", parentID: Self.id(404), sortOrder: 5)
        let result = CategoryHierarchy.ordered([orphan, Self.food])
        #expect(result.map(\.depth) == [0, 0])
        #expect(result.last?.node.id == orphan.id)
    }

    @Test func orderedIsDeterministic() {
        let twins = (0..<5).map { CategoryNode(id: Self.id(30 + $0), name: "Același", parentID: nil, sortOrder: 0) }
        let expected = CategoryHierarchy.ordered(twins).map(\.node.id)
        #expect(CategoryHierarchy.ordered(twins.reversed()).map(\.node.id) == expected)
    }

    @Test func orderedEmpty() {
        #expect(CategoryHierarchy.ordered([]).isEmpty)
    }

    @Test func reassignmentTargetsExcludeOnlyDeleted() {
        let targets = CategoryHierarchy.reassignmentTargets(deleting: Self.food.id, in: Self.all)
        #expect(targets.map(\.id) == [Self.groceries.id, Self.fun.id])
    }

    @Test func reassignmentTargetsPromoteChildrenAsRoots() {
        let late = CategoryNode(id: Self.id(4), name: "Zilnic", parentID: Self.food.id, sortOrder: 5)
        let mid = CategoryNode(id: Self.id(5), name: "Altele", parentID: nil, sortOrder: 3)
        let targets = CategoryHierarchy.reassignmentTargets(
            deleting: Self.food.id, in: [Self.fun, late, Self.groceries, Self.food, mid])
        #expect(targets.map(\.id) == [Self.groceries.id, Self.fun.id, mid.id, late.id])
        #expect(targets.allSatisfy { $0.parentID == nil || $0.parentID != Self.food.id })
    }

    @Test func reassignmentTargetsForChildKeepsParent() {
        let targets = CategoryHierarchy.reassignmentTargets(deleting: Self.groceries.id, in: Self.all)
        #expect(targets.map(\.id) == [Self.food.id, Self.fun.id])
    }
}
