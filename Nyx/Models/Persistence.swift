import Foundation
import SwiftData

/// The current models. Views and services name these; the versions below say how they came to be.
typealias SavedPark=NyxSchemaV3.SavedPark
typealias JournalEntry=NyxSchemaV3.JournalEntry
typealias JournalPhoto=NyxSchemaV3.JournalPhoto
typealias SavedSpot=NyxSchemaV3.SavedSpot
typealias JournalCover=NyxSchemaV3.JournalCover

/// The store exactly as 1.1 (7) shipped it, unversioned at the time: saved parks, and journal
/// entries with their photos as one array. Never change these classes; a change belongs in a new
/// version with a migration stage.
nonisolated enum NyxSchemaV0: VersionedSchema {
    static let versionIdentifier=Schema.Version(1,0,0)
    static var models: [any PersistentModel.Type] { [SavedPark.self, JournalEntry.self] }
    @Model nonisolated final class SavedPark {
        @Attribute(.unique) var parkID: String
        var savedAt: Date
        init(parkID: String) { self.parkID=parkID; savedAt = .now }
    }
    @Model nonisolated final class JournalEntry {
        var id: UUID
        var date: Date
        var parkID: String
        var observedBortle: Int
        var notes: String
        @Attribute(.externalStorage) var photos: [Data]
        var thumbnail: Data? = nil
        init(date: Date, parkID: String, observedBortle: Int = 3, notes: String = "", photos: [Data] = []) {
            id=UUID(); self.date=date; self.parkID=parkID; self.observedBortle=observedBortle; self.notes=notes; self.photos=photos
        }
    }
}
/// Each journal photo becomes its own record, stored outside the database, so opening an entry
/// loads only the photos on screen, and each can carry a description for VoiceOver.
nonisolated enum NyxSchemaV1: VersionedSchema {
    static let versionIdentifier=Schema.Version(2,0,0)
    static var models: [any PersistentModel.Type] { [SavedPark.self, JournalEntry.self, JournalPhoto.self] }
    @Model nonisolated final class SavedPark {
        @Attribute(.unique) var parkID: String
        var savedAt: Date
        init(parkID: String) { self.parkID=parkID; savedAt = .now }
    }
    @Model nonisolated final class JournalEntry {
        var id: UUID
        var date: Date
        var parkID: String
        var observedBortle: Int
        var notes: String
        /// In no particular order as stored; `orderedPhotos` reads them in the order they were added.
        @Relationship(deleteRule: .cascade, inverse: \JournalPhoto.entry) var photoItems: [JournalPhoto] = []
        /// A small JPEG of the first photo, so the journal list never loads full photos.
        var thumbnail: Data? = nil
        init(date: Date, parkID: String, observedBortle: Int = 3, notes: String = "", photos: [Data] = []) {
            id=UUID(); self.date=date; self.parkID=parkID; self.observedBortle=observedBortle; self.notes=notes
            if !photos.isEmpty { photoItems=photos.enumerated().map { JournalPhoto(index: $0.offset, data: $0.element) } }
        }
        var orderedPhotos: [JournalPhoto] { photoItems.sorted { $0.index<$1.index } }
        /// The photos' data in order. Setting it keeps each photo that is still there (and its
        /// description), adds new ones and deletes the ones removed.
        var photos: [Data] {
            get { orderedPhotos.map(\.data) }
            set {
                var pool=photoItems, next: [JournalPhoto]=[]
                for (index, data) in newValue.enumerated() {
                    if let match=pool.firstIndex(where: { $0.data == data }) {
                        let photo=pool.remove(at: match); photo.index=index; next.append(photo)
                    } else { next.append(JournalPhoto(index: index, data: data)) }
                }
                photoItems=next
                if let modelContext { for photo in pool { modelContext.delete(photo) } }
            }
        }
    }
    @Model nonisolated final class JournalPhoto {
        /// Position within its entry.
        var index: Int
        @Attribute(.externalStorage) var data: Data
        /// A description for VoiceOver, written by the person.
        var altText: String?
        var entry: JournalEntry?
        init(index: Int, data: Data, altText: String? = nil) { self.index=index; self.data=data; self.altText=altText }
    }
}
/// Adds saved spots. Every other model is V1's, unchanged; a model is copied here so each
/// version names its own classes, as SwiftData's migrations expect.
nonisolated enum NyxSchemaV2: VersionedSchema {
    static let versionIdentifier=Schema.Version(3,0,0)
    static var models: [any PersistentModel.Type] { [SavedPark.self, JournalEntry.self, JournalPhoto.self, SavedSpot.self] }
    @Model nonisolated final class SavedPark {
        @Attribute(.unique) var parkID: String
        var savedAt: Date
        init(parkID: String) { self.parkID=parkID; savedAt = .now }
    }
    @Model nonisolated final class JournalEntry {
        var id: UUID
        var date: Date
        var parkID: String
        var observedBortle: Int
        var notes: String
        /// In no particular order as stored; `orderedPhotos` reads them in the order they were added.
        @Relationship(deleteRule: .cascade, inverse: \JournalPhoto.entry) var photoItems: [JournalPhoto] = []
        /// A small JPEG of the first photo, so the journal list never loads full photos.
        var thumbnail: Data? = nil
        init(date: Date, parkID: String, observedBortle: Int = 3, notes: String = "", photos: [Data] = []) {
            id=UUID(); self.date=date; self.parkID=parkID; self.observedBortle=observedBortle; self.notes=notes
            if !photos.isEmpty { photoItems=photos.enumerated().map { JournalPhoto(index: $0.offset, data: $0.element) } }
        }
        var orderedPhotos: [JournalPhoto] { photoItems.sorted { $0.index<$1.index } }
        /// The photos' data in order. Setting it keeps each photo that is still there (and its
        /// description), adds new ones and deletes the ones removed.
        var photos: [Data] {
            get { orderedPhotos.map(\.data) }
            set {
                var pool=photoItems, next: [JournalPhoto]=[]
                for (index, data) in newValue.enumerated() {
                    if let match=pool.firstIndex(where: { $0.data == data }) {
                        let photo=pool.remove(at: match); photo.index=index; next.append(photo)
                    } else { next.append(JournalPhoto(index: index, data: data)) }
                }
                photoItems=next
                if let modelContext { for photo in pool { modelContext.delete(photo) } }
            }
        }
    }
    @Model nonisolated final class JournalPhoto {
        /// Position within its entry.
        var index: Int
        @Attribute(.externalStorage) var data: Data
        /// A description for VoiceOver, written by the person.
        var altText: String?
        var entry: JournalEntry?
        init(index: Int, data: Data, altText: String? = nil) { self.index=index; self.data=data; self.altText=altText }
    }
    /// A place the person saved themselves: from where they stand,
    /// typed coordinates or a pin. Scored, forecast and followed like a park (`Place(spot:)`).
    /// While it is saved, a `SavedPark` row with the same id puts it beside the saved parks, so
    /// reminders, the widgets, the watch and Plan include it with no change of their own; unsaving
    /// removes that row only, and deleting the spot removes both (`SavedSpots`).
    @Model nonisolated final class SavedSpot {
        /// `pin:` and a lowercase UUID (`PlaceIDText`).
        @Attribute(.unique) var id: String
        var name: String
        /// Exactly where it was saved. Only the forecast request rounds them (to 0.1°, `SpotForecast`).
        var latitude: Double
        var longitude: Double
        /// IANA zone, from the nearest bundled place when it was saved.
        var timeZoneID: String
        /// ISO 3166-1 alpha-2, from the nearest bundled place; empty when none was known.
        var countryCode: String
        /// The first-level region as `Place.region` writes it, from the nearest bundled place.
        var region: String
        var createdAt: Date
        /// The person's own words about the spot ("north pullout, gate locks at 10").
        var note: String?
        init(id: String = SavedSpot.newID(), name: String, latitude: Double, longitude: Double, timeZoneID: String,
             countryCode: String, region: String, createdAt: Date = .now, note: String? = nil) {
            self.id=id; self.name=name; self.latitude=latitude; self.longitude=longitude; self.timeZoneID=timeZoneID
            self.countryCode=countryCode; self.region=region; self.createdAt=createdAt; self.note=note
        }
        static func newID() -> String { Park.spotPrefix+UUID().uuidString.lowercased() }
    }
}
/// Moves each card's thumbnail out of its entry's row into a record of its own, kept outside the
/// database: the journal list and `MomentsWatcher` read every entry, and with it every thumbnail.
/// The other models are V2's, unchanged.
nonisolated enum NyxSchemaV3: VersionedSchema {
    static let versionIdentifier=Schema.Version(4,0,0)
    static var models: [any PersistentModel.Type] { [SavedPark.self, JournalEntry.self, JournalPhoto.self, SavedSpot.self, JournalCover.self] }
    @Model nonisolated final class SavedPark {
        @Attribute(.unique) var parkID: String
        var savedAt: Date
        init(parkID: String) { self.parkID=parkID; savedAt = .now }
    }
    @Model nonisolated final class JournalEntry {
        var id: UUID
        var date: Date
        var parkID: String
        var observedBortle: Int
        var notes: String
        /// In no particular order as stored; `orderedPhotos` reads them in the order they were added.
        @Relationship(deleteRule: .cascade, inverse: \JournalPhoto.entry) var photoItems: [JournalPhoto] = []
        /// The card's thumbnail where V2 kept it, in the entry's own row. The store empties it into
        /// `cover` as it opens (`JournalCovers.move`); read only while that move has not run.
        @Attribute(originalName: "thumbnail") var legacyThumbnail: Data? = nil
        /// A small JPEG of the first photo, so the journal list never loads full photos, in a record
        /// of its own so listing the journal loads none of these either. Written only by `setThumbnail`.
        @Relationship(deleteRule: .cascade, inverse: \JournalCover.entry) var cover: JournalCover? = nil
        init(date: Date, parkID: String, observedBortle: Int = 3, notes: String = "", photos: [Data] = []) {
            id=UUID(); self.date=date; self.parkID=parkID; self.observedBortle=observedBortle; self.notes=notes
            if !photos.isEmpty { photoItems=photos.enumerated().map { JournalPhoto(index: $0.offset, data: $0.element) } }
        }
        var orderedPhotos: [JournalPhoto] { photoItems.sorted { $0.index<$1.index } }
        /// The photos' data in order. Setting it keeps each photo that is still there (and its
        /// description), adds new ones and deletes the ones removed.
        var photos: [Data] {
            get { orderedPhotos.map(\.data) }
            set {
                var pool=photoItems, next: [JournalPhoto]=[]
                for (index, data) in newValue.enumerated() {
                    if let match=pool.firstIndex(where: { $0.data == data }) {
                        let photo=pool.remove(at: match); photo.index=index; next.append(photo)
                    } else { next.append(JournalPhoto(index: index, data: data)) }
                }
                photoItems=next
                if let modelContext { for photo in pool { modelContext.delete(photo) } }
            }
        }
        /// The one way a card's thumbnail is written: the old cover is deleted (its file outside the
        /// store with it), a new one holds `data`, and the V2 column is emptied. A cover replaced or
        /// cleared without being deleted would stay behind, belonging to no entry. The same picture
        /// keeps the cover it has (a night whose words alone changed), so no file is written again
        /// and its card keeps the picture it has drawn.
        func setThumbnail(_ data: Data?, in context: ModelContext) {
            let old=cover
            legacyThumbnail=nil
            if let data, let old, old.data == data { return }
            if let data {
                let new=JournalCover(data: data)
                context.insert(new)
                cover=new
            } else { cover=nil }
            if let old { context.delete(old) }
        }
    }
    @Model nonisolated final class JournalPhoto {
        /// Position within its entry.
        var index: Int
        @Attribute(.externalStorage) var data: Data
        /// A description for VoiceOver, written by the person.
        var altText: String?
        var entry: JournalEntry?
        init(index: Int, data: Data, altText: String? = nil) { self.index=index; self.data=data; self.altText=altText }
    }
    /// A place the person saved themselves: from where they stand,
    /// typed coordinates or a pin. Scored, forecast and followed like a park (`Place(spot:)`).
    /// While it is saved, a `SavedPark` row with the same id puts it beside the saved parks, so
    /// reminders, the widgets, the watch and Plan include it with no change of their own; unsaving
    /// removes that row only, and deleting the spot removes both (`SavedSpots`).
    @Model nonisolated final class SavedSpot {
        /// `pin:` and a lowercase UUID (`PlaceIDText`).
        @Attribute(.unique) var id: String
        var name: String
        /// Exactly where it was saved. Only the forecast request rounds them (to 0.1°, `SpotForecast`).
        var latitude: Double
        var longitude: Double
        /// IANA zone, from the nearest bundled place when it was saved.
        var timeZoneID: String
        /// ISO 3166-1 alpha-2, from the nearest bundled place; empty when none was known.
        var countryCode: String
        /// The first-level region as `Place.region` writes it, from the nearest bundled place.
        var region: String
        var createdAt: Date
        /// The person's own words about the spot ("north pullout, gate locks at 10").
        var note: String?
        init(id: String = SavedSpot.newID(), name: String, latitude: Double, longitude: Double, timeZoneID: String,
             countryCode: String, region: String, createdAt: Date = .now, note: String? = nil) {
            self.id=id; self.name=name; self.latitude=latitude; self.longitude=longitude; self.timeZoneID=timeZoneID
            self.countryCode=countryCode; self.region=region; self.createdAt=createdAt; self.note=note
        }
        static func newID() -> String { Park.spotPrefix+UUID().uuidString.lowercased() }
    }
    /// A journal card's thumbnail, kept outside the database.
    @Model nonisolated final class JournalCover {
        @Attribute(.externalStorage) var data: Data
        var entry: JournalEntry?
        init(data: Data) { self.data=data }
    }
}
/// V0 → V1 moves each entry's photo array into photo records. SwiftData cannot read the old
/// photos and write the new records in one context, so they wait on disk in between: written
/// before the store changes, attached after, and removed only once saved. If the app stops between
/// the two, `JournalMigration.recover` finishes the move on the next launch.
/// V2 → V3 only renames the thumbnail column and adds the cover records, in place; the thumbnails
/// themselves move into covers once the store is open (`JournalCovers.move`), a batch at a time.
nonisolated enum NyxMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [NyxSchemaV0.self, NyxSchemaV1.self, NyxSchemaV2.self, NyxSchemaV3.self] }
    static var stages: [MigrationStage] {
        [.custom(fromVersion: NyxSchemaV0.self, toVersion: NyxSchemaV1.self,
                 willMigrate: { context in try JournalMigration.stash(context) },
                 didMigrate: { context in try JournalMigration.restore(context) }),
         // V1 → V2 only adds a model (saved spots): nothing existing changes, so SwiftData's lightweight migration does it.
         .lightweight(fromVersion: NyxSchemaV1.self, toVersion: NyxSchemaV2.self),
         // V2 → V3 renames a column and adds a model: SwiftData's lightweight migration does it, and nothing is copied.
         .lightweight(fromVersion: NyxSchemaV2.self, toVersion: NyxSchemaV3.self)]
    }
}
nonisolated enum JournalMigration {
    enum MigrationError: Error { case notEnoughSpace }
    /// Free space the move leaves untouched beyond the photo copies, so it never fills the device.
    static let headroom: Int64=100_000_000
    /// Where the photos wait between the two stages: the app's own Application Support (not the App
    /// Group container the store lives in, `JournalStore.open`), unless a test names its own folder for
    /// the work it runs (`$folderOverride.withValue`), so tests never touch the app's.
    static var folder: URL? {
        folderOverride ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("JournalMigration", isDirectory: true)
    }
    /// Tests only: the stash folder, for the task that sets it. Nil, the app's.
    @TaskLocal static var folderOverride: URL?
    /// Tests only: the space to leave free instead of `headroom`, for the task that sets it.
    @TaskLocal static var headroomOverride: Int64?
    /// Copies every V0 entry's photos to `folder/<entry id>/<index>`. The copies take as much space
    /// as the photos, so the move does not start without that room: SwiftData changes the store only
    /// after `willMigrate` returns, so throwing here leaves the file exactly as build 7 wrote it. The
    /// journal then opens as unavailable for this launch, and the move is tried again on the next.
    static func stash(_ context: ModelContext) throws {
        guard let folder else { return }
        let manager=FileManager.default
        // The store is still V0 here, so anything already in the folder is from a move that never finished its first half.
        try? manager.removeItem(at: folder)
        if let store=context.container.configurations.first?.url, !hasRoom(forStoreAt: store) { throw MigrationError.notEnoughSpace }
        do {
            for entry in try context.fetch(FetchDescriptor<NyxSchemaV0.JournalEntry>()) where !entry.photos.isEmpty {
                let place=folder.appendingPathComponent(entry.id.uuidString, isDirectory: true)
                try manager.createDirectory(at: place, withIntermediateDirectories: true)
                for (index, data) in entry.photos.enumerated() { try data.write(to: place.appendingPathComponent(String(index)), options: .atomic) }
            }
        } catch {
            // A half-written stash only takes space; the photos are still in the unchanged store.
            try? manager.removeItem(at: folder)
            throw error
        }
    }
    /// True when the store's volume has room for a copy of everything the store holds, plus
    /// `headroom`. An unreadable capacity counts as room, as before the check existed.
    static func hasRoom(forStoreAt url: URL) -> Bool {
        guard let available=try? url.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage else { return true }
        return available >= footprint(ofStoreAt: url)+(headroomOverride ?? headroom)
    }
    /// The bytes the store takes: the database, its write-ahead files, and the folder of records
    /// kept outside it (`.<name>_SUPPORT`, where external-storage photos live). An upper bound on the photos.
    static func footprint(ofStoreAt url: URL) -> Int64 {
        let manager=FileManager.default, folder=url.deletingLastPathComponent(), name=url.lastPathComponent
        let support="."+url.deletingPathExtension().lastPathComponent+"_SUPPORT"
        func size(_ file: URL) -> Int64 {
            guard let values=try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), values.isRegularFile == true else { return 0 }
            return Int64(values.fileSize ?? 0)
        }
        var total=[name, name+"-wal", name+"-shm"].reduce(Int64(0)) { $0+size(folder.appendingPathComponent($1)) }
        if let files=manager.enumerator(at: folder.appendingPathComponent(support, isDirectory: true), includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) {
            for case let file as URL in files { total+=size(file) }
        }
        return total
    }
    /// Attaches stashed photos to their V1 entries, saves, then removes the stash (the V0 → V1 stage).
    static func restore(_ context: ModelContext) throws {
        guard let folder, FileManager.default.fileExists(atPath: folder.path) else { return }
        let entries=try context.fetch(FetchDescriptor<NyxSchemaV1.JournalEntry>()).map { entry in
            Stashed(id: entry.id, empty: entry.photoItems.isEmpty) { index, data in
                let photo=NyxSchemaV1.JournalPhoto(index: index, data: data)
                context.insert(photo)
                photo.entry=entry
            }
        }
        try attach(entries, from: folder, context: context)
    }
    /// The same with the current models: a store moved to V1 by an earlier version whose second
    /// half never ran has since been opened as the current version, so its entries are read as such.
    static func restoreCurrent(_ context: ModelContext) throws {
        guard let folder, FileManager.default.fileExists(atPath: folder.path) else { return }
        let entries=try context.fetch(FetchDescriptor<JournalEntry>()).map { entry in
            Stashed(id: entry.id, empty: entry.photoItems.isEmpty) { index, data in
                let photo=JournalPhoto(index: index, data: data)
                context.insert(photo)
                photo.entry=entry
            }
        }
        try attach(entries, from: folder, context: context)
    }
    /// An entry a stashed photo may belong to, whichever version's class it is.
    private struct Stashed {
        let id: UUID
        let empty: Bool
        let add: (Int, Data) -> Void
    }
    private static func attach(_ entries: [Stashed], from folder: URL, context: ModelContext) throws {
        let manager=FileManager.default
        let names=(try? manager.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names {
            guard let id=UUID(uuidString: name), let entry=entries.first(where: { $0.id == id }), entry.empty else { continue }
            let place=folder.appendingPathComponent(name, isDirectory: true)
            let files=((try? manager.contentsOfDirectory(atPath: place.path)) ?? []).compactMap { Int($0) }.sorted()
            for index in files { entry.add(index, try Data(contentsOf: place.appendingPathComponent(String(index)))) }
        }
        try context.save()
        try manager.removeItem(at: folder)
    }
    /// A move interrupted between the two stages finishes here, on the store as it now opens.
    static func recover(_ container: ModelContainer) {
        guard let folder, FileManager.default.fileExists(atPath: folder.path) else { return }
        try? restoreCurrent(ModelContext(container))
    }
}
/// Opens the journal's store. When it cannot be opened, Nyx runs with an empty store in memory and
/// says so on the Journal tab only: Tonight, Parks and Calendar never depend on it, and the file
/// on disk is left exactly as it is for a later version to open. Nothing may be written to that
/// stand-in: a journal entry or saved park kept there would be gone on the next launch, so every
/// writer checks `failed` (`PlanModel.journalUnavailable`, `JournalAccess.unavailable`), and the saved
/// parks it reads as empty never reach the widget, the watch or reminders (`SavedSkySync`).
/// `shortOfSpace` says the device is too full for the store (or its one-time move) to be trusted to open.
/// The file is where SwiftData puts it by default, which for an app in an App Group is the group's
/// container, not the app's own: Library/Application Support/default.store there, with its -wal and
/// -shm and the `.default_SUPPORT` folder of photos and covers kept outside it. Only this app opens it
/// (no widget, watch or Vision Pro target compiles this file). It stays where it is: moving people's
/// journals somewhere else would buy nothing and could lose them.
@MainActor enum JournalStore {
    static func open(inMemory: Bool, url: URL? = nil) -> (container: ModelContainer?, failed: Bool, shortOfSpace: Bool) {
        let schema=Schema(versionedSchema: NyxSchemaV3.self)
        // `.none`, not the default `.automatic`: an iCloud capability added later must not start syncing the journal.
        let configuration=url.map { ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: .none) } ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        do {
            let container=try ModelContainer(for: schema, migrationPlan: NyxMigrationPlan.self, configurations: configuration)
            if !inMemory { JournalMigration.recover(container); JournalCovers.move(container) }
            return (container, false, false)
        } catch {
            let memory=try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
            return (memory, true, !inMemory && !JournalMigration.hasRoom(forStoreAt: configuration.url))
        }
    }
}
/// Empties V2's thumbnail column into cover records, 25 entries a save, as the store opens. Each
/// batch is all or nothing. One that cannot be saved (a full device) stops the move without failing
/// the open: the rest keep their thumbnails where they were, still shown (`JournalCovers.picture`),
/// and move on a later launch. Run again, it moves nothing twice; a cover already there is kept.
nonisolated enum JournalCovers {
    static let batch=25
    /// Tests only: the most batches one move saves, for the task that sets it. Nil, no limit.
    @TaskLocal static var batchLimit: Int?
    /// The number of entries moved.
    @discardableResult static func move(_ container: ModelContainer) -> Int {
        let waiting=#Predicate<JournalEntry> { $0.legacyThumbnail != nil }
        guard let total=try? ModelContext(container).fetchCount(FetchDescriptor(predicate: waiting)), total>0 else { return 0 }
        var descriptor=FetchDescriptor(predicate: waiting)
        descriptor.fetchLimit=batch
        var moved=0
        // Never more batches than the rows waiting, whatever a save reports.
        for done in 0..<(total+batch-1)/batch {
            if let batchLimit, done>=batchLimit { break }
            let context=ModelContext(container)
            context.autosaveEnabled=false
            guard let rows=try? context.fetch(descriptor), !rows.isEmpty else { break }
            for entry in rows {
                if entry.cover == nil, let data=entry.legacyThumbnail, !data.isEmpty {
                    let cover=JournalCover(data: data)
                    context.insert(cover)
                    entry.cover=cover
                }
                entry.legacyThumbnail=nil
            }
            do { try context.save() } catch { context.rollback(); break }
            moved+=rows.count
        }
        return moved
    }
    /// What a journal card shows: its cover, read by id off the main thread (`data`), or the
    /// thumbnail still in the entry's row while the move has not run.
    enum Picture: Equatable {
        case cover(PersistentIdentifier)
        case inRow(Data)
    }
    static func picture(of entry: JournalEntry) -> Picture? {
        if let cover=entry.cover { return .cover(cover.persistentModelID) }
        return entry.legacyThumbnail.flatMap { $0.isEmpty ? nil : .inRow($0) }
    }
    /// A cover's bytes, read in a context of its own that lets them go, copied out of the store's
    /// file; nil when the cover is gone (its entry deleted, or its photo changed, since a card asked).
    /// Fetched by id, never looked up with `model(for:)`, which stops the app on a deleted record.
    static func data(_ id: PersistentIdentifier, in container: ModelContainer) -> Data? {
        var descriptor=FetchDescriptor<JournalCover>(predicate: #Predicate { $0.persistentModelID == id })
        descriptor.fetchLimit=1
        guard let cover=try? ModelContext(container).fetch(descriptor).first else { return nil }
        return cover.data.withUnsafeBytes { Data($0) }
    }
}
nonisolated extension JournalEntry {
    /// The `id` of the entry stored under `persistentID`, read in a context of its own that lets it go;
    /// nil when the entry is gone (deleted since its identifier was read). Fetched by id, as a cover is
    /// (`JournalCovers.data`), so a deleted entry reads as nothing instead of stopping the app.
    static func id(of persistentID: PersistentIdentifier, in container: ModelContainer) -> UUID? {
        var descriptor=FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.persistentModelID == persistentID })
        descriptor.fetchLimit=1
        let context=ModelContext(container)
        return withExtendedLifetime(context) { try? context.fetch(descriptor).first?.id }
    }
}
