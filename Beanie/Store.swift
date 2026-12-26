import CloudKit
import CoreData
import Observation
import OSLog

/// The log on this phone, kept in step with everyone who shares it through iCloud.
/// The parent who starts a log keeps it in their private database; invited people see it in their shared one.
@MainActor @Observable
final class Store {
    struct Toast: Equatable {
        let id = UUID()
        let message: String
    }

    static let cloudContainerID = "iCloud.com.merimerimeri.BeanieBaby"
    private static let logger = Logger(subsystem: "com.merimerimeri.BeanieBaby", category: "store")

    private(set) var babies: [Baby] = []
    /// Empty until somebody fills it in. Kept here because a change inside `Baby` doesn't redraw the screens.
    private(set) var babyName = ""
    private(set) var log = Log()
    /// Some moment today, kept current across midnight and time zones.
    private(set) var today = Date.now
    private(set) var toast: Toast?
    /// The invite that was just accepted and whose log is still arriving.
    private(set) var joining: (title: String, zone: CKRecordZone.ID)?
    /// First launch, while iCloud may still be handing back a log from another phone.
    private(set) var isCheckingCloud = false
    /// Goes up whenever anything changed, here or on another phone.
    private(set) var changes = 0
    private var hasAccount = true
    /// Kinds of sync that failed last time they ran.
    private var failedSyncs: Set<String> = []
    var problem: String?

    /// Who this phone logs as.
    var myName: String {
        didSet { defaults.set(myName, forKey: "myName") }
    }

    @ObservationIgnored let container: NSPersistentCloudKitContainer
    @ObservationIgnored private var privateStore: NSPersistentStore?
    @ObservationIgnored private var sharedStore: NSPersistentStore?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var undoAction: (() -> Void)?
    @ObservationIgnored private var observers: [Task<Void, Never>] = []
    @ObservationIgnored private var willReload = false
    private var chosenBabyID: UUID?

    private var context: NSManagedObjectContext { container.viewContext }

    private static let model: NSManagedObjectModel = {
        let url = Bundle(for: Baby.self).url(forResource: "Beanie", withExtension: "momd")!
        return NSManagedObjectModel(contentsOf: url)!
    }()

