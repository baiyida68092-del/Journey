import CoreGraphics
import CoreImage
import CoreLocation
import CryptoKit
import Foundation
import ImageIO
import Observation
import Photos
import Synchronization
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

nonisolated struct SystemPhotoSnapshot: Sendable {
    let journeys: [Journey]
    let favorites: Set<String>
}

nonisolated struct SystemPhotoAlbum: Identifiable, Sendable {
    let id: String
    let title: String
}

private nonisolated struct SystemPhotoScan: Sendable {
    var photos: [JourneyPhoto] = []
    var favorites: Set<String> = []
    var albums: [SystemPhotoAlbum] = []
    var albumAssetIDs: Set<String> = []
}

nonisolated struct JourneyScanProgress: Equatable, Sendable {
    var completed = 0
    var total = 0
    var unavailable = 0

    var fraction: Double? { total > 0 ? Double(completed) / Double(total) : nil }
}

@MainActor @Observable
final class SystemPhotoLibrary {
    private(set) var authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    private(set) var isIndexing = false
    private(set) var progress = JourneyScanProgress()
    private(set) var scannedCount: Int?
    private(set) var archiveAlbums: [SystemPhotoAlbum] = []
    private(set) var archiveAlbumID = UserDefaults.standard.string(forKey: SystemPhotoLibrary.albumKey) ?? ""
    private(set) var isArchiving = false
    private(set) var archivedCount = 0
    private(set) var retryCount = 0
    private(set) var unsupportedCount = 0
    private(set) var archiveLoadFailed = false

    private static let albumKey = "journey.systemPhotos.archiveAlbum"
    @ObservationIgnored private let archive = SystemPhotoArchive()
    @ObservationIgnored private var archived: [JourneyPhoto] = []
    @ObservationIgnored private var index = SystemPhotoIndex()
    @ObservationIgnored private weak var library: JourneyLibrary?
    @ObservationIgnored private var observer: SystemPhotoChangeObserver?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var changeTask: Task<Void, Never>?
    @ObservationIgnored private var screeningTask: Task<Bool, Never>?
    @ObservationIgnored private var archiveTask: Task<Int, Never>?
    @ObservationIgnored private var needsRefresh = false
    private(set) var requestingAccess = false

    deinit {
        if let observer { PHPhotoLibrary.shared().unregisterChangeObserver(observer) }
        changeTask?.cancel()
        screeningTask?.cancel()
        archiveTask?.cancel()
    }

