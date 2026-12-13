import Foundation
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}
func localizedCount(_ count: Int) -> String {
    String(format: L(count == 1 ? "%d item" : "%d items"), count)
}
