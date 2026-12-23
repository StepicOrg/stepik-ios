@testable import Stepic

import CoreData
import Nimble
import XCTest

final class CourseProductKindMigrationTests: XCTestCase {
    private var directoryURL = URL(fileURLWithPath: "")

    override func setUpWithError() throws {
        try super.setUpWithError()
        self.directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: self.directoryURL, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: self.directoryURL)
        try super.tearDownWithError()
    }

    func testStoreOfPreviousVersionKeepsCourses() throws {
        let modelURL = try XCTUnwrap(Bundle.main.url(forResource: "Model", withExtension: "momd"))
        let previousModelURL = modelURL
            .appendingPathComponent("Model_course_update_purchase_button_behavior_v95.mom")

        try self.withContext(modelURL: previousModelURL) { context in
            let course = NSEntityDescription.insertNewObject(forEntityName: "Course", into: context)
            course.setValue(191, forKey: "managedId")
            course.setValue("Data Science", forKey: "managedTitle")
            try context.save()
        }

        try self.withContext(modelURL: modelURL) { context in
            let course = try XCTUnwrap(self.fetchCourses(in: context).first)
            expect(course.value(forKey: "managedId") as? Int) == 191
            expect(course.value(forKey: "managedTitle") as? String) == "Data Science"
            expect(course.value(forKey: "managedProductKind") == nil) == true

            course.setValue("showcase", forKey: "managedProductKind")
            try context.save()
        }

        try self.withContext(modelURL: modelURL) { context in
            let courses = try self.fetchCourses(in: context)
            expect(courses.map { $0.value(forKey: "managedProductKind") as? String }) == ["showcase"]
        }
    }

    private func fetchCourses(in context: NSManagedObjectContext) throws -> [NSManagedObject] {
        try context.fetch(NSFetchRequest<NSManagedObject>(entityName: "Course"))
    }

    /// Opens the store with the options of `CoreDataHelper`.
    private func withContext(modelURL: URL, perform: (NSManagedObjectContext) throws -> Void) throws {
        // Only a copy can be modified
        let model = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelURL)?.copy() as? NSManagedObjectModel)
        // Keeps the classes of the app bound to the model of the app only
        model.entities.forEach { $0.managedObjectClassName = NSStringFromClass(NSManagedObject.self) }

        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        let store = try coordinator.addPersistentStore(
            ofType: NSSQLiteStoreType,
            configurationName: nil,
            at: self.directoryURL.appendingPathComponent("base.sqlite"),
            options: [
                NSMigratePersistentStoresAutomaticallyOption: true,
                NSInferMappingModelAutomaticallyOption: true
            ]
        )
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator

        try perform(context)
        try coordinator.remove(store)
    }
}
