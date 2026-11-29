import Foundation

/// Alegere stabilă a culorii din paletă pentru o categorie.
public enum CategoryPalette {
    /// Index stabil în `0..<count` (FNV-1a pe cei 16 octeți ai UUID-ului; independent de `hashValue`).
    public static func index(for id: UUID, count: Int) -> Int {
        precondition(count > 0, "count trebuie să fie > 0")
        var hash: UInt64 = 0xcbf29ce484222325
        withUnsafeBytes(of: id.uuid) { bytes in
            for byte in bytes {
                hash ^= UInt64(byte)
                hash = hash &* 0x100000001b3
            }
        }
        return Int(hash % UInt64(count))
    }
}
