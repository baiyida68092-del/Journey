import CryptoKit
import Foundation
import ImageIO

nonisolated enum SystemPhotoArchiveError: Error {
    case sourceUnavailable
    case unsupportedOriginal
    case incompleteOriginal
}

nonisolated struct SystemPhotoOriginal: Codable, Sendable {
    enum Role: String, Codable, Sendable { case still, motion }

    let role: Role
    let name: String
}

actor SystemPhotoArchive {
    private struct StoredResource: Codable {
        let original: SystemPhotoOriginal
        let byteCount: Int
        let sha256: String
    }

    private struct Manifest: Codable {
        let photo: JourneyPhoto
        let resources: [StoredResource]
    }

    private static let directoryName = "SystemPhotos"
    private static let manifestName = "manifest.json"
    private let archiveRoot: URL?
    private var checkedStaging = false

    init(root: URL? = nil) {
        archiveRoot = root
    }

    func records() throws -> [JourneyPhoto] {
        let folder = try folder()
        let manager = FileManager.default
        guard manager.fileExists(atPath: folder.path) else { return [] }
        try clearAbandonedStaging(in: folder)
        let directories = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                          options: [.skipsHiddenFiles])
        return directories.compactMap { completeManifest(in: $0)?.photo }
    }

    /// A manifest and all required originals become visible together with one rename on the archive volume.
    func store(_ photo: JourneyPhoto,
               validateSource: @Sendable () throws -> Void = {},
               writeOriginals: @Sendable (URL) async throws -> [SystemPhotoOriginal]) async throws -> JourneyPhoto {
        try Task.checkCancellation()
        guard photo.systemAssetID != nil, photo.assignedJourneyID != nil, safeFileName(photo.id) else {
            throw SystemPhotoArchiveError.incompleteOriginal
        }
        let folder = try folder()
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try clearAbandonedStaging(in: folder)
        let destination = folder.appending(path: photo.id, directoryHint: .isDirectory)
        if let complete = completeManifest(in: destination) { return complete.photo }

        let staging = folder.appending(path: ".incoming-" + UUID().uuidString, directoryHint: .isDirectory)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }

        let originals = try await writeOriginals(staging)
        try Task.checkCancellation()
        guard let still = originals.first(where: { $0.role == .still }),
              originals.filter({ $0.role == .still }).count == 1,
              Set(originals.map(\.name)).count == originals.count,
              originals.filter({ $0.role == .motion }).count == (photo.isLivePhoto == true ? 1 : 0) else {
            throw SystemPhotoArchiveError.incompleteOriginal
        }
        let resources = try originals.map { original in
            guard safeFileName(original.name) else { throw SystemPhotoArchiveError.incompleteOriginal }
            let url = staging.appending(path: original.name)
            let (length, digest) = try fingerprint(url)
            return StoredResource(original: original, byteCount: length, sha256: digest)
        }

        let stillURL = staging.appending(path: still.name)
        guard let image = CGImageSourceCreateWithURL(stillURL as CFURL, nil), CGImageSourceGetCount(image) > 0 else {
            throw SystemPhotoArchiveError.incompleteOriginal
        }
        var saved = photo
        saved.filename = "\(Self.directoryName)/\(photo.id)/\(still.name)"
        saved.format = stillURL.pathExtension.uppercased()
        saved.hasHDR = photo.hasHDR == true
            || CGImageSourceCopyAuxiliaryDataInfoAtIndex(image, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
            || CGImageSourceCopyAuxiliaryDataInfoAtIndex(image, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil

        let manifest = Manifest(photo: saved, resources: resources)
        try JSONEncoder().encode(manifest).write(to: staging.appending(path: Self.manifestName), options: .atomic)
        try Task.checkCancellation()
        try validateSource()
        try Task.checkCancellation()
        if let complete = completeManifest(in: destination) { return complete.photo }
        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: staging)
        } else {
            try manager.moveItem(at: staging, to: destination)
        }
        return saved
    }

    private func folder() throws -> URL {
        try (archiveRoot ?? LocalPhotoArchive.defaultFolder()).appending(path: Self.directoryName,
                                                                       directoryHint: .isDirectory)
    }

    private func completeManifest(in folder: URL) -> Manifest? {
        let url = folder.appending(path: Self.manifestName)
        guard let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              manifest.photo.id == folder.lastPathComponent,
              let still = manifest.resources.first(where: { $0.original.role == .still }),
              manifest.photo.filename == "\(Self.directoryName)/\(manifest.photo.id)/\(still.original.name)",
              manifest.resources.filter({ $0.original.role == .still }).count == 1,
              manifest.resources.filter({ $0.original.role == .motion }).count == (manifest.photo.isLivePhoto == true ? 1 : 0)
        else { return nil }
        let written = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            ?? .distantPast
        let complete = manifest.resources.allSatisfy { resource in
            guard safeFileName(resource.original.name) else { return false }
            let file = folder.appending(path: resource.original.name)
            guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true, values.fileSize == resource.byteCount else { return false }
            // The initial fingerprint precedes the manifest. Recheck any resource modified since then.
            if let modified = values.contentModificationDate, modified <= written { return true }
            return (try? fingerprint(file).1) == resource.sha256
        }
        return complete ? manifest : nil
    }

    private func clearAbandonedStaging(in folder: URL) throws {
        guard !checkedStaging else { return }
        let manager = FileManager.default
        let entries = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        let namespace = ".incoming-"
        let cutoff = Date().addingTimeInterval(-3600)
        for url in entries where url.lastPathComponent.hasPrefix(namespace) {
            guard UUID(uuidString: String(url.lastPathComponent.dropFirst(namespace.count))) != nil,
                  let lastWrite = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  lastWrite < cutoff else { continue }
            try? manager.removeItem(at: url)
        }
        checkedStaging = true
    }

    private func safeFileName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && name == (name as NSString).lastPathComponent
    }

    private func fingerprint(_ url: URL) throws -> (Int, String) {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        var bytes = 0
        while let chunk = try file.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
            bytes += chunk.count
        }
        guard bytes > 0 else { throw SystemPhotoArchiveError.incompleteOriginal }
        return (bytes, hash.finalize().map { String(format: "%02x", $0) }.joined())
    }
}
