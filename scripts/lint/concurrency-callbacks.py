#!/usr/bin/python3 -I
"""Flags code that can stop the app: closures given to system APIs that call back off the main
thread from main-actor code, the constructs that trap on purpose, and a Double turned into an Int
without a bound.

The app, Shared and TopShelf compile with the main actor as their default isolation. A closure
made there is main-actor code, and when a framework calls it on its own queue, Swift's runtime
isolation check stops the app (_dispatch_assert_queue_fail under swift_task_isCurrentExecutor).
That is how Now Playing's artwork handler crashed the app three times in 17 s on 2026-11-07
(docs/bugs/, docs/crash-audit.md). The compiler cannot see it: the frameworks' handler types
come from Objective-C without Sendable, so it trusts that they are called where they were made.

Every finding is either fixed or listed, with its reason, in concurrency-callbacks.allow next to
this file. An entry names the file, the rule and the exact trimmed line, so a changed line is
read again; it covers one occurrence, so two identical lines need two entries, each with its own
reason. An entry that no longer matches anything is reported too, so the list stays true.

Usage: /usr/bin/python3 scripts/lint/concurrency-callbacks.py   (prints nothing when clean)
Exit status 1 when anything is reported.
"""

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ALLOW = os.path.join(os.path.dirname(os.path.abspath(__file__)), "concurrency-callbacks.allow")

# Folders compiled with SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor (Browser.xcodeproj, project
# level). The package's targets are nonisolated by default, so only the trap rules apply there.
MAIN_ACTOR_DIRS = ("Browser", "TopShelf")
ALL_DIRS = MAIN_ACTOR_DIRS + ("Packages/BrowserCore/Sources",)

# APIs whose closure or delegate the framework may call on a queue of its own. In main-actor
# code each must be made in a `nonisolated` function or hop to the main actor itself.
CALLBACK_RULES = [
    ("artwork-handler", r"\bMPMediaItem(Animated)?Artwork\(", "MediaPlayer calls the artwork handler on its own queue"),
    ("remote-command", r"\.addTarget\s*\{|\.addTarget\(handler:", "MPRemoteCommand handlers have no documented queue"),
    ("network-handler", r"\b(stateUpdateHandler|newConnectionHandler|pathUpdateHandler|viabilityUpdateHandler)\s*=",
     "Network calls its handlers on the queue it was started on"),
    ("network-receive", r"\.(receive|receiveMessage)\(minimumIncompleteLength:|\.receiveMessage\s*\{",
     "NWConnection completions run on the connection's queue"),
    ("dispatch-source", r"\.setEventHandler\s*[\{(]", "a DispatchSource handler runs on the source's queue"),
    ("url-session-delegate", r"URLSession\(configuration:[^)]*delegate:", "URLSession calls its delegate on delegateQueue"),
    ("url-session-completion", r"\.(dataTask|downloadTask|uploadTask)\(with:[^)]*\)\s*\{|completionHandler:\s*\{",
     "a URLSession completion handler runs on the delegate queue"),
    ("resource-loader", r"resourceLoader\.setDelegate\(", "AVAssetResourceLoader calls its delegate on the given queue"),
    ("media-data", r"requestMediaDataWhenReady\(on:", "runs on the given queue"),
    ("prepare-image", r"\.(prepareForDisplay|prepareThumbnail)\(", "UIKit calls the completion on a background queue"),
    ("darwin-notify", r"\b(CFNotificationCenterAddObserver|notify_register_dispatch)\(", "called on any thread"),
    ("dynamic-color", r"\bUIColor\s*\{\s*\w+\s+in\b|\bUIColor\(dynamicProvider:",
     "UIKit and SwiftUI call a dynamic colour's provider from whatever thread resolves it (Theme.dynamic)"),
]

# A periodic or boundary time observer, and an observer block, must name the main queue.
QUEUE_RULES = [
    ("time-observer-queue", r"\.add(Periodic|Boundary)TimeObserver\(", r"queue:\s*(\.main|DispatchQueue\.main)\b",
     "AVPlayer calls the block on the queue given; only .main is main-actor code"),
    ("observer-queue", r"\.addObserver\(\s*forName:", r"queue:\s*(\.main|OperationQueue\.main)\b",
     "with queue nil the block runs on the posting thread"),
]

