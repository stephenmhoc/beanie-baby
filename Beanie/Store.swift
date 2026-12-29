import CloudKit
import CoreData
import Observation
import OSLog
import UIKit
import WidgetKit

/// The log on this phone, kept in step with everyone who shares it through iCloud.
/// The parent who starts a log keeps it in their private database; invited people see it in their shared one.
@MainActor @Observable
final class Store {
    struct Toast: Equatable {
        let id = UUID()
        let at = Date.now
        let message: String
        var canUndo = true
    }

    static let cloudContainerID = "iCloud.com.merimerimeri.BeanieBaby"
    private static let logger = Logger(subsystem: "com.merimerimeri.BeanieBaby", category: "store")

    private(set) var babies: [Baby] = []
    /// Empty until somebody fills it in. Kept here because a change inside `Baby` doesn't redraw the screens.
    private(set) var babyName = ""
    /// When the baby was born, once someone has filled it in.
    private(set) var born: Date?
    private(set) var log = Log()
    /// For the pediatrician: to ask first, then the resolved ones.
    private(set) var questions: [Question] = []
    /// Newest first.
    private(set) var weights: [Weight] = []
    /// Some moment today, kept current across midnight and time zones.
    private(set) var today = Date.now
    private(set) var toast: Toast?
    /// The invite that was just accepted and whose log is still arriving.
    private(set) var joining: (title: String, zone: CKRecordZone.ID)?
    /// The entry last logged on this phone.
    private(set) var lastAdded: UUID?
    /// The log's file wouldn't open, for example because the phone is full.
    private(set) var cannotOpen = false
    /// First launch, while iCloud may still be handing back a log from another phone.
    private(set) var isCheckingCloud = false
    /// Goes up whenever anything changed, here or on another phone.
    private(set) var changes = 0
    private var hasAccount = true
    /// When iCloud last took or gave something without trouble.
    private(set) var lastSynced: Date? {
        didSet { defaults.set(lastSynced, forKey: "lastSynced") }
    }
    private(set) var isSyncing = false
    /// Kinds of sync that failed last time they ran.
    private var failedSyncs: Set<String> = []
    var problem: String?
    /// Asked for from outside the app: open the feed sheet.
    var wantsFeed = false
    /// What the entry sheet opens with, whichever page asked for it.
    var draft: Draft?
    /// The same for a question.
    var questionDraft: QuestionDraft?
    /// And for a weighing.
    var weightDraft: WeightDraft?
    /// Answers begun and not saved yet, by question. They survive leaving the page.
    var answerDrafts: [UUID: String] = [:]
    /// An entry sheet is open, wherever.
    var isEntering = false

    var unit: VolumeUnit {
        didSet { keep(unit.rawValue, as: "unit") }
    }
    /// Whatever the others like.
    var look: Look {
        didSet { keep(look.rawValue, as: "look") }
    }
    /// Who this phone logs as. Like the two above, the same on every device of one Apple Account.
    var myName: String {
        didSet { keep(myName, as: "myName") }
    }

    @ObservationIgnored let container: NSPersistentCloudKitContainer
    @ObservationIgnored private var privateStore: NSPersistentStore?
    @ObservationIgnored private var sharedStore: NSPersistentStore?
    @ObservationIgnored let defaults: UserDefaults
    /// Nil for tests and sample data.
    @ObservationIgnored private var account: (any AccountValues)?
    @ObservationIgnored private var undoAction: (() -> Void)?
    @ObservationIgnored private var observers: [Task<Void, Never>] = []
    @ObservationIgnored private var willReload = false
    /// The real log: in iCloud, and shown by the widgets.
    @ObservationIgnored private let feedsWidgets: Bool
    @ObservationIgnored private var published: Snapshot?
    /// Databases that have handed over what they had since launch.
    @ObservationIgnored private var imported: Set<String> = []
    /// Databases that have answered, one way or the other, since "Sync now".
    @ObservationIgnored private var answered: Set<String> = []
    @ObservationIgnored private var syncStart = Date.distantPast
    /// When something was last saved here that iCloud hasn't taken yet, by database.
    private var unsent: [String: Date] {
        didSet { defaults.set(unsent, forKey: "unsent") }
    }
    private var stores: [NSPersistentStore] { [privateStore, sharedStore].compactMap(\.self) }
    var isSending: Bool { stores.contains { unsent[$0.identifier] != nil } }
    @ObservationIgnored private var knownBabies: Set<UUID> = []
    private var chosenBabyID: UUID?