    func connect(using library: JourneyLibrary) async {
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
            guard !requestingAccess else { return }
            requestingAccess = true
            _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            requestingAccess = false
        }
        await refresh(using: library)
    }

    func selectArchiveAlbum(_ id: String, using library: JourneyLibrary) async {
        guard archiveAlbumID != id else { return }
        archiveAlbumID = id
        UserDefaults.standard.set(id, forKey: Self.albumKey)
        screeningTask?.cancel()
        archiveTask?.cancel()
        retryCount = 0
        unsupportedCount = 0
        needsRefresh = true
        await refresh(using: library)
    }

    func refresh(using library: JourneyLibrary) async {
        self.library = library
        let previousAuthorization = authorization
        guard updateAuthorization() else {
            await loadArchivedPhotos()
            let currentIndex = index
            _ = await currentIndex.organize(SystemPhotoScan(), archived: archived, protectedPhotoIDs: library.protectedPhotoIDs) { [weak self] photos, _ in
                guard let self else { return false }
                return await self.publishOffline(photos, index: currentIndex)
            }
            return
        }
        startObserving()

        if let refreshTask {
            needsRefresh = needsRefresh || authorization != previousAuthorization
            await refreshTask.value
            return
        }

        needsRefresh = true
        isIndexing = true
        let timeZone = indexingTimeZone()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.indexLibrary(timeZone: timeZone)
        }
        refreshTask = task
        await task.value
    }

    private func updateAuthorization() -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if authorization != status {
            authorization = status
            progress = JourneyScanProgress()
            scannedCount = nil
            library?.updateAlbumAssets([])
            index = SystemPhotoIndex()
            screeningTask?.cancel()
            if status != .authorized {
                archiveTask?.cancel()
                publishArchivedOnly()
            }
        }
        if !status.canReadSystemPhotos { archiveAlbums = [] }
        if !status.canReadSystemPhotos, let observer {
            PHPhotoLibrary.shared().unregisterChangeObserver(observer)
            self.observer = nil
            changeTask?.cancel()
        }
        return status.canReadSystemPhotos
    }

    private func startObserving() {
        guard observer == nil else { return }
        let observer = SystemPhotoChangeObserver { [weak self] change in
            Task { @MainActor in
                guard let self, self.observer != nil else { return }
                let readAccessChanged = PHPhotoLibrary.authorizationStatus(for: .readWrite) != self.authorization
                if readAccessChanged, !self.updateAuthorization() { return }
                let changes = await self.index.changes(for: change)
                if changes.library || changes.album || readAccessChanged {
                    self.screeningTask?.cancel()
                }
                if changes.album || (changes.library && self.authorization == .limited) {
                    self.archiveTask?.cancel()
                    if self.authorization == .limited {
                        self.library?.updateAlbumAssets([])
                        self.publishArchivedOnly()
                    }
                }
                if readAccessChanged || changes.library || changes.album {
                    self.scheduleChangeRefresh()
                }
            }
        }
        self.observer = observer
        PHPhotoLibrary.shared().register(observer)
    }

    private func scheduleChangeRefresh() {
        changeTask?.cancel()
        changeTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(450))
            } catch {
                return
            }
            guard let self, let library = self.library else { return }
            self.needsRefresh = true
            await self.refresh(using: library)
        }
    }

    private func indexLibrary(timeZone: TimeZone) async {
        defer {
            refreshTask = nil
            isIndexing = false
        }
        while needsRefresh, updateAuthorization() {
            needsRefresh = false
            isIndexing = true
            progress = JourneyScanProgress()
            let currentIndex = index
            let albumID = archiveAlbumID
            await loadArchivedPhotos()
            guard isCurrent(currentIndex, albumID: albumID) else { continue }
            let result = await currentIndex.scan(timeZone: timeZone, access: authorization, albumID: albumID)
            guard isCurrent(currentIndex, albumID: albumID) else { continue }
            guard let scan = result else { return }
            library?.updateAlbumAssets(scan.photos)
            scannedCount = scan.photos.count
            archiveAlbums = scan.albums
            retryCount = 0
            unsupportedCount = 0
            let existingArchive = archived
            let protectedPhotoIDs = library?.protectedPhotoIDs ?? []
            let task = Task { [weak self] in
                await currentIndex.organize(scan, archived: existingArchive, protectedPhotoIDs: protectedPhotoIDs,
                                            progress: { @MainActor [weak self] value in
                    guard let self, self.isCurrent(currentIndex, albumID: albumID), !Task.isCancelled else { return }
                    self.progress = value
                }) { [weak self] photos, archiveReady in
                    guard let self else { return false }
                    return await self.publishOrganized(photos, scan: scan, canArchive: archiveReady,
                                                       index: currentIndex, albumID: albumID)
                }
            }
            screeningTask = task
            let fullyScreened = await task.value
            screeningTask = nil
            isIndexing = false
            if fullyScreened, !task.isCancelled, isCurrent(currentIndex, albumID: albumID),
               authorization == .authorized {
                library?.migrateUnambiguousPhotoDayEdits()
            }
            if let archiveTask {
                let retries = await archiveTask.value
                self.archiveTask = nil
                isArchiving = false
                await loadArchivedPhotos()
                guard updateAuthorization() else {
                    publishArchivedOnly()
                    return
                }
                guard !task.isCancelled, isCurrent(currentIndex, albumID: albumID) else { continue }
                retryCount = retries
                let recognized = await currentIndex.recognizedPhotos()
                guard isCurrent(currentIndex, albumID: albumID) else { continue }
                let updated = SystemPhotoGrouping.plan(for: scan, recognized: recognized, archived: archived)
                library?.applySystemPhotos(updated.snapshot, isConnected: true)
            }
        }
    }

    private func publishOrganized(_ photos: [JourneyPhoto], scan: SystemPhotoScan, canArchive: Bool,
                                  index: SystemPhotoIndex, albumID: String) -> Bool {
        guard !Task.isCancelled, isCurrent(index, albumID: albumID) else { return false }
        let plan = SystemPhotoGrouping.plan(for: scan, recognized: photos, archived: archived)
        library?.applySystemPhotos(plan.snapshot, isConnected: true)
        guard canArchive, !plan.pending.isEmpty, !archiveLoadFailed, archiveTask == nil else { return true }

        isArchiving = true
        archiveTask = Task { [weak self] in
            guard let self else { return 0 }
            return await self.saveOriginals(plan.pending, albumID: albumID)
        }
        return true
    }

    private func isCurrent(_ expectedIndex: SystemPhotoIndex, albumID: String) -> Bool {
        guard updateAuthorization() else { return false }
        guard expectedIndex === index, albumID == archiveAlbumID else {
            needsRefresh = true
            return false
        }
        return true
    }

    private func loadArchivedPhotos() async {
        do {
            archived = try await archive.records()
            archivedCount = archived.count
            archiveLoadFailed = false
        } catch {
            archiveLoadFailed = true
        }
    }

    private func publishArchivedOnly() {
        let cache = JourneyPhotoScreeningCache.load()
        let verified = archived.filter {
            $0.isVerifiedJourneyPhoto == true && JourneyPhotoScreening.candidate($0) != nil
                && cache.verdict(for: $0) != .utility && !cache.isSuppressed($0)
        }
        let plan = SystemPhotoGrouping.plan(for: SystemPhotoScan(), recognized: verified, archived: archived)
        library?.applySystemPhotos(plan.snapshot, isConnected: authorization.canReadSystemPhotos)
    }

    private func publishOffline(_ photos: [JourneyPhoto], index: SystemPhotoIndex) -> Bool {
        guard !updateAuthorization(), self.index === index else { return false }
        let plan = SystemPhotoGrouping.plan(for: SystemPhotoScan(), recognized: photos, archived: archived)
        library?.applySystemPhotos(plan.snapshot, isConnected: false)
        return true
    }

    private func saveOriginals(_ photos: [JourneyPhoto], albumID: String) async -> Int {
        var failures = 0
        for (offset, photo) in photos.enumerated() {
            guard !Task.isCancelled, archiveAlbumID == albumID,
                  PHPhotoLibrary.authorizationStatus(for: .readWrite) == authorization,
                  let assetID = photo.systemAssetID else { return failures }
            do {
                _ = try await archive.store(photo, validateSource: {
                    try SystemPhotoImages.validateArchiveSource(id: assetID, albumID: albumID)
                }) { directory in
                    try await SystemPhotoImages.writeOriginals(id: assetID, albumID: albumID, in: directory)
                }
                archivedCount += 1
            } catch SystemPhotoArchiveError.unsupportedOriginal, SystemPhotoArchiveError.sourceUnavailable {
                unsupportedCount += 1
            } catch is CancellationError {
                return failures
            } catch let error as CocoaError where error.code == .fileWriteOutOfSpace {
                return failures + photos.count - offset
            } catch {
                failures += 1
            }
        }
        return failures
    }

    private func indexingTimeZone() -> TimeZone {
        let key = "journey.systemPhotos.timeZone"
        let defaults = UserDefaults.standard
        if let identifier = defaults.string(forKey: key), let zone = TimeZone(identifier: identifier) {
            return zone
        }
        // Match local dates at connection time and preserve day IDs when the device travels.
        let zone = TimeZone.current
        defaults.set(zone.identifier, forKey: key)
        return zone
    }
}

