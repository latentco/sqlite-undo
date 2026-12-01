import CustomDump
import Foundation
import SQLiteData
import Testing

@testable import SQLiteUndo

@Suite(.serialized)
struct ReconciliationTests {

  @Test
  func undoRedoSwapThroughNull() throws {
    // Two rows exchange values of a UNIQUE column. Each statement satisfies the constraint by
    // clearing one row first: 1 → NULL, 2 → 1's old value, 1 → 2's old value.
    let (database, engine) = try makeSlotDatabase()

    try withUndoDisabled {
      try database.write { db in
        try db.execute(
          sql: """
            INSERT INTO "slotItems" ("id", "slot") VALUES (1, 1), (2, 2), (3, NULL)
            """)
      }
    }

    let barrier = try engine.withBarrier("Swap") {
      try database.write { db in
        try db.execute(sql: #"UPDATE "slotItems" SET "slot" = NULL WHERE "id" = 1"#)
        try db.execute(sql: #"UPDATE "slotItems" SET "slot" = 1 WHERE "id" = 2"#)
        try db.execute(sql: #"UPDATE "slotItems" SET "slot" = 2 WHERE "id" = 1"#)
      }
    }!
    expectNoDifference(try slots(database), [2, 1, nil])

    try engine.performUndo(barrier: barrier)
    expectNoDifference(try slots(database), [1, 2, nil])

    try engine.performRedo(barrier: barrier)
    expectNoDifference(try slots(database), [2, 1, nil])

    try engine.performUndo(barrier: barrier)
    expectNoDifference(try slots(database), [1, 2, nil])
  }

  @Test
  func repeatedUpdatesOfOneRowAreMerged() throws {
    let (database, engine) = try makeSlotDatabase()

    try withUndoDisabled {
      try database.write { db in
        try db.execute(sql: #"INSERT INTO "slotItems" ("id", "slot") VALUES (1, 1)"#)
      }
    }

    let barrier = try engine.withBarrier("Move") {
      try database.write { db in
        try db.execute(sql: #"UPDATE "slotItems" SET "slot" = 2 WHERE "id" = 1"#)
        try db.execute(sql: #"UPDATE "slotItems" SET "slot" = 3 WHERE "id" = 1"#)
      }
    }!
    #expect(barrier.count == 1)

    try engine.performUndo(barrier: barrier)
    expectNoDifference(try slots(database), [1])
  }

  @Test
  func updatesBetweenOnOtherColumnsAreMerged() throws {
    let (database, engine) = try makeSlotDatabase()

    try withUndoDisabled {
      try database.write { db in
        try db.execute(
          sql: #"INSERT INTO "slotItems" ("id", "slot", "name") VALUES (1, 1, 'A'), (2, 2, 'B')"#)
      }
    }

    let barrier = try engine.withBarrier("Edit") {
      try database.write { db in
        try db.execute(sql: #"UPDATE "slotItems" SET "slot" = 3 WHERE "id" = 1"#)
        try db.execute(sql: #"UPDATE "slotItems" SET "name" = 'B2' WHERE "id" = 2"#)
        try db.execute(sql: #"UPDATE "slotItems" SET "slot" = 4 WHERE "id" = 1"#)
      }
    }!
    #expect(barrier.count == 2)

    try engine.performUndo(barrier: barrier)
    expectNoDifference(try slots(database), [1, 2])
    let names = try database.read { db in
      try SlotItem.order(by: \.id).select(\.name).fetchAll(db)
    }
    expectNoDifference(names, ["A", "B"])
  }
}

@Table("slotItems")
private struct SlotItem: Identifiable {
  @Column(primaryKey: true) var id: Int
  var slot: Int?
  var name: String = ""
}

private func slots(_ database: any DatabaseWriter) throws -> [Int?] {
  try database.read { db in
    try SlotItem.order(by: \.id).select(\.slot).fetchAll(db)
  }
}

private func makeSlotDatabase() throws -> (any DatabaseWriter, UndoCoordinator) {
  let database = try DatabaseQueue(configuration: Configuration())
  try database.write { db in
    try db.execute(
      sql: """
        CREATE TABLE "slotItems" (
          "id" INTEGER PRIMARY KEY,
          "slot" INTEGER UNIQUE,
          "name" TEXT NOT NULL DEFAULT ''
        )
        """)
  }
  try database.installUndoSystem()
  try database.write { db in
    for sql in SlotItem.generateUndoTriggers() {
      try db.execute(sql: sql)
    }
  }
  return (database, UndoCoordinator(database: database))
}
