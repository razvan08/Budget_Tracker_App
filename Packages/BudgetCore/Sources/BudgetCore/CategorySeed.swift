import Foundation

/// Categorie implicită (seed), ierarhică pe 2 niveluri. Id-urile sunt STABILE și nu se schimbă niciodată.
public struct SeedCategory: Sendable, Hashable {
    public let id: UUID
    public let name: String
    public let icon: String
    public let colorHex: String
    public let sortOrder: Int
    public let children: [SeedCategory]

    public init(id: UUID, name: String, icon: String, colorHex: String, sortOrder: Int, children: [SeedCategory] = []) {
        self.id = id; self.name = name; self.icon = icon; self.colorHex = colorHex; self.sortOrder = sortOrder; self.children = children
    }
}

/// Categoriile implicite ale aplicației (română). Id-urile urmează schema `C0A7E600-0000-4000-8000-000000RRCC`.
public enum CategorySeed {
    /// Versiunea setului de seed; crește când se adaugă categorii noi.
    public static let version: Int = 1

    private static func id(_ s: String) -> UUID {
        guard let u = UUID(uuidString: s) else { preconditionFailure("UUID seed invalid: \(s)") }
        return u
    }

    private static func root(_ s: String, _ name: String, _ icon: String, _ color: String, _ order: Int, _ children: [SeedCategory] = []) -> SeedCategory {
        SeedCategory(id: id(s), name: name, icon: icon, colorHex: color, sortOrder: order, children: children)
    }