    var context: NSManagedObjectContext { container.viewContext }

    static let model: NSManagedObjectModel = {
        let url = Bundle(for: Baby.self).url(forResource: "Beanie", withExtension: "momd")!
        return NSManagedObjectModel(contentsOf: url)!
    }()

    /// `inMemory` keeps everything on this phone and forgets it: tests and sample data.
    init(inMemory: Bool = false, defaults: UserDefaults = .standard, account: (any AccountValues)? = nil) {
        self.defaults = defaults
        feedsWidgets = !inMemory
        myName = defaults.string(forKey: "myName") ?? ""
        unit = defaults.string(forKey: "unit").flatMap(VolumeUnit.init) ?? .oz
        look = defaults.string(forKey: "look").flatMap(Look.init) ?? .cozy
        chosenBabyID = defaults.string(forKey: "babyID").flatMap(UUID.init)
        lastSynced = defaults.object(forKey: "lastSynced") as? Date
        unsent = defaults.dictionary(forKey: "unsent") as? [String: Date] ?? [:]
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
        var failure: Error?
        container.loadPersistentStores { failure = $1 ?? failure }
        if let failure {
            Self.logger.fault("Couldn’t open the log: \(failure)")
            cannotOpen = true
            return
        }
        let stores = container.persistentStoreCoordinator.persistentStores
        privateStore = stores.first { $0.url?.lastPathComponent == "private.sqlite" } ?? stores.first
        sharedStore = stores.first { $0.url?.lastPathComponent == "shared.sqlite" }

        context.automaticallyMergesChangesFromParent = true
        context.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
        reload()

        if !inMemory { watchCloud() }
        self.account = account ?? (inMemory ? nil : NSUbiquitousKeyValueStore.default)
        followAccount()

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

    // MARK: One person, several devices

    static let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    /// A new device, whose person may already have a name on another one.
    var isAskingAccount = false
    private static let kept = ["myName", "unit", "look"]

    private func keep(_ value: String, as key: String) {
        defaults.set(value, forKey: key)
        if let account, account.string(forKey: key) != value { account.set(value, forKey: key) }
    }

    private func followAccount() {
        guard let account else { return }
        // Listening before asking: on a new device, this is where the first answer comes in.
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.takeFromAccount() }
        }
        account.synchronize()
        if myName.isEmpty {
            isAskingAccount = true
            // No answer also means there's nothing, and iCloud doesn't say so.
            observers.append(Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                self?.isAskingAccount = false
            })
        }
        takeFromAccount()
        // Chosen here before it was kept there.
        for key in Self.kept where account.string(forKey: key) == nil {
            if let value = defaults.string(forKey: key), !value.isEmpty { account.set(value, forKey: key) }
        }
    }

    /// What this person chose on another of their devices. A new iPad needn't ask who they are.
    func takeFromAccount() {
        guard let account else { return }
        if let name = account.string(forKey: "myName"), !name.isEmpty, name != myName { myName = name }
        if let new = account.string(forKey: "unit").flatMap(VolumeUnit.init), new != unit { unit = new }
        if let new = account.string(forKey: "look").flatMap(Look.init), new != look { look = new }
    }

    func refreshToday() {
        // Logged from a widget a while ago: no longer news.
        if let toast, toast.at < .now - 60 { dismissToast() }
        today = .now
        takeFromAccount()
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
        if !hasAccount { return "Only on this \(Self.device). Sign in to iCloud in Settings to back up and share." }
        return failedSyncs.isEmpty ? nil : "Saved on this \(Self.device). Not synced yet."
    }

    /// Whether the last time anyone asked, both databases answered.
    @ObservationIgnored private var gotAnswer = false

    /// Asks iCloud right now for whatever the others logged, and hands over what's waiting here.
    /// False when it didn't answer in time; it keeps trying by itself. Those who only read needn't wait for what's still being sent.
    func syncNow(within seconds: Double = 15, sending: Bool = true) async -> Bool {
        guard feedsWidgets else {
            lastSynced = .now
            return true
        }
        let start = Date.now
        if isSyncing {
            // Someone already asked: the same answer will do.
            while isSyncing, Date.now < start + seconds { try? await Task.sleep(for: .milliseconds(200)) }
            return !isSyncing && gotAnswer && failedSyncs.isEmpty && !(sending && isSending)
        }
        isSyncing = true
        gotAnswer = false
        // What went wrong earlier says nothing about now, unless now brings no answer.
        let earlier = failedSyncs
        failedSyncs = []
        defer {
            gotAnswer = stores.allSatisfy { answered.contains($0.identifier) }
            if failedSyncs.isEmpty, !gotAnswer { failedSyncs = earlier }
            isSyncing = false
        }
        answered = []
        syncStart = start
        await checkAccount()
        guard hasAccount else { return false }

        // Core Data has no "sync now", but it checks with iCloud whenever the app comes back to the front. So say it did.
        // The sender is made up, which keeps UIKit's own listeners out of it. Closing and reopening the log instead
        // can leave it not syncing at all: CloudKit takes its time to let go of it.
        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: NSObject())
        while Date.now < start + seconds {
            if !failedSyncs.isEmpty { return false }
            if !(sending && isSending), stores.allSatisfy({ answered.contains($0.identifier) }) { return true }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return false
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
    }

    private func checkAccount() async {
        hasAccount = (try? await CKContainer(identifier: Self.cloudContainerID).accountStatus()) != .noAccount
        if !hasAccount { stopChecking() }
    }

    private func finished(_ event: NSPersistentCloudKitContainer.Event) {
        let kind = "\(event.storeIdentifier) \(event.type.rawValue)"
        if event.succeeded {
            failedSyncs.remove(kind)
            if event.type != .setup, failedSyncs.isEmpty { lastSynced = .now }
            // Something saved while this was already on its way goes with the next one.
            if event.type == .export, let saved = unsent[event.storeIdentifier], saved <= event.startDate { unsent[event.storeIdentifier] = nil }
        } else {
            failedSyncs.insert(kind)
            Self.logger.error("Sync failed: \(event.error)")
        }
        // One that was just under way when asked is as good as new.
        if event.type == .import, event.startDate > syncStart - 5 { answered.insert(event.storeIdentifier) }
        reload()
        // A log can be ours or shared with us. Until both have answered, starting another could split it in two.
        if event.type == .import, event.succeeded { imported.insert(event.storeIdentifier) }
        if [privateStore, sharedStore].allSatisfy({ $0.map { imported.contains($0.identifier) } ?? true }) { stopChecking() }
    }

    /// Reads everything again, also what this phone thinks it knows.
    func reread() {
        context.refreshAllObjects()
        refreshToday()
    }

    func stopChecking() { isCheckingCloud = false }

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

    func setBorn(_ born: Date?) {
        guard let baby, born?.asBirthday != baby.born else { return }
        baby.born = born?.asBirthday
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
        defaults.set(baby.id?.uuidString, forKey: "startedHere")
        if save() { choose(baby) }
    }

    /// Starting a log just before the real one arrives leaves an empty one behind. Nobody meant to have it.
    private func dropEmptyStart() {
        let started = defaults.string(forKey: "startedHere").flatMap(UUID.init)
        let arrived = babies.first { $0.id != started && !knownBabies.contains($0.id!) }
        knownBabies = Set(babies.compactMap(\.id))
        guard let arrived, let empty = babies.first(where: { $0.id == started }), !isShared(empty),
              (empty.entries?.count ?? 0) == 0 else { return }
        // Not if someone may have been invited to it. Only the real log can be asked.
        guard !feedsWidgets || (try? container.fetchShares(matching: [empty.objectID]))?.isEmpty == true else { return }
        // Two empty logs started on two phones mustn't each give way to the other.
        guard isShared(arrived) || (arrived.entries?.count ?? 0) > 0 || (arrived.createdAt ?? .now) < (empty.createdAt ?? .now) else { return }
        context.delete(empty)
        if save() { choose(arrived) }
    }

    /// For a second log nobody needs. Ours goes for everyone; one shared with us only leaves this phone's account.
    func removeLog() async throws {
        guard let baby, let other = babies.first(where: { $0 != baby }) else { return }
        if isShared(baby) {
            guard let zone = container.recordID(for: baby.objectID)?.zoneID, let sharedStore else { throw InviteError.notRemoved }
            _ = try await container.purgeObjectsAndRecordsInZone(with: zone, in: sharedStore)
        } else {
            context.delete(baby)
            guard save() else { throw InviteError.notRemoved }
        }
        choose(other)
    }

    func choose(_ baby: Baby) {
        // Undo belongs to the log it was offered in.
        dismissToast()
        chosenBabyID = baby.id
        defaults.set(baby.id?.uuidString, forKey: "babyID")
        reload()
    }

    // MARK: Entries

    /// False when it couldn't be saved; `problem` says why.
    @discardableResult func add(_ entry: LogEntry) -> Bool {
        guard insert(entry) else { return false }
        lastAdded = entry.id
        show("Saved \(describe(entry))") { [weak self] in self?.erase(entry.id) }
        return true
    }

    /// All of them or none, with one undo.
    @discardableResult func add(imported entries: [LogEntry]) -> Bool {
        let new = entries.filter { rows($0.id).isEmpty }
        guard !new.isEmpty else {
            undoAction = nil
            toast = Toast(message: "Already in the log", canUndo: false)
            return true
        }
        guard new.allSatisfy(place), save() else { return false }
        show(new.count == 1 ? "Imported 1 entry" : "Imported \(new.count) entries") { [weak self] in
            guard let self else { return }
            new.flatMap { self.rows($0.id) }.forEach(self.context.delete)
            self.save()
        }
        return true
    }

    /// Logs from a widget, a control or Siri. No kind means the likely next feed, no amount the same as last time,
    /// and an amount is in this phone's unit. Nil when it couldn't.
    func quickLog(_ kind: Kind?, amount: Double? = nil, at: Date? = nil) -> String? {
        guard baby != nil else { return nil }
        let kind = kind ?? log.nextFeed
        let amount = kind.isFeed ? amount.map { kind.stored($0, in: unit) } ?? log.lastAmount(kind, unit: unit) : 0
        let entry = LogEntry(kind: kind, amount: amount, at: at ?? kind.start(amount, endingAt: .now), by: myName)
        return quickAdd([entry])
    }

    /// Adds what was logged outside the app, all or nothing, and says so.
    func quickAdd(_ entries: [LogEntry]) -> String? {
        guard baby != nil, entries.count == 1 ? add(entries[0]) : add(imported: entries) else { return nil }
        // Usually nobody has the app open, so ask for the time to send it on to the others.
        let app = UIApplication.shared
        var task = UIBackgroundTaskIdentifier.invalid
        let end = {
            guard task != .invalid else { return }
            app.endBackgroundTask(task)
            task = .invalid
        }
        // iOS may want the time back sooner, and closes apps that don't give it.
        task = app.beginBackgroundTask { MainActor.assumeIsolated(end) }
        Task {
            try? await Task.sleep(for: .seconds(20))
            end()
        }
        return "Saved \(entries.map(describe).joined(separator: ". Saved "))"
    }

    /// `original` is what the person started from, which may no longer be what's here.
    @discardableResult func update(_ entry: LogEntry, from original: LogEntry? = nil) -> Bool {
        let rows = rows(entry.id)
        guard let old = rows.lazy.compactMap(LogEntry.init).first else {
            // Someone deleted it meanwhile. Saving it again says it should stay.
            return add(entry)
        }
        let new = old.applying(changesFrom: original ?? old, to: entry)
        rows.forEach { write(new, to: $0) }
        guard save() else { return false }
        show("Changed to \(describe(new))") { [weak self] in
            guard let self else { return }
            for row in self.rows(old.id) {
                if let now = LogEntry(row) { self.write(now.applying(changesFrom: new, to: old), to: row) }
            }
            self.save()
        }
        return true
    }

    func delete(_ id: UUID) {
        guard let old = rows(id).lazy.compactMap(LogEntry.init).first else { return }
        erase(id)
        show("Deleted \(describe(old))") { [weak self] in self?.insert(old) }
    }

    // MARK: Questions

    @discardableResult func add(_ question: Question) -> Bool {
        guard insert(question) else { return false }
        show("Question saved") { [weak self] in self?.erase(question.id) }
        return true
    }

    /// `original` is what the person started from, which may no longer be what's here.
    @discardableResult func update(_ question: Question, from original: Question) -> Bool {
        // Someone deleted it meanwhile. Saving it again says it should stay.
        guard let old = self.question(question.id) else { return add(question) }
        let new = old.applying(changesFrom: original, to: question)
        guard insert(new) else { return false }
        let done = original.resolved == nil && question.resolved != nil ? "Resolved" : original.resolved != nil && question.resolved == nil ? "Back on the list" : original.answer != question.answer ? "Note saved" : "Question changed"
        show(done) { [weak self] in
            guard let self, let now = self.question(old.id) else { return }
            self.insert(now.applying(changesFrom: new, to: old))
        }
        return true
    }

    func delete(_ question: Question) {
        guard let old = self.question(question.id) else { return }
        erase(old.id)
        show("Question deleted") { [weak self] in self?.insert(old) }
    }

    private func question(_ id: UUID) -> Question? { Question.inOrder(Question.all(in: rows(id))).first }

    // MARK: Weight

    @discardableResult func add(_ weight: Weight) -> Bool {
        guard insert(weight) else { return false }
        show("Saved \(weight.text)") { [weak self] in self?.erase(weight.id) }
        return true
    }

    /// `original` is what the person started from, which may no longer be what's here.
    @discardableResult func update(_ weight: Weight, from original: Weight) -> Bool {
        // Someone deleted it meanwhile. Saving it again says it should stay.
        guard let old = self.weight(weight.id) else { return add(weight) }
        let new = old.applying(changesFrom: original, to: weight)
        guard insert(new) else { return false }
        show("Changed to \(new.text)") { [weak self] in
            guard let self, let now = self.weight(old.id) else { return }
            self.insert(now.applying(changesFrom: new, to: old))
        }
        return true
    }

    func delete(_ weight: Weight) {
        guard let old = self.weight(weight.id) else { return }
        erase(old.id)
        show("Deleted \(old.text)") { [weak self] in self?.insert(old) }
    }

    private func weight(_ id: UUID) -> Weight? { Weight.inOrder(Weight.all(in: rows(id))).first }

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

    func describe(_ entry: LogEntry) -> String {
        [entry.kind.name, entry.amountText(in: unit)].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    @discardableResult private func insert(_ entry: LogEntry) -> Bool { place(entry) && save() }

    /// Also changes what's there already.
    @discardableResult private func insert(_ question: Question) -> Bool {
        let rows = rows(question.id), isAnswered = question.resolved != nil || question.answer != nil
        return write(question.text.oneLine, 0, Question.kind, of: question, to: rows)
            && write(question.answer ?? "", question.resolved?.timeIntervalSinceReferenceDate ?? 0, Question.answerKind, of: question, to: rows, isNeeded: isAnswered)
            && save()
    }

    /// Also changes what's there already.
    @discardableResult private func insert(_ weight: Weight) -> Bool {
        var rows = rows(weight.id)
        if rows.isEmpty {
            guard let row = newRow(weight.id) else { return false }
            row.kind = Weight.kind
            rows = [row]
        }
        for row in rows {
            if row.amount != weight.ounces { row.amount = weight.ounces }
            if row.at != weight.at { row.at = weight.at }
            if row.by != weight.by { row.by = weight.by }
            let note = weight.isBirth ? Weight.birthNote : nil
            if row.note != note { row.note = note }
        }
        return save()
    }

    private func place(_ entry: LogEntry) -> Bool {
        guard let row = newRow(entry.id) else { return false }
        write(entry, to: row)
        return true
    }

    private func newRow(_ id: UUID) -> Entry? {
        guard let baby else {
            problem = "That didn’t save, because this log is no longer shared with you."
            return nil
        }
        let row = Entry(context: context)
        // An entry has to live in the same database as its baby, or it never reaches the others.
        if let store = baby.objectID.persistentStore { context.assign(row, to: store) }
        row.id = id
        row.baby = baby
        return row
    }

    /// Leaves alone what hasn't changed, so it can't overwrite what someone else changed meanwhile.
    private func write(_ entry: LogEntry, to row: Entry) {
        let amount = entry.kind.isFeed ? entry.amount : 0
        if row.kind != entry.kind.rawValue { row.kind = entry.kind.rawValue }
        if row.amount != amount { row.amount = amount }
        if row.at != entry.at { row.at = entry.at }
        if row.by != entry.by { row.by = entry.by }
        if row.note != entry.note { row.note = entry.note }
    }

    private func write(_ note: String, _ amount: Double, _ kind: String, of question: Question, to rows: [Entry], isNeeded: Bool = true) -> Bool {
        var rows = rows.filter { $0.kind == kind }
        if rows.isEmpty, isNeeded {
            guard let row = newRow(question.id) else { return false }
            row.kind = kind
            rows = [row]
        }
        for row in rows {
            if row.amount != amount { row.amount = amount }
            if row.at != question.at { row.at = question.at }
            if row.by != question.by { row.by = question.by }
            if row.note != note { row.note = note }
        }
        return true
    }

    private func erase(_ id: UUID) {
        rows(id).forEach(context.delete)
        save()
    }

    /// Normally one. See `Log.init` for how there can be two.
    private func rows(_ id: UUID) -> [Entry] {
        let request = Entry.fetchRequest()
        // A note imported into a stray log first can still go into the right one.
        request.predicate = baby.map { NSPredicate(format: "id == %@ AND baby == %@", id as CVarArg, $0) } ?? NSPredicate(value: false)
        return (try? context.fetch(request)) ?? []
    }

    @discardableResult private func save() -> Bool {
        defer { reload() }
        do {
            if context.hasChanges {
                let changed = context.insertedObjects.union(context.updatedObjects).union(context.deletedObjects)
                let databases = Set(changed.compactMap { $0.objectID.persistentStore?.identifier })
                try context.save()
                if feedsWidgets { for database in databases { unsent[database] = .now } }
            }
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

        if let zone = defaults.string(forKey: "joiningZone"),
           let joined = babies.first(where: { container.recordID(for: $0.objectID)?.zoneID.key == zone }) {
            joining = nil
            defaults.removeObject(forKey: "joiningZone")
            chosenBabyID = joined.id
            defaults.set(joined.id?.uuidString, forKey: "babyID")
        }
        dropEmptyStart()
        greetNewcomers()

        babyName = baby?.name ?? ""
        born = baby?.born?.fromBirthday
        guard let baby else {
            log = Log()
            questions = []
            weights = []
            publish()
            return
        }
        let rows = Entry.fetchRequest()
        rows.predicate = NSPredicate(format: "baby == %@", baby)
        let found = (try? context.fetch(rows)) ?? []
        let updated = Log(found.compactMap(LogEntry.init), born: born)
        if updated != log { log = updated }
        let asked = Question.inOrder(Question.all(in: found))
        if asked != questions { questions = asked }
        let weighed = Weight.inOrder(Weight.all(in: found))
        if weighed != weights { weights = weighed }
        publish()
    }

    private func publish() {
        guard feedsWidgets else { return }
        guard baby != nil else {
            // The widgets say to open the app.
            published = nil
            if Snapshot.load() != nil {
                Snapshot.clear()
                WidgetCenter.shared.reloadAllTimelines()
            }
            return
        }
        // Enough for the five-day widget, and for the last of each after a quiet spell.
        let cutoff = Calendar.current.date(byAdding: .day, value: -5, to: Calendar.current.startOfDay(for: .now))!
        let recent = max(60, log.entries.count { $0.at >= cutoff })
        // The very first says since when a day without entries means something.
        let shown = Array(log.entries.prefix(recent)) + log.entries.dropFirst(recent).suffix(1)
        let snapshot = Snapshot(entries: shown.map { LogEntry(id: $0.id, kind: $0.kind, amount: $0.amount, at: $0.at, by: "") })
        guard snapshot != published ?? Snapshot.load() else { return }
        published = snapshot
        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Sharing

    struct Person: Identifiable {
        let id: String
        let name: String
        let status: String
        let canRemove: Bool
    }

    enum InviteError: LocalizedError {
        case noAccount, notOwner, noLink, notRemoved

        var errorDescription: String? {
            switch self {
            case .noAccount: "Sign in to iCloud in Settings, then try again."
            case .notOwner: "Only the person who started this log can invite others."
            case .notRemoved: "That log couldn’t be removed. Please try again."
            case .noLink: "iCloud didn’t give us a link. Please try again."
            }
        }
    }

    private var share: CKShare? {
        guard let id = baby?.objectID else { return nil }
        return try? container.fetchShares(matching: [id])[id]
    }

    /// Says so once when somebody has used their invite.
    private func greetNewcomers() {
        // Waits for a toast that may still offer Undo; the next change looks again.
        guard toast == nil, let baby, !isGuest, let share else { return }
        let joined = share.participants.filter { $0.role != .owner && $0.acceptanceStatus == .accepted }
        let key = "joined \(baby.id?.uuidString ?? "")"
        // On a new phone, everyone who joined long ago isn't news.
        if defaults.stringArray(forKey: key) == nil, baby.id?.uuidString != defaults.string(forKey: "startedHere") {
            return defaults.set(joined.map(\.participantID), forKey: key)
        }
        let known = Set(defaults.stringArray(forKey: key) ?? [])
        guard Set(joined.map(\.participantID)) != known else { return }
        defaults.set(joined.map(\.participantID), forKey: key)
        guard let new = joined.first(where: { !known.contains($0.participantID) }) else { return }
        let name = new.userIdentity.nameComponents?.formatted(.name(style: .short)) ?? ""
        undoAction = nil
        toast = Toast(message: "\(name.isEmpty ? "Someone you invited" : name) joined \(baby.name.flatMap { $0.isEmpty ? nil : "\($0)’s log" } ?? "the log")", canUndo: false)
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
        for (attempt, wait) in [0, 1, 3, 5].enumerated() {
            try await Task.sleep(for: .seconds(wait))
            var share: CKShare
            do {
                share = if let existing = self.share { existing } else { try await container.share([baby], to: nil).1 }
            } catch {
                Self.logger.error("Sharing the log failed: \(error)")
                failure = error
                continue
            }
            let guest = CKShare.Participant.oneTimeURLParticipant()
            var wasSaved = false
            do {
                // Production refuses fields that haven't been deployed to it. A plain invite beats none.
                let isPlain = attempt >= 2
                share[CKShare.SystemFieldKey.title] = isPlain ? nil : title
                share[CKShare.SystemFieldKey.thumbnailImageData] = isPlain ? nil : UIImage(resource: .invite).pngData()
                share.publicPermission = .none
                guest.permission = .readWrite
                share.addParticipant(guest)
                let saved = try await container.persistUpdatedShare(share, in: privateStore)
                share = saved
                wasSaved = true
                if let url = saved.oneTimeURL(for: guest.participantID) {
                    return Invite(id: guest.participantID, url: url, title: title)
                }
            } catch {
                Self.logger.error("Making an invite failed: \(error)")
                failure = error
            }
            // Don't leave a half-made invite behind.
            share.removeParticipant(guest)
            if wasSaved { _ = try? await container.persistUpdatedShare(share, in: privateStore) }
        }
        throw failure
    }

    func remove(_ personID: String) async throws {
        guard let share, let privateStore,
              let participant = share.participants.first(where: { $0.participantID == personID }) else { return }
        share.removeParticipant(participant)
        _ = try await container.persistUpdatedShare(share, in: privateStore)
    }

    /// Only stops waiting: the log still opens once it arrives.
    func stopJoining() { joining = nil }

    func accept(_ metadata: CKShare.Metadata) async {
        // Opening your own link changes nothing.
        guard let sharedStore, metadata.participantRole != .owner else { return }
        // Somebody new, most likely.
        isAskingAccount = false
        joining = (metadata.share[CKShare.SystemFieldKey.title] as? String ?? "the log", metadata.share.recordID.zoneID)
        defaults.set(metadata.share.recordID.zoneID.key, forKey: "joiningZone")
        do {
            _ = try await container.acceptShareInvitations(from: [metadata], into: sharedStore)
            reload()
        } catch {
            Self.logger.error("Accepting an invite failed: \(error)")
            stopJoining()
            defaults.removeObject(forKey: "joiningZone")
            await checkAccount()
            problem = hasAccount
                ? "That invite didn’t work. Ask for a new link and try again."
                : "Sign in to iCloud in Settings, then tap the invite again."
        }
    }
}

/// A few words that go with an Apple Account, kept by iCloud apart from the log.
protocol AccountValues: AnyObject {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
    @discardableResult func synchronize() -> Bool
}

extension NSUbiquitousKeyValueStore: AccountValues {}

private extension CKRecordZone.ID {
    /// Survives a relaunch.
    var key: String { "\(ownerName)/\(zoneName)" }
}

extension LogEntry {
    /// Nil for an entry whose fields haven't all synced yet, or a kind from a newer version.
    init?(_ row: Entry) {
        guard let id = row.id, let kind = row.kind.flatMap(Kind.init), let at = row.at else { return nil }
        self.init(id: id, kind: kind, amount: row.amount, at: at, by: row.by ?? "", note: row.note.flatMap { $0.isEmpty ? nil : $0 })
    }
}