# Main-actor assumptions to read one by one: each traps if the caller is not on the main thread.
REVIEW_RULES = [
    ("assume-isolated", r"\bMainActor\.assumeIsolated\b", "traps unless the caller is on the main thread"),
]

# Constructs that trap or turn the compiler's checks off, anywhere outside tests.
TRAP_RULES = [
    ("kvc-set", r"\.setValue\([^\n]*forKey:",
     "KVC raises (and ends the app) for a key the class does not have; use a checked bridge protocol"),
    ("try-bang", r"\btry!", "traps on any error"),
    ("as-bang", r"\bas!", "traps on a wrong type"),
    ("fatal-error", r"\b(fatalError|preconditionFailure)\(", "stops the app"),
    ("precondition", r"\bprecondition\(", "stops the app when false"),
    ("unowned", r"\bunowned\b", "traps when the object is gone"),
    ("unchecked-sendable", r"@unchecked\s+Sendable", "the compiler no longer checks its thread safety"),
    ("nonisolated-unsafe", r"nonisolated\(unsafe\)", "the compiler no longer checks its isolation"),
    ("preconcurrency-import", r"@preconcurrency\s+import", "hides the module's isolation from the compiler"),
    ("force-unwrap", r"(?:[\w)\]])!(?=[.,)\]\s;]|$)", "traps on nil"),
    ("focus-request", r"\.requestFocusUpdate\(to:",
     "UIKit aborts when the environment is in no window; use BrowserViewController.requestFocus(into:)"),
    ("view-window", r"\.view\.window\?\.(?:addGestureRecognizer|addSubview|insertSubview)\(",
     "the browser's view is out of its window while the native player is full screen; use SceneDelegate.window"),
    # Reading the window through the browser's view fails the same way: agent access answered
    # "no window" under the native player (docs/bugs/2026-11-08-agent-no-window.md).
    ("view-window", r"\bbrowser\??\.view\.window\b",
     "the browser's view is out of its window while the native player is full screen; use SceneDelegate.window"),
]

# `Int(_: Double)` traps on NaN, on infinity and past Int's range, and a page, a media file or a
# server can hand the app any of those. `Int(saturating:)` (BrowserCore) does not. A regular
# expression cannot see a type, so in the app every `Int(` is a finding unless it plainly reads
# text or a radix; in the package, where most are integers from bytes, only one of a rounded
# number. Until 2026-12-22 the native player's log lines stopped the app on a page's position
# (docs/bugs/2026-12-22-numbers-from-outside-stop-native-player.md).
INT_IN_APP = re.compile(
    r"(?<!compactMap \{ )(?<!flatMap \{ )(?<![\w.])Int\((?!saturating:|exactly:|String\()(?![^()]*radix:)")
INT_OF_ROUNDED = re.compile(r"(?<![\w.])Int\((?!saturating:|exactly:).*\.rounded\(")
INT_WHY = "Int(_: Double) stops the app on NaN, infinity or a huge number; use Int(saturating:)"

FUNC_RE = re.compile(r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|private|fileprivate|internal|static|final|override|"
                     r"nonisolated|class|mutating|@objc)\s+)*(?:func|init|deinit|var\s+\w+\s*:)\b")


def mask_strings(line):
    """The line with the inside of every string literal blanked, so a `//` or `/*` in a string
    is not taken for a comment and a pattern in one is not taken for code."""
    out = []
    in_string = False
    i = 0
    while i < len(line):
        c = line[i]
        if in_string and c == "\\":
            out.append("  ")
            i += 2
            continue
        if c == '"':
            in_string = not in_string
            out.append(c)
        else:
            out.append(" " if in_string else c)
        i += 1
    return "".join(out)[: len(line)]


