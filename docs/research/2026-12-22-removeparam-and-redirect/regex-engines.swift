// Which regular expression engine a list's `$removeparam=/…/` value can safely run in: swift
// regex-engines.swift. For each hostile pattern, the time one test takes in ICU
// (NSRegularExpression) on its own and with a deadline checked from `.reportProgress`, in Swift's
// own Regex, and in JavaScriptCore (each stopped by a watchdog after 2 s). Our own code.
import Foundation
import JavaScriptCore

let hostile: [(name: String, pattern: String, text: String)] = [
    ("nested quantifier", "^(a+)+$", "a=" + String(repeating: "a", count: 40) + "!"),
    ("nested, no prefix", "(a+)+$", String(repeating: "a", count: 40) + "!"),
    ("alternation", "^(a|a)*$", String(repeating: "a", count: 40) + "!"),
    ("lookahead per letter", "^((?!formats|profile).)*$", String(repeating: "x", count: 2000)),
    ("polynomial", "a*a*a*a*a*b", String(repeating: "a", count: 2000)),
    ("empty loop", "^(?:(?:a*)*)*b", String(repeating: "a", count: 2000)),
    ("backreference", "^(a*)*\\1b", String(repeating: "a", count: 40)),
    ("a list's own", "^(cookie|ga_|u_)", "utm_source=" + String(repeating: "x", count: 2000)),
]

func timed(_ body: () -> String) -> String {
    let start = ContinuousClock.now
    let answer = body()
    let time = ContinuousClock.now - start
    let ms = Double(time.components.seconds) * 1000 + Double(time.components.attoseconds) / 1e15
    return String(format: "%.3f ms ", ms) + answer
}

func icuWithDeadline(_ pattern: String, _ text: String, _ limit: Duration) -> String {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return "does not compile" }
    let deadline = ContinuousClock.now + limit
    var matched = false, stopped = false, calls = 0
    regex.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(text.startIndex..., in: text)) { result, _, stop in
        calls += 1
        if result != nil { matched = true; stop.pointee = true } else if ContinuousClock.now > deadline { stopped = true; stop.pointee = true }
    }
    return stopped ? "stopped after \(calls) reports" : matched ? "match" : "no match"
}

/// Runs `body` on its own thread; "over 2 s" when it has not ended by then (the thread is left).
func watched(_ body: @escaping @Sendable () -> String) -> String {
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var answer = ""
    let thread = Thread { answer = timed(body); done.signal() }
    thread.stackSize = 8 << 20
    thread.start()
    return done.wait(timeout: .now() + 2) == .success ? answer : "over 2 s"
}

// First, before the watchdog below leaves threads that never end.
for (name, pattern, text) in hostile {
    print("\(name): ICU, 5 ms deadline:", timed { icuWithDeadline(pattern, text, .milliseconds(5)) })
}
for (name, pattern, text) in hostile {
    print("\(name): /\(pattern)/ on \(text.count) characters")
    print("  ICU alone:", watched {
        let regex = try! NSRegularExpression(pattern: pattern)
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil ? "no match" : "match"
    })
    print("  Swift Regex:", watched { (try? Regex(pattern)).map { text.firstMatch(of: $0) == nil ? "no match" : "match" } ?? "does not compile" })
    print("  JavaScriptCore:", watched {
        let context = JSContext()!
        context.setObject(pattern, forKeyedSubscript: "p" as NSString)
        context.setObject(text, forKeyedSubscript: "t" as NSString)
        return context.evaluateScript("new RegExp(p).test(t)").toBool() ? "match" : "no match"
    })
}
exit(0)
