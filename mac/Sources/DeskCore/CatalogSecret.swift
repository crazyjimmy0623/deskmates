// Hand-written, next to the generated Catalog.swift (tools/deskart/gen-catalog.js rewrites that one).
// A "secret" item is never pulled and not listed until owned: it arrives through a secret name.
// The same list of names lives in src/shared/catalog.js (secretSkin) on the Windows side.
extension Catalog {
    /// The character a secret name brings along (yours, or a new resident's): the little knight answers to his game's name.
    public static func secretSkin(for name: String) -> String? {
        let key = name.lowercased().filter { !$0.isWhitespace }
        return ["數字地下城", "numberdungeon", "numericdungeon"].contains(key) ? "knight" : nil
    }

    /// How many things there are to collect: a secret one counts only once it is owned.
    public static func total(owned: [String]) -> Int {
        items.filter { $0.rarity != "secret" || owned.contains($0.id) }.count
    }
}
