import Foundation

/// Reuses an expensive value derived from a large array, such as a route geometry.
/// Arrays that share one buffer have the same contents, so no elements are compared.
/// Each entry retains its array: copy-on-write then guarantees that the buffer
/// neither changes nor gets reused at the same address.
nonisolated final class ArrayIdentityCache<Element, Value>: @unchecked Sendable {
    private let capacity: Int
    private let minimumCount: Int
    private let lock = NSLock()
    private var entries: [(source: [Element], value: Value)] = []

    init(capacity: Int, minimumCount: Int) {
        self.capacity = capacity
        self.minimumCount = minimumCount
    }

    func value(for source: [Element], make: ([Element]) -> Value) -> Value {
        guard source.count >= minimumCount else { return make(source) }
        lock.lock()
        if let index = index(of: source) {
            let entry = entries[index]
            if index > 0 {
                entries.remove(at: index)
                entries.insert(entry, at: 0)
            }
            lock.unlock()
            return entry.value
        }
        lock.unlock()
        // Built outside the lock, so a long route never blocks another reader.
        let value = make(source)
        lock.lock()
        defer { lock.unlock() }
        if index(of: source) == nil {
            entries.insert((source, value), at: 0)
            if entries.count > capacity { entries.removeLast() }
        }
        return value
    }

    private func index(of source: [Element]) -> Int? {
        let address = Self.address(of: source)
        return entries.firstIndex { $0.source.count == source.count && Self.address(of: $0.source) == address }
    }

    private static func address(of source: [Element]) -> UnsafePointer<Element>? {
        source.withUnsafeBufferPointer { $0.baseAddress }
    }
}