private nonisolated extension PHAuthorizationStatus {
    var canReadSystemPhotos: Bool { self == .authorized || self == .limited }
}

private nonisolated final class SystemPhotoChangeObserver: NSObject, PHPhotoLibraryChangeObserver, Sendable {
    private let didChange: @Sendable (PHChange) -> Void

    init(didChange: @escaping @Sendable (PHChange) -> Void) {
        self.didChange = didChange
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        didChange(changeInstance)
    }
}

private actor SystemPhotoIndex {
    private var observedAssets: PHFetchResult<PHAsset>?
    private var observedAlbums: PHFetchResult<PHAssetCollection>?
    private var observedAlbumMembers: PHFetchResult<PHAsset>?
    private var recognized: [JourneyPhoto] = []

    func recognizedPhotos() -> [JourneyPhoto] { recognized }

    func changes(for change: PHChange) -> (library: Bool, album: Bool) {
        let library = observedAssets.map { change.changeDetails(for: $0) != nil } ?? true
        let albums = observedAlbums.map { change.changeDetails(for: $0) != nil } ?? false
        let members = observedAlbumMembers.map { change.changeDetails(for: $0) != nil } ?? false
        return (library, albums || members)
    }

    func scan(timeZone: TimeZone, access: PHAuthorizationStatus, albumID: String) -> SystemPhotoScan? {
        guard access.canReadSystemPhotos,
              PHPhotoLibrary.authorizationStatus(for: .readWrite) == access else { return nil }
        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        options.includeAllBurstAssets = false
        options.prefetchAssetExtendedMetadata = true
        options.wantsIncrementalChangeDetails = false
        let assets = PHAsset.fetchAssets(with: .image, options: options)
        observedAssets = assets
        let grouping = SystemPhotoGrouping(timeZone: timeZone)
        var scan = SystemPhotoScan()
        let albums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        observedAlbums = albums
        observedAlbumMembers = nil
        for index in 0..<albums.count {
            let album = albums.object(at: index)
            scan.albums.append(SystemPhotoAlbum(id: album.localIdentifier, title: album.localizedTitle ?? "未命名相册"))
            if !albumID.isEmpty, album.localIdentifier == albumID {
                let contents = PHAsset.fetchAssets(in: album, options: options)
                observedAlbumMembers = contents
                for member in 0..<contents.count {
                    scan.albumAssetIDs.insert(contents.object(at: member).localIdentifier)
                }
            }
        }
        scan.albums.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        scan.photos.reserveCapacity(assets.count)

        for index in 0..<assets.count {
            if Task.isCancelled { return nil }
            autoreleasepool {
                let asset = assets.object(at: index)
                guard !asset.isHidden else { return }
                let assetID = asset.localIdentifier
                let id = SystemPhotoGrouping.photoID(for: assetID)
                let timestamp = asset.creationDate
                let capture = grouping.captureTime(for: timestamp)
                let subtype = asset.mediaSubtypes
                let screenshot = subtype.contains(.photoScreenshot)
                let position = asset.location.map(\.coordinate).flatMap { coordinate in
                    CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
                }
                let originalName = asset.extendedMetadata.originalFilename
                    .map { ($0 as NSString).deletingPathExtension }
                scan.photos.append(JourneyPhoto(
                    id: id,
                    name: originalName ?? (screenshot ? "截屏" : "照片"),
                    capturedDay: capture?.day,
                    width: asset.pixelWidth,
                    height: asset.pixelHeight,
                    hasHDR: subtype.contains(.photoHDR),
                    hasSpatial: subtype.contains(.spatialMedia),
                    hasDepth: subtype.contains(.photoDepthEffect),
                    lat: position?.latitude,
                    lon: position?.longitude,
                    capturedTimestamp: timestamp?.timeIntervalSince1970,
                    capturedClock: capture?.clock,
                    format: asset.contentType.preferredFilenameExtension?.uppercased(),
                    isScreenshot: screenshot || subtype.contains(.photoAnimation),
                    systemAssetID: assetID,
                    systemAssetVersion: asset.modificationDate?.timeIntervalSince1970,
                    isLivePhoto: subtype.contains(.photoLive),
                    isSystemFavorite: asset.isFavorite,
                    hasCameraCaptureMetadata: !subtype.intersection([.photoLive, .photoPanorama, .photoDepthEffect, .spatialMedia]).isEmpty
                ))
                if asset.isFavorite { scan.favorites.insert(id) }
            }
        }

        return scan
    }

    func organize(_ scan: SystemPhotoScan, archived: [JourneyPhoto], protectedPhotoIDs: Set<String>,
                  progress: @MainActor @Sendable (JourneyScanProgress) -> Void = { _ in },
                  publish: @Sendable ([JourneyPhoto], Bool) async -> Bool) async -> Bool {
        let originals = Dictionary(uniqueKeysWithValues: archived.map { ($0.id, $0) })
        let live = Dictionary(uniqueKeysWithValues: scan.photos.map { ($0.id, $0) })
        let metadata = (scan.photos + archived.filter { live[$0.id] == nil })
            .compactMap(JourneyPhotoScreening.candidate)
        let familiar = JourneyExperience.familiarPlace(in: metadata)
        let groups = JourneyPhotoScreening.qualifyingGroups(from: metadata, around: familiar, preliminary: true)
        let favorites = scan.favorites.union(protectedPhotoIDs)
        var cache = JourneyPhotoScreeningCache.load()
        var pendingWrites = 0
        defer { if pendingWrites > 0 && !Task.isCancelled { cache.save() } }
        var approved = originals.filter { id, record in
            guard JourneyPhotoScreening.candidate(record) != nil,
                  cache.verdict(for: record) != .utility, !cache.isSuppressed(record) else { return false }
            if let current = live[id] {
                guard current.systemAssetVersion == record.systemAssetVersion,
                      JourneyPhotoScreening.candidate(current) != nil else { return false }
            }
            return record.isVerifiedJourneyPhoto == true
                || (cache.verdict(for: record) == .photo && cache.journeyIDs[id] != nil)
        }
        let candidateByID = Dictionary(uniqueKeysWithValues: groups.joined().map { ($0.id, $0) })
        var carry = recognized.reduce(into: [String: JourneyPhoto]()) { result, photo in
            guard let candidate = candidateByID[photo.id], candidate.systemAssetVersion == photo.systemAssetVersion,
                  cache.verdict(for: candidate) == .photo else { return }
            result[photo.id] = photo
        }
        let initial = Array(approved.merging(carry) { approved, _ in approved }.values)
        guard await publish(initial, false), !Task.isCancelled else { return false }
        recognized = initial
        let prior = originals.compactMapValues(\.assignedJourneyID).merging(cache.journeyIDs) { _, cached in cached }
        let owners = Self.preferredOwners(for: groups, previous: prior)
        let prioritized = groups.filter { group in
            group.contains { photo in
                photo.systemAssetID.map(scan.albumAssetIDs.contains) == true
            }
        }
        let priorityIDs = Set(prioritized.compactMap { $0.first?.assignedJourneyID })
        let ordered = prioritized + groups.filter { !priorityIDs.contains($0.first?.assignedJourneyID ?? "") }
        var status = JourneyScanProgress(total: ordered.count)
        await progress(status)
        let localFolder = originals.isEmpty ? nil : try? LocalPhotoArchive.defaultFolder()
        var published = ContinuousClock.now
        var usedJourneyIDs = Set<String>()

        for (offset, group) in ordered.enumerated() {
            guard !Task.isCancelled else { return false }
            // Limit simultaneous thumbnails and Vision requests on a large library.
            for batch in stride(from: 0, to: group.count, by: 4) {
                let photos = group[batch..<min(batch + 4, group.count)].filter {
                    let verdict = cache.verdict(for: $0)
                    let visual = cache.visual(for: $0)
                    // Older indexes lack the subject needed for short sessions.
                    return verdict == nil || (verdict == .photo &&
                        (visual == nil || (group.count < 8 && visual?.subject == nil)))
                }
                let assessments = await withTaskGroup(of: (JourneyPhoto, JourneyPhotoScreening.Assessment?).self) { tasks in
                    for photo in photos {
                        let isLive = live[photo.id] != nil
                        let stored = originals[photo.id]
                        let mayReadStored = !isLive || stored?.systemAssetVersion == photo.systemAssetVersion
                        let still = mayReadStored ? stored?.imageURL(archiveFolder: localFolder) : nil
                        let asset = isLive ? photo.systemAssetID : nil
                        tasks.addTask {
                            (photo, await Self.inspect(photo, localFile: still, systemAssetID: asset))
                        }
                    }
                    var results: [(JourneyPhoto, JourneyPhotoScreening.Assessment)] = []
                    for await (photo, verdict) in tasks {
                        if let verdict { results.append((photo, verdict)) }
                    }
                    return results
                }
                for (photo, verdict) in assessments {
                    cache.record(verdict, for: photo)
                    pendingWrites += 1
                }
                if pendingWrites >= 64 {
                    cache.save()
                    pendingWrites = 0
                }
                guard !Task.isCancelled else { return false }
            }

            let qualified = group.compactMap { photo -> JourneyPhoto? in
                guard cache.verdict(for: photo) == .photo else { return nil }
                var photo = photo
                photo.visualEvidence = cache.visual(for: photo)
                return photo
            }
            let verifiedGroups = JourneyPhotoScreening.qualifyingGroups(from: qualified, around: familiar,
                                                                         favorites: favorites)
            let verifiedIDs = Set(verifiedGroups.joined().map(\.id))
            let finishedAssessments = group.allSatisfy { cache.verdict(for: $0) == .utility || cache.visual(for: $0) != nil }
            let childOwners = Self.preferredOwners(for: verifiedGroups, previous: prior)
            for photo in group {
                carry.removeValue(forKey: photo.id)
                if cache.verdict(for: photo) == .utility {
                    approved.removeValue(forKey: photo.id)
                } else if finishedAssessments && !verifiedIDs.contains(photo.id)
                            && (live[photo.id] != nil || !verifiedGroups.isEmpty) {
                    // Reconcile displayed membership while retaining the durable original.
                    approved.removeValue(forKey: photo.id)
                    if originals[photo.id] != nil, cache.setSuppressed(true, for: photo) { pendingWrites += 1 }
                }
            }
            for verified in verifiedGroups {
                guard let generatedID = verified.first?.assignedJourneyID else { continue }
                let overlap = Dictionary(grouping: verified.compactMap { prior[$0.id] }, by: { $0 })
                let previous = overlap.keys.filter { id in
                    owners[id] == group.first?.assignedJourneyID && childOwners[id] == generatedID
                        && !usedJourneyIDs.contains(id)
                }.sorted { left, right in
                    let a = overlap[left]?.count ?? 0
                    let b = overlap[right]?.count ?? 0
                    return a == b ? left < right : a > b
                }.first
                let preferred = previous ?? generatedID
                let belongsToAnotherGroup = previous == nil && owners[preferred] != nil
                    && (owners[preferred] != group.first?.assignedJourneyID || childOwners[preferred] != generatedID)
                let id = usedJourneyIDs.contains(preferred) || belongsToAnotherGroup
                    ? preferred + "-\(verified[0].id)" : preferred
                usedJourneyIDs.insert(id)
                for photo in verified {
                    var result = originals[photo.id] ?? photo
                    result.assignedJourneyID = id
                    result.isVerifiedJourneyPhoto = true
                    result.visualEvidence = photo.visualEvidence ?? result.visualEvidence
                    approved[photo.id] = result
                    if cache.setSuppressed(false, for: photo) { pendingWrites += 1 }
                    if cache.journeyIDs[photo.id] != id {
                        cache.journeyIDs[photo.id] = id
                        pendingWrites += 1
                    }
                }
            }
            status.completed = offset + 1
            status.unavailable += group.lazy.filter { cache.verdict(for: $0) == nil }.count
            let albumReady = !prioritized.isEmpty && offset + 1 == prioritized.count
            if offset == 0 || albumReady || offset + 1 == ordered.count || published.duration(to: .now) >= .seconds(2) {
                if pendingWrites > 0 {
                    cache.save()
                    pendingWrites = 0
                }
                await progress(status)
                let visible = Array(approved.merging(carry) { approved, _ in approved }.values)
                guard await publish(visible, albumReady) else { return false }
                recognized = visible
                published = .now
            }
        }
        return !Task.isCancelled && ordered.joined().allSatisfy { cache.verdict(for: $0) != nil }
    }

    private static func preferredOwners(for groups: [[JourneyPhoto]], previous: [String: String]) -> [String: String] {
        var owners: [String: (group: String, count: Int)] = [:]
        for group in groups {
            guard let id = group.first?.assignedJourneyID else { continue }
            let overlaps = Dictionary(grouping: group.compactMap { previous[$0.id] }, by: { $0 })
            for (old, matches) in overlaps {
                if let best = owners[old], best.count > matches.count || (best.count == matches.count && best.group < id) {
                    continue
                }
                owners[old] = (id, matches.count)
            }
        }
        return owners.mapValues(\.group)
    }

    @concurrent private static func inspect(_ photo: JourneyPhoto, localFile: URL?,
                                            systemAssetID: String?) async -> JourneyPhotoScreening.Assessment? {
        if let localFile, let image = PhotoSource.thumbnail(at: localFile, limit: 640) {
            return await JourneyPhotoScreening.assess(image, photo: photo)
        }
        guard let systemAssetID else { return nil }
        let fast = await SystemPhotoImages.thumbnail(id: systemAssetID, limit: 640, original: true, fast: true)
        let image: CGImage?
        let required = min(512, max(photo.width ?? 640, photo.height ?? 640))
        if let fast, max(fast.width, fast.height) >= required {
            image = fast
        } else {
            image = await SystemPhotoImages.thumbnail(id: systemAssetID, limit: 640, original: true)
        }
        guard let image, max(image.width, image.height) >= required else { return nil }
        return await JourneyPhotoScreening.assess(image, photo: photo)
    }
}

