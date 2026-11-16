//
//  LaunchArguments.swift
//  BrowserCore
//
//  The testing flags (`-WB…`, docs/testing.md, Launch flags in Release builds), read from the
//  process's own arguments and nothing else. They used to be read through `UserDefaults.standard`,
//  whose search list also holds the app's own domain: a value written into the app's container
//  (by anyone with the device paired to a Mac) would then have stayed on for every launch, where a
//  launch argument ends with the launch. The arguments come only from whoever launches the app.
//

import Foundation

// The distribution build has no testing flags (docs/testing.md, The distribution build), so no
// reader of them either: a read left outside TestMode.swift stops that build.
#if !DISTRIBUTION
    public struct LaunchArguments: Sendable {
        /// This process's.
        public static let current = LaunchArguments(ProcessInfo.processInfo.arguments)

        private let arguments: [String]

        public init(_ arguments: [String]) {
            self.arguments = arguments
        }

        /// Every value given for `name` (without its leading `-`), in order: `-WBX a -WBX b` gives
        /// `["a", "b"]`. A flag at the very end, with no value after it, gives none.
        public func values(_ name: String) -> [String] {
            let flag = "-" + name
            return arguments.indices.compactMap { index in
                arguments[index] == flag && index + 1 < arguments.count ? arguments[index + 1] : nil
            }
        }

        /// The value for `name`; the last one when it is given twice, as `UserDefaults` read it.
        public func string(_ name: String) -> String? {
            values(name).last
        }

        /// `YES`, `true` (any case) or a number other than 0, as `UserDefaults.bool(forKey:)` read
        /// them; false when absent.
        public func bool(_ name: String) -> Bool {
            guard let value = string(name)?.trimmingCharacters(in: .whitespaces) else { return false }
            if ["yes", "true"].contains(value.lowercased()) { return true }
            return Int(value).map { $0 != 0 } ?? false
        }

        /// A whole number, or 0 when absent or not one (`UserDefaults.integer(forKey:)` gave 0 for
        /// `3.7` too).
        public func integer(_ name: String) -> Int {
            string(name).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? 0
        }

        /// A number, or 0 when absent or not one.
        public func double(_ name: String) -> Double {
            string(name).flatMap { Double($0.trimmingCharacters(in: .whitespaces)) } ?? 0
        }
    }
#endif