    /// `inMemory` keeps everything on this phone and forgets it: tests and sample data.
    init(inMemory: Bool = false, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        myName = defaults.string(forKey: "myName") ?? ""
        chosenBabyID = defaults.string(forKey: "babyID").flatMap(UUID.init)
        container = NSPersistentCloudKitContainer(name: "Beanie", managedObjectModel: Self.model)

        if inMemory {
            let memory = NSPersistentStoreDescription()
            memory.type = NSInMemoryStoreType
            container.persistentStoreDescriptions = [memory]
        } else {
            let folder = NSPersistentContainer.defaultDirectoryURL()
            container.persistentStoreDescriptions = [
                Self.description(folder.appending(path: "private.sqlite"), scope: .private),
                Self.description(folder.appending(path: "shared.sqlite"), scope: .shared),
            ]
        }
        // Stores load synchronously, on this thread.
        for description in container.persistentStoreDescriptions { description.shouldAddStoreAsynchronously = false }
        container.loadPersistentStores { description, error in
            if let error { fatalError("Couldn’t open the log at \(description.url?.path() ?? "?"): \(error)") }
        }
        let stores = container.persistentStoreCoordinator.persistentStores
        privateStore = stores.first { $0.url?.lastPathComponent == "private.sqlite" } ?? stores.first
        sharedStore = stores.first { $0.url?.lastPathComponent == "shared.sqlite" }

        context.automaticallyMergesChangesFromParent = true
        context.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
        reload()

        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-initCloudSchema") { initCloudSchema() }
        #endif
        if !inMemory { watchCloud() }

        for name in [NSNotification.Name.NSPersistentStoreRemoteChange, NSManagedObjectContext.didMergeChangesObjectIDsNotification] {
            observers.append(Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: name).map({ _ in () }) {
                    self?.reloadSoon()
                }
            })
        }
        for name in [NSNotification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
            observers.append(Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: name).map({ _ in () }) {
                    self?.refreshToday()
                }
            })
        }
    }

    func refreshToday() {
        today = .now
        reload()
    }

    /// A sync arrives as a burst of changes: read the log once for all of them.
    private func reloadSoon() {
        guard !willReload else { return }
        willReload = true
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            willReload = false
            reload()
        }
    }

    private static func description(_ url: URL, scope: CKDatabase.Scope) -> NSPersistentStoreDescription {
        let description = NSPersistentStoreDescription(url: url)
        let options = NSPersistentCloudKitContainerOptions(containerIdentifier: cloudContainerID)
        options.databaseScope = scope
        description.cloudKitContainerOptions = options
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        return description
    }

    // MARK: Sync

    /// Entries always save on this phone. This says when the others can't see them.
    var syncWarning: String? {
        if !hasAccount { return "Only on this phone. Sign in to iCloud in Settings to back up and share." }
        return failedSyncs.isEmpty ? nil : "Saved on this phone. Not synced yet."
    }

    private func watchCloud() {
        isCheckingCloud = babies.isEmpty
        observers.append(Task { [weak self] in
            await self?.checkAccount()
            for await _ in NotificationCenter.default.notifications(named: .CKAccountChanged).map({ _ in () }) {
                await self?.checkAccount()
            }
        })
        let events = NotificationCenter.default.notifications(named: NSPersistentCloudKitContainer.eventChangedNotification)
            .compactMap { $0.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event }
        observers.append(Task { [weak self] in
            for await event in events where event.endDate != nil { self?.finished(event) }
        })
        observers.append(Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            self?.stopChecking()
        })
    }

    private func checkAccount() async {
        hasAccount = (try? await CKContainer(identifier: Self.cloudContainerID).accountStatus()) != .noAccount
        if !hasAccount { stopChecking() }
    }

    private func finished(_ event: NSPersistentCloudKitContainer.Event) {
        let kind = "\(event.storeIdentifier) \(event.type.rawValue)"
        if event.succeeded {
            failedSyncs.remove(kind)
        } else {
            failedSyncs.insert(kind)
            Self.logger.error("Sync failed: \(event.error)")
        }
        reload()
        if event.type == .import, event.storeIdentifier == privateStore?.identifier { stopChecking() }
    }

    func stopChecking() { isCheckingCloud = false }

    #if DEBUG
    /// Writes every record type and field to CloudKit's Development environment, ready to deploy to Production.
    private func initCloudSchema() {
        do {
            try container.initializeCloudKitSchema()
            print("SCHEMA PASS")
        } catch {
            print("SCHEMA FAIL \(error)")
        }
    }
    #endif

    // MARK: Babies

    var baby: Baby? {
        babies.first { $0.id != nil && $0.id == chosenBabyID } ?? babies.first
    }

    var logTitle: String { babyName.isEmpty ? "Baby’s log" : "\(babyName)’s log" }

    func rename(baby name: String) {
        guard let baby, name != babyName else { return }
        baby.name = name
        save()
    }

    /// Someone else started this log and invited us.
    var isGuest: Bool { baby.map(isShared) ?? false }

    func isShared(_ baby: Baby) -> Bool {
        sharedStore != nil && baby.objectID.persistentStore == sharedStore
    }

    func start(babyName: String) {
        let baby = Baby(context: context)
        if let privateStore { context.assign(baby, to: privateStore) }
        baby.id = UUID()
        baby.name = babyName
        baby.createdAt = .now
        if save() { choose(baby) }
    }

    func choose(_ baby: Baby) {
        // Undo belongs to the log it was offered in.
        dismissToast()
        chosenBabyID = baby.id
        defaults.set(baby.id?.uuidString, forKey: "babyID")
        reload()
    }

    // MARK: Entries

    func add(_ entry: LogEntry) {
        insert(entry)
        show("Saved \(describe(entry))") { [weak self] in self?.erase(entry.id) }
    }

    func update(_ entry: LogEntry) {
        guard let row = row(entry.id), let old = LogEntry(row) else {
            // Someone deleted it meanwhile. Saving it again says it should stay.
            return add(entry)
        }
        write(entry, to: row)
        save()
        show("Changed to \(describe(entry))") { [weak self] in
            guard let self, let row = self.row(old.id) else { return }
            self.write(old, to: row)
            self.save()
        }
    }

    func delete(_ id: UUID) {
        guard let row = row(id), let old = LogEntry(row) else { return }
        erase(id)
        show("Deleted \(describe(old))") { [weak self] in self?.insert(old) }
    }

    func undo() {
        undoAction?()
        dismissToast()
    }

    func dismissToast() {
        toast = nil
        undoAction = nil
    }

    private func show(_ message: String, undo: @escaping () -> Void) {
        // A failed save has already put its own message up.
        guard problem == nil else { return }
        toast = Toast(message: message)
        undoAction = undo
    }

    private func describe(_ entry: LogEntry) -> String {
        [entry.kind.name, entry.amountText].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func insert(_ entry: LogEntry) {
        guard let baby else {
            problem = "That didn’t save, because this log is no longer shared with you."
            return
        }
        let row = Entry(context: context)
        // An entry has to live in the same database as its baby, or it never reaches the others.
        if let store = baby.objectID.persistentStore { context.assign(row, to: store) }
        row.id = entry.id
        row.baby = baby
        write(entry, to: row)
        save()
    }

    private func write(_ entry: LogEntry, to row: Entry) {
        row.kind = entry.kind.rawValue
        row.amount = entry.kind.isFeed ? entry.amount : 0
        row.at = entry.at
        row.by = entry.by
    }

    private func erase(_ id: UUID) {
        guard let row = row(id) else { return }
        context.delete(row)
        save()
    }

    private func row(_ id: UUID) -> Entry? {
        let request = Entry.fetchRequest()
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    @discardableResult private func save() -> Bool {
        defer { reload() }
        do {
            if context.hasChanges { try context.save() }
            return true
        } catch {
            context.rollback()
            Self.logger.error("Save failed: \(error)")
            problem = "That didn’t save. Please try again."
            return false
        }
    }

    private func reload() {
        let request = Baby.fetchRequest()
        // Entries can sync before their baby does; until then it's an empty stand-in.
        request.predicate = NSPredicate(format: "id != nil")
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]
        babies = (try? context.fetch(request)) ?? []
        changes += 1
        if !babies.isEmpty { stopChecking() }

        if let zone = joining?.zone, let joined = babies.first(where: { $0.id != nil && container.recordID(for: $0.objectID)?.zoneID == zone }) {
            joining = nil
            chosenBabyID = joined.id
            defaults.set(joined.id?.uuidString, forKey: "babyID")
        }

        babyName = baby?.name ?? ""
        guard let baby else {
            log = Log()
            return
        }
        let rows = Entry.fetchRequest()
        rows.predicate = NSPredicate(format: "baby == %@", baby)
        let updated = Log(((try? context.fetch(rows)) ?? []).compactMap(LogEntry.init))
        if updated != log { log = updated }
    }

    // MARK: Sharing

    struct Person: Identifiable {
        let id: String
        let name: String
        let status: String
        let canRemove: Bool
    }

    enum InviteError: LocalizedError {
        case noAccount, notOwner, noLink

        var errorDescription: String? {
            switch self {
            case .noAccount: "Sign in to iCloud in Settings, then try again."
            case .notOwner: "Only the person who started this log can invite others."
            case .noLink: "iCloud didn’t give us a link. Please try again."
            }
        }
    }

    private var share: CKShare? {
        guard let id = baby?.objectID else { return nil }
        return try? container.fetchShares(matching: [id])[id]
    }

    func people() -> [Person] {
        let me = share?.currentUserParticipant?.participantID
        return (share?.participants ?? []).map { participant in
            let isMe = participant.participantID == me
            let known = participant.userIdentity.nameComponents?.formatted() ?? ""
            let isOwner = participant.role == .owner
            let hasJoined = participant.acceptanceStatus == .accepted
            return Person(
                id: participant.participantID,
                name: isMe ? myName : (known.isEmpty ? (isOwner ? "Started this log" : hasJoined ? "Someone you invited" : "Invite link") : known),
                status: isMe ? "You" : (hasJoined ? "Joined" : "Not opened yet"),
                canRemove: !isGuest && !isMe && !isOwner
            )
        }
    }

    struct Invite: Identifiable {
        let id: String
        let url: URL
        let title: String
    }

    /// Makes a link that lets one person in. Once somebody has used it, it lets no one else in.
    func makeInvite() async throws -> Invite {
        guard try await CKContainer(identifier: Self.cloudContainerID).accountStatus() == .available else { throw InviteError.noAccount }
        guard let baby, !isGuest, let privateStore else { throw InviteError.notOwner }
        let title = logTitle

        // A brand new share may not have reached iCloud yet, and one that somebody has just joined
        // may be out of date here. Both sort themselves out within seconds.
        var failure: Error = InviteError.noLink
        for wait in [0, 1, 3, 5] {
            try await Task.sleep(for: .seconds(wait))
            let share = if let existing = self.share { existing } else { try await container.share([baby], to: nil).1 }
            let guest = CKShare.Participant.oneTimeURLParticipant()
            do {
                share[CKShare.SystemFieldKey.title] = title
                share.publicPermission = .none
                guest.permission = .readWrite
                share.addParticipant(guest)
                let saved = try await container.persistUpdatedShare(share, in: privateStore)
                if let url = saved.oneTimeURL(for: guest.participantID) {
                    return Invite(id: guest.participantID, url: url, title: title)
                }
            } catch {
                Self.logger.error("Making an invite failed: \(error)")
                failure = error
            }
            // Don't leave a half-made invite behind.
            share.removeParticipant(guest)
        }
        throw failure
    }

    func remove(_ personID: String) async throws {
        guard let share, let privateStore,
              let participant = share.participants.first(where: { $0.participantID == personID }) else { return }
        share.removeParticipant(participant)
        _ = try await container.persistUpdatedShare(share, in: privateStore)
    }

    func stopJoining() { joining = nil }

    func accept(_ metadata: CKShare.Metadata) async {
        // Opening your own link changes nothing.
        guard let sharedStore, metadata.participantRole != .owner else { return }
        joining = (metadata.share[CKShare.SystemFieldKey.title] as? String ?? "the log", metadata.share.recordID.zoneID)
        do {
            _ = try await container.acceptShareInvitations(from: [metadata], into: sharedStore)
            reload()
        } catch {
            Self.logger.error("Accepting an invite failed: \(error)")
            stopJoining()
            await checkAccount()
            problem = hasAccount
                ? "That invite didn’t work. Ask for a new link and try again."
                : "Sign in to iCloud in Settings, then tap the invite again."
        }
    }
}

extension LogEntry {
    /// Nil for an entry whose fields haven't all synced yet, or a kind from a newer version.
    init?(_ row: Entry) {
        guard let id = row.id, let kind = row.kind.flatMap(Kind.init), let at = row.at else { return nil }
        self.init(id: id, kind: kind, amount: row.amount, at: at, by: row.by ?? "")
    }
}