private nonisolated struct SystemPhotoPlan: Sendable {
    let snapshot: SystemPhotoSnapshot
    let pending: [JourneyPhoto]
}

private nonisolated struct SystemPhotoGrouping {
    private static let hex = Array("0123456789abcdef".utf8)
    private let formatter: DateFormatter

    init(timeZone: TimeZone) {
        formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
    }

    static func photoID(for assetID: String) -> String {
        let digest = SHA256.hash(data: Data(assetID.utf8))
        var bytes = Array("photos-".utf8)
        bytes.reserveCapacity(bytes.count + 2 * SHA256Digest.byteCount)
        for byte in digest {
            bytes.append(hex[Int(byte >> 4)])
            bytes.append(hex[Int(byte & 0x0f)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    func captureTime(for date: Date?) -> (day: String, clock: String)? {
        guard let date else { return nil }
        let text = formatter.string(from: date)
        return (String(text.prefix(10)), String(text.suffix(5)))
    }

    static func plan(for scan: SystemPhotoScan, recognized: [JourneyPhoto], archived: [JourneyPhoto]) -> SystemPhotoPlan {
        let archiveByID = Dictionary(uniqueKeysWithValues: archived.map { ($0.id, $0) })
        let selected = recognized.map { photo -> JourneyPhoto in
            guard var saved = archiveByID[photo.id] else { return photo }
            saved.assignedJourneyID = photo.assignedJourneyID
            saved.visualEvidence = photo.visualEvidence ?? saved.visualEvidence
            return saved
        }
        let pending = selected.filter { photo in
            photo.filename == nil && photo.systemAssetID.map(scan.albumAssetIDs.contains) == true
        }
        let journeys = JourneyClustering.buildLocalJourneys(from: selected, mapStops: places).sorted {
            $0.latestDay == $1.latestDay ? $0.id < $1.id : $0.latestDay > $1.latestDay
        }
        let visible = Set(scan.photos.map(\.id))
        let savedFavorites = selected.filter { !visible.contains($0.id) && $0.isSystemFavorite == true }
        let accepted = Set(selected.map(\.id))
        return SystemPhotoPlan(
            snapshot: SystemPhotoSnapshot(journeys: journeys,
                favorites: scan.favorites.intersection(accepted).union(savedFavorites.map(\.id))),
            pending: pending
        )
    }

    private struct LocationCell: Hashable {
        let x: Int
        let y: Int
        let z: Int

        init(_ coordinate: CLLocationCoordinate2D) {
            // 1 km Cartesian cells on the globe also work near the poles and antimeridian.
            let latitude = coordinate.latitude * .pi / 180
            let longitude = coordinate.longitude * .pi / 180
            let radius = 6_371.0
            x = Int((radius * cos(latitude) * cos(longitude)).rounded())
            y = Int((radius * cos(latitude) * sin(longitude)).rounded())
            z = Int((radius * sin(latitude)).rounded())
        }
    }

    private static func places(in photos: [JourneyPhoto]) -> [JourneySpot] {
        var cells: [LocationCell: Int] = [:]
        var places: [(coords: [Double], photoIDs: [String])] = []
        for photo in photos {
            guard let coordinate = photo.coordinate else { continue }
            let cell = LocationCell(coordinate)
            if let index = cells[cell] {
                places[index].photoIDs.append(photo.id)
            } else {
                cells[cell] = places.count
                places.append(([coordinate.latitude, coordinate.longitude], [photo.id]))
            }
        }
        return places.enumerated().map { index, place in
            JourneySpot(name: places.count == 1 ? "拍摄地点" : "拍摄地点 \(index + 1)",
                        coords: place.coords, photoIDs: place.photoIDs)
        }
    }
}

nonisolated enum SystemPhotoImages {
    static func validateArchiveSource(id: String, albumID: String) throws {
        _ = try assetForArchive(id: id, albumID: albumID)
    }

    private static func assetForArchive(id: String, albumID: String) throws -> PHAsset {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite).canReadSystemPhotos,
              let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil)
                .firstObject else { throw SystemPhotoArchiveError.sourceUnavailable }
        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        options.predicate = NSPredicate(format: "localIdentifier == %@", id)
        guard let asset = PHAsset.fetchAssets(in: album, options: options).firstObject,
              asset.mediaType == .image, !asset.isHidden else { throw SystemPhotoArchiveError.sourceUnavailable }
        return asset
    }

    @concurrent static func writeOriginals(id: String, albumID: String, in folder: URL) async throws -> [SystemPhotoOriginal] {
        let asset = try assetForArchive(id: id, albumID: albumID)
        let resources = PHAssetResource.assetResources(for: asset)
        guard let still = resources.first(where: { $0.type == .photo }),
              !resources.contains(where: { $0.type == .alternatePhoto }),
              [.jpeg, .heic, .heif].contains(where: { still.contentType.conforms(to: $0) }) else {
            throw SystemPhotoArchiveError.unsupportedOriginal
        }
        var originals: [(SystemPhotoOriginal.Role, PHAssetResource)] = [(.still, still)]
        if asset.mediaSubtypes.contains(.photoLive) {
            guard let motion = resources.first(where: { $0.type == .pairedVideo }) else {
                throw SystemPhotoArchiveError.incompleteOriginal
            }
            originals.append((.motion, motion))
        }

        var written: [SystemPhotoOriginal] = []
        for (role, resource) in originals {
            try Task.checkCancellation()
            try validateArchiveSource(id: id, albumID: albumID)
            let ext = resource.contentType.preferredFilenameExtension ?? (role == .motion ? "mov" : "heic")
            let name = "\(role.rawValue).\(ext)"
            try await download(resource, to: folder.appending(path: name))
            written.append(SystemPhotoOriginal(role: role, name: name))
        }
        return written
    }

    private static func download(_ resource: PHAssetResource, to url: URL) async throws {
        let writer = try SystemPhotoResourceWriter(url: url)
        defer { _ = writer.finish(error: nil) }
        let manager = PHAssetResourceManager.default()
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        let result = await SystemPhotoRequest<Result<Void, any Error>>().load(invalidID: PHInvalidAssetResourceDataRequestID) { complete in
            manager.requestData(for: resource, options: options) { data in
                writer.append(data)
            } completionHandler: { error in
                complete(writer.finish(error: error))
            }
        } cancel: { id in
            manager.cancelDataRequest(id)
        }
        try Task.checkCancellation()
        guard let result else { throw SystemPhotoArchiveError.incompleteOriginal }
        try result.get()
    }

    @concurrent static func thumbnail(id: String, limit: Int, allowNetwork: Bool = true,
                                      original: Bool = false, fast: Bool = false, hdr: Bool = false) async -> CGImage? {
        guard !Task.isCancelled, limit > 0, let asset = asset(for: id) else { return nil }
        let longest = max(asset.pixelWidth, asset.pixelHeight, 1)
        let scale = min(1, CGFloat(limit) / CGFloat(longest))
        let targetSize = CGSize(width: max(1, CGFloat(asset.pixelWidth) * scale),
                                height: max(1, CGFloat(asset.pixelHeight) * scale))
        let options = requestOptions(allowNetwork: allowNetwork)
        options.resizeMode = fast ? .fast : .exact
        if original { options.version = .original }
        if fast { options.deliveryMode = .fastFormat }
        if hdr {
            options.preferHDR = true
            options.targetHDRHeadroom = 2.2
        }
        let manager = PHImageManager.default()
        return await SystemPhotoRequest<CGImage>().load { complete in
            manager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFit, options: options) { image, info in
                guard isUsableImage(info, acceptsDegraded: fast), let image else {
                    complete(nil)
                    return
                }
                #if os(macOS)
                complete(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
                #else
                complete(orientedImage(image))
                #endif
            }
        } cancel: { id in
            manager.cancelImageRequest(id)
        }
    }

    static func data(id: String) async -> Data? {
        await imageData(id: id)?.data
    }

    @concurrent static func imageData(id: String) async -> (data: Data, orientation: CGImagePropertyOrientation)? {
        guard !Task.isCancelled, let asset = asset(for: id) else { return nil }
        let options = requestOptions(allowNetwork: true)
        let manager = PHImageManager.default()
        return await SystemPhotoRequest<(Data, CGImagePropertyOrientation)>().load { complete in
            manager.requestImageDataAndOrientation(for: asset, options: options) { data, _, orientation, info in
                guard isUsableImage(info), let data else {
                    complete(nil)
                    return
                }
                complete((data, orientation))
            }
        } cancel: { id in
            manager.cancelImageRequest(id)
        }
    }

    private static func asset(for id: String) -> PHAsset? {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite).canReadSystemPhotos else { return nil }
        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: options).firstObject,
              asset.mediaType == .image, !asset.isHidden else { return nil }
        return asset
    }

    private static func requestOptions(allowNetwork: Bool) -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.version = .current
        // High-quality delivery calls the handler once. Never cache a temporary degraded image.
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = allowNetwork
        return options
    }

    private static func isUsableImage(_ info: [AnyHashable: Any]?, acceptsDegraded: Bool = false) -> Bool {
        (info?[PHImageCancelledKey] as? Bool) != true
            && info?[PHImageErrorKey] == nil
            && (acceptsDegraded || (info?[PHImageResultIsDegradedKey] as? Bool) != true)
    }

    #if !os(macOS)
    private static let imageContext = CIContext()

    private static func orientedImage(_ image: UIImage) -> CGImage? {
        let orientation: CGImagePropertyOrientation
        switch image.imageOrientation {
        case .up: orientation = .up
        case .down: orientation = .down
        case .left: orientation = .left
        case .right: orientation = .right
        case .upMirrored: orientation = .upMirrored
        case .downMirrored: orientation = .downMirrored
        case .leftMirrored: orientation = .leftMirrored
        case .rightMirrored: orientation = .rightMirrored
        @unknown default: orientation = .up
        }
        if orientation == .up, let source = image.cgImage { return source }
        guard let source = image.ciImage ?? image.cgImage.map({ CIImage(cgImage: $0) }) else { return nil }
        return PhotoSource.orientedThumbnail(source, orientation: orientation, in: imageContext)
    }
    #endif
}

