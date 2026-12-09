import SwiftData

/// The two writes to the log. A failed commit is rolled back so the context never keeps an
/// entry the store doesn't have (or loses one it still has), and is thrown to the caller.
@MainActor
enum HeadacheWriter {
    static func save(_ entry: HeadacheEntry, in context: ModelContext,
                     commit: (ModelContext) throws -> Void = { try $0.save() }) throws {
        context.insert(entry)
        do { try commit(context) } catch {
            context.rollback()
            throw error
        }
    }

    static func delete(_ entry: HeadacheEntry, in context: ModelContext,
                       commit: (ModelContext) throws -> Void = { try $0.save() }) throws {
        context.delete(entry)
        do { try commit(context) } catch {
            context.rollback()
            throw error
        }
    }
}
