import Foundation
import SwiftData

enum SchemaV1: VersionedSchema {
  static let versionIdentifier = Schema.Version(1, 0, 0)
  static var models: [any PersistentModel.Type] { [Snapshot.self] }
  @Model final class Snapshot {
    var bytes: Data
    init(_ data: Data) { bytes = data }
  }
}
enum Migration: SchemaMigrationPlan {
  static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
  static var stages: [MigrationStage] { [] }
}
@MainActor final class Storage {
  private let container: ModelContainer
  init(url: URL) throws {
    let schema = Schema(versionedSchema: SchemaV1.self)
    let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
    container = try ModelContainer(
      for: schema, migrationPlan: Migration.self, configurations: [config])
  }
  private func row(_ context: ModelContext) throws -> SchemaV1.Snapshot? {
    let rows = try context.fetch(FetchDescriptor<SchemaV1.Snapshot>())
    guard rows.count <= 1 else { throw ListError.corrupt }
    return rows.first
  }
  func load() throws -> Book {
    try row(ModelContext(container)).map { try Book.read($0.bytes) } ?? Book()
  }
  func commit(_ value: Book, replacing expected: Book) throws {
    let data = try value.export()
    let context = ModelContext(container)
    context.autosaveEnabled = false
    let record = try row(context)
    guard try (record.map { try Book.read($0.bytes) } ?? Book()) == expected else {
      throw ListError.stale
    }
    if let record { record.bytes = data } else { context.insert(SchemaV1.Snapshot(data)) }
    try context.save()
  }
}