    /// Rădăcinile, ordonate după `sortOrder`.
    public static let all: [SeedCategory] = [
        root("C0A7E600-0000-4000-8000-000000000100", "Alimente", "cart.fill", "#39FF14", 1, [
            root("C0A7E600-0000-4000-8000-000000000101", "Supermarket", "basket.fill", "#39FF14", 1),
            root("C0A7E600-0000-4000-8000-000000000102", "Piață", "leaf.fill", "#39FF14", 2),
            root("C0A7E600-0000-4000-8000-000000000103", "Brutărie", "birthday.cake.fill", "#39FF14", 3),
        ]),
        root("C0A7E600-0000-4000-8000-000000000200", "Restaurante & cafenele", "fork.knife", "#FF9F0A", 2, [
            root("C0A7E600-0000-4000-8000-000000000201", "Restaurant", "fork.knife", "#FF9F0A", 1),
            root("C0A7E600-0000-4000-8000-000000000202", "Cafenea", "cup.and.saucer.fill", "#FF9F0A", 2),
            root("C0A7E600-0000-4000-8000-000000000203", "Livrare mâncare", "bag.fill", "#FF9F0A", 3),
            root("C0A7E600-0000-4000-8000-000000000204", "Fast-food", "takeoutbag.and.cup.and.straw.fill", "#FF9F0A", 4),
        ]),
        root("C0A7E600-0000-4000-8000-000000000300", "Transport", "car.fill", "#00E5FF", 3, [
            root("C0A7E600-0000-4000-8000-000000000301", "Combustibil", "fuelpump.fill", "#00E5FF", 1),
            root("C0A7E600-0000-4000-8000-000000000302", "Transport public", "bus.fill", "#00E5FF", 2),
            root("C0A7E600-0000-4000-8000-000000000303", "Taxi & ride-sharing", "car.side.fill", "#00E5FF", 3),
            root("C0A7E600-0000-4000-8000-000000000304", "Parcare", "parkingsign", "#00E5FF", 4),
            root("C0A7E600-0000-4000-8000-000000000305", "Service auto", "wrench.and.screwdriver.fill", "#00E5FF", 5),
            root("C0A7E600-0000-4000-8000-000000000306", "Rovinietă & taxe", "road.lanes", "#00E5FF", 6),
        ]),
        root("C0A7E600-0000-4000-8000-000000000400", "Locuință", "house.fill", "#BF5AF2", 4, [
            root("C0A7E600-0000-4000-8000-000000000401", "Chirie/Rată", "key.fill", "#BF5AF2", 1),
            root("C0A7E600-0000-4000-8000-000000000402", "Întreținere", "building.2.fill", "#BF5AF2", 2),
            root("C0A7E600-0000-4000-8000-000000000403", "Curent", "bolt.fill", "#BF5AF2", 3),
            root("C0A7E600-0000-4000-8000-000000000404", "Gaz", "flame.fill", "#BF5AF2", 4),
            root("C0A7E600-0000-4000-8000-000000000405", "Apă", "drop.fill", "#BF5AF2", 5),
            root("C0A7E600-0000-4000-8000-000000000406", "Internet & TV", "wifi", "#BF5AF2", 6),
            root("C0A7E600-0000-4000-8000-000000000407", "Telefon", "phone.fill", "#BF5AF2", 7),
        ]),
        root("C0A7E600-0000-4000-8000-000000000500", "Sănătate", "cross.case.fill", "#FF2D55", 5, [
            root("C0A7E600-0000-4000-8000-000000000501", "Farmacie", "pills.fill", "#FF2D55", 1),
            root("C0A7E600-0000-4000-8000-000000000502", "Medic", "stethoscope", "#FF2D55", 2),
            root("C0A7E600-0000-4000-8000-000000000503", "Stomatolog", "mouth.fill", "#FF2D55", 3),
        ]),
        root("C0A7E600-0000-4000-8000-000000000600", "Cumpărături", "bag.fill", "#FF375F", 6, [
            root("C0A7E600-0000-4000-8000-000000000601", "Haine & încălțăminte", "tshirt.fill", "#FF375F", 1),
            root("C0A7E600-0000-4000-8000-000000000602", "Electronice", "desktopcomputer", "#FF375F", 2),
            root("C0A7E600-0000-4000-8000-000000000603", "Casă & grădină", "sofa.fill", "#FF375F", 3),
            root("C0A7E600-0000-4000-8000-000000000604", "Cosmetice", "sparkles", "#FF375F", 4),
        ]),
        root("C0A7E600-0000-4000-8000-000000000700", "Divertisment", "party.popper.fill", "#FFD60A", 7, [
            root("C0A7E600-0000-4000-8000-000000000701", "Abonamente", "play.rectangle.fill", "#FFD60A", 1),
            root("C0A7E600-0000-4000-8000-000000000702", "Cinema & evenimente", "ticket.fill", "#FFD60A", 2),
            root("C0A7E600-0000-4000-8000-000000000703", "Jocuri", "gamecontroller.fill", "#FFD60A", 3),
            root("C0A7E600-0000-4000-8000-000000000704", "Hobby", "paintpalette.fill", "#FFD60A", 4),
        ]),
        root("C0A7E600-0000-4000-8000-000000000800", "Călătorii", "airplane", "#64D2FF", 8, [
            root("C0A7E600-0000-4000-8000-000000000801", "Cazare", "bed.double.fill", "#64D2FF", 1),
            root("C0A7E600-0000-4000-8000-000000000802", "Bilete", "airplane.departure", "#64D2FF", 2),
        ]),
        root("C0A7E600-0000-4000-8000-000000000900", "Educație", "graduationcap.fill", "#5E5CE6", 9, [
            root("C0A7E600-0000-4000-8000-000000000901", "Cursuri", "book.closed.fill", "#5E5CE6", 1),
            root("C0A7E600-0000-4000-8000-000000000902", "Cărți", "books.vertical.fill", "#5E5CE6", 2),
        ]),
        root("C0A7E600-0000-4000-8000-000000001000", "Cadouri & donații", "gift.fill", "#FF6BD6", 10),
        root("C0A7E600-0000-4000-8000-000000001100", "Animale de companie", "pawprint.fill", "#A2FF00", 11),
        root("C0A7E600-0000-4000-8000-000000001200", "Altele", "ellipsis.circle.fill", "#8E8E93", 12),
    ]

    /// Toate categoriile aplatizate; părintele apare înaintea copiilor.
    public static var flattened: [(category: SeedCategory, parentID: UUID?)] {
        var result: [(category: SeedCategory, parentID: UUID?)] = []
        for parent in all {
            result.append((parent, nil))
            for child in parent.children { result.append((child, parent.id)) }
        }
        return result
    }

    /// Caută o categorie (rădăcină sau copil) după id.
    public static func category(id: UUID) -> SeedCategory? {
        for parent in all {
            if parent.id == id { return parent }
            if let c = parent.children.first(where: { $0.id == id }) { return c }
        }
        return nil
    }
}
