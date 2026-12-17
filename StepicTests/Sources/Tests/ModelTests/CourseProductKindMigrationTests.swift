import CoreData
import XCTest

final class CourseProductKindMigrationTests: XCTestCase {
    func testV95UpgradePreservesCoursesAndPersistsProductKind() throws {
        let modelDirectory = try XCTUnwrap(Bundle.main.url(forResource: "Model", withExtension: "momd"))
        let oldModel = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelDirectory.appendingPathComponent(
            "Model_course_update_purchase_button_behavior_v95.mom"
        )))
        let newModel = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelDirectory.appendingPathComponent(
            "Model_course_product_kind_v96.mom"
        )))
        XCTAssertNil(oldModel.entitiesByName["Course"]?.attributesByName["managedProductKind"])
        let attribute = try XCTUnwrap(newModel.entitiesByName["Course"]?.attributesByName["managedProductKind"])
        XCTAssertTrue(attribute.isOptional)
        XCTAssertEqual(attribute.attributeType, .stringAttributeType)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("courses.sqlite")

        let oldCoordinator = NSPersistentStoreCoordinator(managedObjectModel: oldModel)
        let oldStore = try oldCoordinator.addPersistentStore(
            ofType: NSSQLiteStoreType, configurationName: nil, at: storeURL, options: nil
        )
        let oldContext = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        oldContext.persistentStoreCoordinator = oldCoordinator
        let entity = try XCTUnwrap(oldModel.entitiesByName["Course"])
        let oldCourse = NSManagedObject(entity: entity, insertInto: oldContext)
        oldCourse.setValue(310_436, forKey: "managedId")
        oldCourse.setValue("Existing course", forKey: "managedTitle")
        try oldContext.save()
        oldContext.reset()
        try oldCoordinator.remove(oldStore)

        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: newModel)
        let store = try coordinator.addPersistentStore(
            ofType: NSSQLiteStoreType,
            configurationName: nil,
            at: storeURL,
            options: [
                NSMigratePersistentStoresAutomaticallyOption: true,
                NSInferMappingModelAutomaticallyOption: true
            ]
        )
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        let request = NSFetchRequest<NSManagedObject>(entityName: "Course")
        let courses = try context.fetch(request)
        XCTAssertEqual(courses.count, 1)
        let course = try XCTUnwrap(courses.first)
        XCTAssertEqual(course.value(forKey: "managedId") as? Int, 310_436)
        XCTAssertEqual(course.value(forKey: "managedTitle") as? String, "Existing course")
        XCTAssertNil(course.value(forKey: "managedProductKind"))
        course.setValue("showcase", forKey: "managedProductKind")
        try context.save()
        context.reset()
        try coordinator.remove(store)

        let reopenedCoordinator = NSPersistentStoreCoordinator(managedObjectModel: newModel)
        let reopenedStore = try reopenedCoordinator.addPersistentStore(
            ofType: NSSQLiteStoreType, configurationName: nil, at: storeURL, options: nil
        )
        let reopenedContext = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        reopenedContext.persistentStoreCoordinator = reopenedCoordinator
        let reloadedCourse = try XCTUnwrap(reopenedContext.fetch(request).first)
        XCTAssertEqual(reloadedCourse.value(forKey: "managedProductKind") as? String, "showcase")
        reopenedContext.reset()
        try reopenedCoordinator.remove(reopenedStore)
    }
}
