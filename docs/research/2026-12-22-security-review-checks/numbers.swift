// For docs/audits/2026-12-22-review-since-1203.md, L4: what the native player's log lines do with a
// number from outside. Prints it as an Int, or traps.
import Foundation

let value = Double(CommandLine.arguments[1])!
print("\(value) s is \(Int(value.rounded()))")
