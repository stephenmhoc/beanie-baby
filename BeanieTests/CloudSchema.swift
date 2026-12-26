import CloudKit
import CoreData
import Foundation
import Testing
@testable import Beanie

/// Not a test of the app: writes every record type to CloudKit's Development environment, sharing's included,
/// ready to deploy to Production. It uses a throwaway store and removes the log it shares. See README.md.
@MainActor struct CloudSchema {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CLOUD_SCHEMA"] == "1"), .timeLimit(.minutes(3)))
    func write() async throws {
        let cloud = CKContainer(identifier: Store.cloudContainerID)
        try #require(try await cloud.accountStatus() == .available, "This device isn't signed in to iCloud")

        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let description = NSPersistentStoreDescription(url: folder.appending(path: "schema.sqlite"))
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: Store.cloudContainerID)
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        description.shouldAddStoreAsynchronously = false
        let container = NSPersistentCloudKitContainer(name: "Schema", managedObjectModel: Store.model)
        container.persistentStoreDescriptions = [description]
        var failure: Error?
        container.loadPersistentStores { failure = $1 }
        if let failure { throw failure }

        try container.initializeCloudKitSchema()
        print("SCHEMA PASS records")

        let baby = Baby(context: container.viewContext)
        baby.id = UUID()
        baby.name = "Schema"
        baby.createdAt = .now
        let entry = Entry(context: container.viewContext)
        entry.id = UUID()
        entry.kind = Kind.pee.rawValue
        entry.at = .now
        entry.note = "Schema"
        entry.baby = baby
        baby.born = .now
        try container.viewContext.save()

        let share = try await container.share([baby], to: nil).1
        // Whatever happens next, take the made-up log away again.
        let outcome: Result<Void, Error>
        do { outcome = .success(try await invite(to: share, in: container)) } catch { outcome = .failure(error) }
        let store = try #require(container.persistentStoreCoordinator.persistentStores.first)
        _ = try await container.purgeObjectsAndRecordsInZone(with: share.recordID.zoneID, in: store)
        print("SCHEMA PASS cleaned up")
        try outcome.get()
    }

    private func invite(to share: CKShare, in container: NSPersistentCloudKitContainer) async throws {
        let guest = CKShare.Participant.oneTimeURLParticipant()
        guest.permission = .readWrite
        // Every field `Store.makeInvite` sets has to be here, or Production refuses it.
        share[CKShare.SystemFieldKey.title] = "Schema"
        share[CKShare.SystemFieldKey.thumbnailImageData] = Data([0])
        share.publicPermission = .none
        share.addParticipant(guest)
        let store = try #require(container.persistentStoreCoordinator.persistentStores.first)
        let saved = try await container.persistUpdatedShare(share, in: store)
        #expect(saved.oneTimeURL(for: guest.participantID) != nil)
        print("SCHEMA PASS sharing, one-time link made:", saved.oneTimeURL(for: guest.participantID) != nil)
    }
}

/// Also by hand, on a device signed in to iCloud: the sync button against the real thing.
/// Writes only to the made-up "Schema" log an earlier run may have left, and takes it back.
@MainActor struct CloudSync {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CLOUD_SCHEMA"] == "1"), .timeLimit(.minutes(2)))
    func syncsOnDemand() async throws {
        let store = Store(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        for round in 1...3 {
            try await Task.sleep(for: .seconds(4))
            let start = Date.now
            let worked = await store.syncNow()
            print("SYNC round \(round): \(worked), \(Date.now.timeIntervalSince(start)) s, \(store.babies.count) logs, \(store.syncWarning ?? "no warning")")
            #expect(worked)
            #expect(try #require(store.lastSynced) >= start)
        }

        guard let baby = store.babies.first(where: { $0.name == "Schema" }) else { return }
        store.choose(baby)
        let entry = LogEntry(kind: .pee, at: .now, by: "Schema")
        #expect(store.add(entry))
        #expect(store.isSending)
        let start = Date.now
        let sent = await store.syncNow()
        print("SYNC sending: \(sent), \(Date.now.timeIntervalSince(start)) s, still sending: \(store.isSending)")
        #expect(sent && !store.isSending)
        store.delete(entry.id)
        let removed = await store.syncNow()
        print("SYNC taken back: \(removed), still sending: \(store.isSending)")
        #expect(removed && !store.isSending)
    }
}
