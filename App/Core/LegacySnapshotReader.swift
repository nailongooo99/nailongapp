import Foundation
import CoreData

@MainActor
final class LegacySnapshotReader {
    private let context: NSManagedObjectContext
    init() throws {
        let model = NSManagedObjectModel()
        let entity = NSEntityDescription()
        entity.name = "NailongSnapshot"
        entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        let key = NSAttributeDescription()
        key.name = "key"; key.attributeType = .stringAttributeType; key.isOptional = false
        let payload = NSAttributeDescription()
        payload.name = "payload"; payload.attributeType = .binaryDataAttributeType; payload.isOptional = false
        payload.allowsExternalBinaryDataStorage = true
        entity.properties = [key, payload]
        entity.uniquenessConstraints = [["key"]]
        model.entities = [entity]
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                   appropriateFor: nil, create: true).appendingPathComponent("nailong", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try coordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil,
                                          at: directory.appendingPathComponent("nailong.sqlite"), options: [
            NSReadOnlyPersistentStoreOption: true,
            NSPersistentStoreFileProtectionKey: FileProtectionType.completeUntilFirstUserAuthentication
        ])
        context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    }
    func record() throws -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: "NailongSnapshot")
        request.predicate = NSPredicate(format: "key == %@", "primary")
        request.fetchLimit = 1
        return try context.fetch(request).first
    }
    func load() throws -> NLData {
        guard let object = try record() else { return NLData() }
        guard let raw = object.value(forKey: "payload") as? Data else { throw NLFailure("数据库记录缺失，未覆盖原数据") }
        return try NLJSON.decode(BackupFile.self, raw).checked()
    }
}
