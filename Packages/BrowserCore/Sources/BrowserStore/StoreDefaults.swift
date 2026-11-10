//
//  StoreDefaults.swift
//  BrowserStore
//
//  The app's settings, lists and records kept as `PreferenceRecord`s in a compact store (a
//  profile's, or the device's), behind the UserDefaults interface every feature already uses
//  (docs/storage.md, Preferences). Reads come from memory; a write changes the value at once and
//  hands the record to the store on the main actor, which writes its blobs as it writes the rest.
//
//  As UserDefaults does: launch arguments (`-settings.showHints NO`) come first, then the stored
//  value, then a registered default; a change posts `UserDefaults.didChangeNotification` and the
//  key's KVO notifications.
//

import Foundation
import SwiftData

public final class StoreDefaults: UserDefaults, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Any]
    private var registered: [String: Any] = [:]
    private let persist: @Sendable (String, Data?) -> Void

    /// `stored`: key to the value's property-list data, as the store keeps it. `persist` gets each
    /// change, on the main actor.
    init(stored: [String: Data], persist: @escaping @Sendable (String, Data?) -> Void) {
        var values: [String: Any] = [:]
        for (key, data) in stored { if let value = Self.decode(data) { values[key] = value } }
        self.values = values
        self.persist = persist
        // A suite name nothing writes: every method a value goes through is overridden below.
        super.init(suiteName: "local.appletvbrowser.store-defaults")!
    }

    /// A value as the store keeps it: a binary property list of a one-item array, so a plain
    /// number or string is a valid list too.
    static func encode(_ value: Any) -> Data? {
        try? PropertyListSerialization.data(fromPropertyList: [value], format: .binary, options: 0)
    }

    static func decode(_ data: Data) -> Any? {
        (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [Any])?.first
    }

    // MARK: Own values

    /// The value stored for `key`, without launch arguments or registered defaults: what a backup
    /// reads, as it read a suite's persistent domain.
    public func ownValue(forKey key: String) -> Any? { lock.withLock { values[key] } }

    /// Every stored value.
    public var ownValues: [String: Any] { lock.withLock { values } }

    // MARK: UserDefaults

    public override func object(forKey defaultName: String) -> Any? {
        if let argument = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[defaultName] {
            return argument
        }
        return lock.withLock { values[defaultName] ?? registered[defaultName] }
    }

    public override func set(_ value: Any?, forKey defaultName: String) {
        guard let value else { return removeObject(forKey: defaultName) }
        // Only property-list values, as UserDefaults takes; anything else is refused unwritten.
        guard let data = Self.encode(value) else { return }
        change(defaultName, value, data)
    }

    public override func removeObject(forKey defaultName: String) {
        guard ownValue(forKey: defaultName) != nil else { return }
        change(defaultName, nil, nil)
    }

    public override func register(defaults registrationDictionary: [String: Any]) {
        lock.withLock { registered.merge(registrationDictionary) { $1 } }
    }

    public override func dictionaryRepresentation() -> [String: Any] {
        lock.withLock { registered.merging(values) { $1 } }
    }

    // UserDefaults keeps its own observers for a key path (it learns of changes from
    // CFPreferences, which this class bypasses), so the observers are kept and told here.
    private struct Observer {
        weak var object: NSObject?
        let options: NSKeyValueObservingOptions
        let context: UnsafeMutableRawPointer?
    }
    private var observers: [String: [Observer]] = [:]

    public override func addObserver(
        _ observer: NSObject, forKeyPath keyPath: String, options: NSKeyValueObservingOptions = [],
        context: UnsafeMutableRawPointer?
    ) {
        lock.withLock {
            observers[keyPath, default: []].append(Observer(object: observer, options: options, context: context))
        }
    }

    public override func removeObserver(_ observer: NSObject, forKeyPath keyPath: String) {
        lock.withLock { observers[keyPath]?.removeAll { $0.object == nil || $0.object === observer } }
    }

    public override func removeObserver(
        _ observer: NSObject, forKeyPath keyPath: String, context: UnsafeMutableRawPointer?
    ) {
        lock.withLock {
            observers[keyPath]?.removeAll { $0.object == nil || ($0.object === observer && $0.context == context) }
        }
    }

    private func change(_ key: String, _ value: Any?, _ data: Data?) {
        let (old, watching) = lock.withLock {
            let old = values[key]
            values[key] = value
            return (old, observers[key] ?? [])
        }
        for observer in watching {
            var change: [NSKeyValueChangeKey: Any] = [.kindKey: NSKeyValueChange.setting.rawValue]
            if observer.options.contains(.new) { change[.newKey] = value ?? NSNull() }
            if observer.options.contains(.old) { change[.oldKey] = old ?? NSNull() }
            observer.object?.observeValue(forKeyPath: key, of: self, change: change, context: observer.context)
        }
        let persist = persist
        if Thread.isMainThread {
            persist(key, data)
        } else {
            DispatchQueue.main.async { persist(key, data) }
        }
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: self)
    }

    // The typed readers, through `object(forKey:)` so launch arguments win; an argument arrives
    // as a string ("NO", "2").

    public override func string(forKey defaultName: String) -> String? { object(forKey: defaultName) as? String }
    public override func data(forKey defaultName: String) -> Data? { object(forKey: defaultName) as? Data }
    public override func array(forKey defaultName: String) -> [Any]? { object(forKey: defaultName) as? [Any] }
    public override func dictionary(forKey defaultName: String) -> [String: Any]? {
        object(forKey: defaultName) as? [String: Any]
    }
    public override func stringArray(forKey defaultName: String) -> [String]? {
        object(forKey: defaultName) as? [String]
    }
    public override func bool(forKey defaultName: String) -> Bool {
        switch object(forKey: defaultName) {
        case let number as NSNumber: number.boolValue
        case let text as String: (text as NSString).boolValue
        default: false
        }
    }
    public override func integer(forKey defaultName: String) -> Int {
        switch object(forKey: defaultName) {
        case let number as NSNumber: number.intValue
        case let text as String: (text as NSString).integerValue
        default: 0
        }
    }
    public override func double(forKey defaultName: String) -> Double {
        switch object(forKey: defaultName) {
        case let number as NSNumber: number.doubleValue
        case let text as String: (text as NSString).doubleValue
        default: 0
        }
    }
    public override func float(forKey defaultName: String) -> Float { Float(double(forKey: defaultName)) }
    public override func url(forKey defaultName: String) -> URL? {
        switch object(forKey: defaultName) {
        case let url as URL: url
        case let text as String: URL(string: text)
        default: nil
        }
    }
    public override func set(_ value: Int, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    public override func set(_ value: Double, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    public override func set(_ value: Float, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    public override func set(_ value: Bool, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    public override func set(_ url: URL?, forKey defaultName: String) { set(url?.absoluteString, forKey: defaultName) }
    public override func synchronize() -> Bool { true }
}

extension BrowserStore {
    /// The store's preferences behind the UserDefaults interface, one instance per store.
    public var defaults: StoreDefaults {
        if let made = madeDefaults { return made }
        let made = StoreDefaults(stored: preferences()) { [weak self] key, data in
            MainActor.assumeIsolated { self?.setPreference(data, forKey: key) }
        }
        madeDefaults = made
        return made
    }

    /// Every preference, key to its property-list data.
    func preferences() -> [String: Data] {
        let records = (try? context.fetch(FetchDescriptor<PreferenceRecord>())) ?? []
        return Dictionary(records.map { ($0.key, $0.value) }, uniquingKeysWith: { _, last in last })
    }

    func setPreference(_ data: Data?, forKey key: String) {
        var descriptor = FetchDescriptor<PreferenceRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        let record = try? context.fetch(descriptor).first
        switch (record, data) {
        case (let record?, let data?):
            guard record.value != data else { return }
            record.value = data
        case (nil, let data?):
            context.insert(PreferenceRecord(key: key, value: data))
        case (let record?, nil):
            context.delete(record)
        case (nil, nil):
            return
        }
        saveOrReport("a preference")
        // Written at once, not after the store's quiet time: a setting must survive the app being
        // ended a moment later, as it did in UserDefaults. The blobs are a few KB and the work runs
        // off the main actor.
        backend.flush(wait: false)
    }

    /// The stored preferences of the store kept in `shelf`, read without opening it: another
    /// profile's block list choices.
    public nonisolated static func preferences(in shelf: StoreShelf) -> [String: Any] {
        PreferenceCodec.read(shelf.loadAllReadOnly()).compactMapValues(StoreDefaults.decode)
    }
}
