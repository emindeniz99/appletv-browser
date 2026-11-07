//
//  LargeStack.swift
//  BrowserBlocking
//
//  SafariConverterLib's tries recurse once per character of a domain or a URL shortcut, and a
//  Swift concurrency or dispatch thread has 512 KB of stack. The conversion and the engine build
//  run on a thread of their own with room for the longest line `ConverterInput` lets through.
//

import Foundation

enum LargeStack {
    /// 64 MB: reserved address space, touched only as deep as the recursion goes.
    static let stackSize = 64 * 1024 * 1024

    /// Runs `body` on a new thread with `stackSize` of stack and returns its result.
    static func run<Value: Sendable>(_ body: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            let thread = Thread {
                continuation.resume(with: Result { try body() })
            }
            thread.stackSize = stackSize
            thread.qualityOfService = .utility
            thread.name = "BrowserBlocking"
            thread.start()
        }
    }
}
