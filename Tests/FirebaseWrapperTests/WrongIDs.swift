/// Texts that no item has as its ID.
enum WrongIDs {
    /// `firebase` would take the blank ones for none, and one that starts with "-" for an option. It splits lists at commas.
    static let names = ["", " ", "\n", "\u{FEFF}", "a\u{0}", "-1", "a b", "a,b", ".."]
    /// The others would change the address or the filter that `firebase` puts an ID into.
    static let all = names + ["%2e%2e", "a/b", #"a\b"#, "a?b", "a#b", "a&b", "*", #"a"b"#]
}
