import Foundation

extension String {
    /// This ID, when an item can have it; `notFound` otherwise, so that nothing runs. `firebase` takes a blank one for
    /// none, and then lists or counts more than it should. It also splits lists at commas.
    ///
    /// `inAddress`: whether `firebase` puts it into an address or a filter as it is. With "..", "/", "&" or "*" in it, that
    /// would be something else's.
    func checkedID(inAddress: Bool = true) throws(Firebase.Error) -> String {
        // JavaScript also trims U+FEFF, which is one of the control characters here.
        let never = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
            .union(CharacterSet(charactersIn: inAddress ? #",/\?#&%*""# : ","))
        guard !isEmpty, unicodeScalars.first != "-", ![".", ".."].contains(self), rangeOfCharacter(from: never) == nil else {
            throw .notFound
        }
        return self
    }
}
