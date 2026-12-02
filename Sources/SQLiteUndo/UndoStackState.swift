/// Represents the current state of the undo/redo stacks.
///
/// Use this in tests to verify that undoable actions were registered correctly.
///
/// ```swift
/// await store.send(.primary(.setFave(true)))
/// expectNoDifference(
///   undoEngine.undoStackState(),
///   UndoStackState(undo: ["Add Fave"], redo: [])
/// )
/// ```
public struct UndoStackState: Equatable, Sendable {
  /// Names of actions that can be undone (next undo action first).
  public var undo: [String]

  /// Names of actions that can be redone (next redo action first).
  public var redo: [String]

  public init(undo: [String], redo: [String] = []) {
    self.undo = undo
    self.redo = redo
  }

  /// Formats the state for OSLog output.
  ///
  /// Each stack lists at most `limit` names, next action first.
  ///
  /// ```
  /// SQLiteUndo state after "Reject Photos"
  ///   Undo: Reject Photos, Set Rating, … 7 more
  ///   Redo: (empty)
  /// ```
  public func logDescription(after context: String, limit: Int = 5) -> String {
    """
    SQLiteUndo state after \(context)
      Undo: \(Self.logList(undo, limit: limit))
      Redo: \(Self.logList(redo, limit: limit))
    """
  }

  private static func logList(_ names: [String], limit: Int) -> String {
    guard !names.isEmpty else { return "(empty)" }
    let shown = names.prefix(limit).joined(separator: ", ")
    let remaining = names.count - limit
    return remaining > 0 ? "\(shown), … \(remaining) more" : shown
  }
}

extension UndoStackState: ExpressibleByArrayLiteral {
  public init(arrayLiteral elements: String...) {
    self.init(undo: elements)
  }
}