private nonisolated final class SystemPhotoResourceWriter: Sendable {
    private struct State {
        var file: FileHandle?
        var error: (any Error)?
    }

    private let state: Mutex<State>

    init(url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        state = Mutex(State(file: try FileHandle(forWritingTo: url)))
    }

    func append(_ data: Data) {
        state.withLock { state in
            guard state.error == nil, let file = state.file else { return }
            do {
                try file.write(contentsOf: data)
            } catch {
                state.error = error
            }
        }
    }

    func finish(error: (any Error)?) -> Result<Void, any Error> {
        state.withLock { state in
            defer { state.file = nil }
            do {
                try state.file?.close()
            } catch {
                if state.error == nil { state.error = error }
            }
            if let failure = state.error ?? error { return .failure(failure) }
            return .success(())
        }
    }
}

private nonisolated final class SystemPhotoRequest<Value: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<Value?, Never>?
        var requestID: PHImageRequestID?
        var finished = false
        var cancelled = false
    }

    private let state = Mutex(State())

    func load(invalidID: PHImageRequestID = PHInvalidImageRequestID,
              start: (@escaping @Sendable (Value?) -> Void) -> PHImageRequestID,
              cancel: @Sendable (PHImageRequestID) -> Void) async -> Value? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
                let shouldStart = state.withLock { state in
                    guard !state.finished else { return false }
                    state.continuation = continuation
                    return true
                }
                guard shouldStart else {
                    continuation.resume(returning: nil)
                    return
                }

                let id = start { [self] value in finish(with: value) }
                guard id != invalidID else {
                    finish(with: nil)
                    return
                }
                let shouldCancel = state.withLock { state in
                    if state.cancelled { return true }
                    if !state.finished { state.requestID = id }
                    return false
                }
                if shouldCancel { cancel(id) }
            }
        } onCancel: {
            let (continuation, id) = self.state.withLock { state -> (CheckedContinuation<Value?, Never>?, PHImageRequestID?) in
                guard !state.finished else { return (nil, nil) }
                state.finished = true
                state.cancelled = true
                let pending = (state.continuation, state.requestID)
                state.continuation = nil
                state.requestID = nil
                return pending
            }
            continuation?.resume(returning: nil)
            if let id { cancel(id) }
        }
    }

    private func finish(with value: Value?) {
        let continuation = state.withLock { state in
            state.finished = true
            let continuation = state.continuation
            state.continuation = nil
            state.requestID = nil
            return continuation
        }
        continuation?.resume(returning: value)
    }
}
