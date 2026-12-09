import Foundation

extension URL {
    nonisolated func isEqualOrDescendant(of ancestorURL: URL) -> Bool {
        let pathComponents = cachedStandardizedFileURL.pathComponents
        let ancestorPathComponents = ancestorURL.cachedStandardizedFileURL.pathComponents

        guard pathComponents.count >= ancestorPathComponents.count else { return false }
        return zip(pathComponents, ancestorPathComponents).allSatisfy(==)
    }
}
