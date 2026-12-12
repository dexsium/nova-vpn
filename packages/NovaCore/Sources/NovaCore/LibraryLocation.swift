import Foundation

/// Never redirect a failed read of an existing library to a new empty archive.
public enum LibraryLocation: Equatable {
    case shared, local

    public static func choose(shared:URL?, local:URL) throws -> LibraryLocation {
        guard let shared else { return .local }
        if try exists(shared) { return .shared }
        return try exists(local) ? .local : .shared
    }

    private static func exists(_ file:URL) throws -> Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath:file.path)
            return true
        } catch CocoaError.fileReadNoSuchFile { return false }
        catch CocoaError.fileNoSuchFile { return false }
    }
}