def code_lines(text):
    """(number, code, shown) for each line outside comments and multi-line string literals (the
    page scripts are JavaScript in Swift strings): `code` has its string literals blanked for
    matching, `shown` is the line as written, without its comment."""
    in_block = False
    in_multiline = False
    for number, raw in enumerate(text.split("\n"), 1):
        line = raw
        if in_multiline:
            if '"""' in line:
                in_multiline = False
                line = " " * (line.index('"""') + 3) + line.split('"""', 1)[1]
            else:
                continue
        if line.count('"""') % 2 == 1:
            in_multiline = True
            line = line.split('"""', 1)[0]
        masked = mask_strings(line)
        if in_block:
            if "*/" in masked:
                in_block = False
                cut = masked.index("*/") + 2
                masked, line = " " * cut + masked[cut:], " " * cut + line[cut:]
            else:
                continue
        if "//" in masked:
            cut = masked.index("//")
            masked, line = masked[:cut], line[:cut]
        if "/*" in masked:
            start = masked.index("/*")
            if "*/" in masked[start:]:
                end = masked.index("*/", start) + 2
                masked = masked[:start] + " " * (end - start) + masked[end:]
            else:
                in_block = True
                masked, line = masked[:start], line[:start]
        yield number, masked, line


def enclosing_is_nonisolated(lines, index):
    """Whether the nearest function, initializer or property declared above `index` is
    `nonisolated` (or its type is), so a closure made in it is not main-actor code."""
    for number, code, _ in reversed(lines[:index + 1]):
        if FUNC_RE.match(code):
            return "nonisolated" in code
        if re.match(r"^\s*(?:\w+\s+)*(?:class|struct|enum|actor|extension)\s", code):
            return "nonisolated" in code
    return False


def findings_for(path, rel):
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    lines = list(code_lines(text))
    main_actor = rel.startswith(MAIN_ACTOR_DIRS)
    found = []
    for index, (number, code, shown) in enumerate(lines):
        if not code.strip():
            continue

        def report(rule, why):
            found.append((rel, number, rule, why, shown.strip()))

        if main_actor:
            for rule, pattern, why in CALLBACK_RULES:
                if re.search(pattern, code) and not enclosing_is_nonisolated(lines, index):
                    report(rule, why)
            for rule, pattern, queue, why in QUEUE_RULES:
                if re.search(pattern, code):
                    window = " ".join(shown for _, _, shown in lines[index:index + 4])
                    if not re.search(queue, window):
                        report(rule, why)
        # As written: most of these are inside a log line's `\(…)`, which `code` has blanked.
        if (INT_IN_APP if main_actor else INT_OF_ROUNDED).search(shown):
            report("int-of-double", INT_WHY)
        # UIKit's `required init?(coder:)`, marked unavailable: nothing can call it.
        if "init?(coder:" in code:
            continue
        # `!=` is no unwrap, and `try!` and `as!` have rules of their own.
        plain = re.sub(r"\b(try|as)!", r"\1 ", code.replace("!=", "  "))
        for rule, pattern, why in REVIEW_RULES + TRAP_RULES:
            if re.search(pattern, plain if rule == "force-unwrap" else code):
                report(rule, why)
    return found


def load_allowlist():
    """Each entry's key and its line in the file, in order; a key may repeat."""
    entries = []
    if not os.path.exists(ALLOW):
        return entries
    with open(ALLOW, encoding="utf-8") as handle:
        for number, raw in enumerate(handle, 1):
            line = raw.rstrip("\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            parts = line.split(" | ", 2)
            if len(parts) != 3:
                print(f"{ALLOW}:{number}: expected 'path | rule | line'", file=sys.stderr)
                sys.exit(2)
            entries.append(((parts[0].strip(), parts[1].strip(), parts[2].strip()), number))
    return entries


def main():
    unused = load_allowlist()
    problems = []
    for folder in ALL_DIRS:
        for directory, _, files in sorted(os.walk(os.path.join(ROOT, folder))):
            for name in sorted(files):
                if not name.endswith(".swift"):
                    continue
                path = os.path.join(directory, name)
                rel = os.path.relpath(path, ROOT)
                for rel_path, number, rule, why, code in findings_for(path, rel):
                    key = (rel_path, rule, code)
                    match = next((entry for entry in unused if entry[0] == key), None)
                    if match:
                        unused.remove(match)
                    else:
                        problems.append(f"{rel_path}:{number}: {rule}: {why}\n    {code}")
    for (path, rule, _), number in unused:
        problems.append(f"scripts/lint/concurrency-callbacks.allow:{number}: matches nothing now: {path} | {rule}")
    for problem in problems:
        print(problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
