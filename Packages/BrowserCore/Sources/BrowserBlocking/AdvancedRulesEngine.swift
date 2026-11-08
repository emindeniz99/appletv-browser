//
//  AdvancedRulesEngine.swift
//  BrowserBlocking
//
//  The advanced rules of the compiled groups, indexed by SafariConverterLib's FilterEngine, which
//  answers "which of them apply to this page". The engine keeps its rules in a file it reads
//  lazily (`rules-<digest>.bin`), and its index can be saved (`index-<digest>.bin`), so a launch
//  with the same rules loads instead of building (2.5 s on the TV). The engine reads both files
//  with unchecked pointers (audit finding 9), so their SHA-256 is written next to them
//  (`engine-<digest>.json`) and a file that does not match is never read: the engine is built
//  again instead.
//
//  FilterEngine is not thread-safe (a static regex cache without a lock), so after the build an
//  engine is only used from the main actor.
//

import BrowserCore
import ContentBlockerConverter
import FilterEngine
import Foundation

public final class AdvancedRulesEngine: @unchecked Sendable {
    /// The name it was made under: the SHA-256 of its rules text, or the key given to `make`.
    public let digest: String
    /// The rules it holds.
    public let ruleCount: Int
    private let engine: FilterEngine

    private init(digest: String, ruleCount: Int, engine: FilterEngine) {
        self.digest = digest
        self.ruleCount = ruleCount
        self.engine = engine
    }

    /// The files an engine for rules of `digest` keeps: rules, index, and their checksums.
    public static func fileNames(digest: String) -> [String] {
        let key = digest.prefix(16)
        return ["rules-\(key).bin", "index-\(key).bin", "engine-\(key).json"]
    }

    private struct Checksums: Codable {
        var rules: String
        var index: String
    }

    /// The engine for `rules` (one per line, as the converter writes them): loaded from `folder`
    /// when an earlier build of the same rules left files there that still match their checksums,
    /// else built (and saved), on a thread with a large stack. The lines `ConverterInput` drops are
    /// dropped here too. `loaded` says which happened. `key` names the files instead of the rules'
    /// digest; it must stand for exactly these rules (`BlocklistSharing.engineKey`, a digest of
    /// the digests the rules were read and checked against), so an engine's files can be kept or
    /// removed without reading the rules they came from.
    public static func make(rules: String, key: String? = nil, in folder: URL) async throws -> (
        engine: AdvancedRulesEngine, loaded: Bool
    ) {
        let digest = key ?? RuleListIdentifier.sha256(Data(rules.utf8))
        let names = fileNames(digest: digest)
        let rulesFile = folder.appending(path: names[0])
        let indexFile = folder.appending(path: names[1])
        let checksumFile = folder.appending(path: names[2])
        return try await LargeStack.run {
            if let data = try? Data(contentsOf: checksumFile),
                let checksums = try? JSONDecoder().decode(Checksums.self, from: data),
                let rulesData = try? Data(contentsOf: rulesFile),
                RuleListIdentifier.sha256(rulesData) == checksums.rules,
                let indexData = try? Data(contentsOf: indexFile),
                RuleListIdentifier.sha256(indexData) == checksums.index,
                let storage = try? FilterRuleStorage(fileURL: rulesFile),
                let engine = try? FilterEngine(storage: storage, indexFileURL: indexFile)
            {
                return (AdvancedRulesEngine(digest: digest, ruleCount: storage.count, engine: engine), true)
            }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let lines = ConverterInput.lines(from: rules)
            let storage = try FilterRuleStorage(
                from: lines, for: SafariVersion(SafariListConverter.safariVersion), fileURL: rulesFile)
            let engine = try FilterEngine(storage: storage)
            try engine.write(to: indexFile)
            let checksums = Checksums(
                rules: RuleListIdentifier.sha256(try Data(contentsOf: rulesFile)),
                index: RuleListIdentifier.sha256(try Data(contentsOf: indexFile)))
            try JSONEncoder().encode(checksums).write(to: checksumFile, options: .atomic)
            return (AdvancedRulesEngine(digest: digest, ruleCount: storage.count, engine: engine), false)
        }
    }

    /// The rules for the main frame of a page at `url`. Exceptions (`#@#`, `$elemhide`,
    /// `$jsinject` and the like) are applied by the engine.
    public func rules(for url: URL) -> AdvancedRules {
        var result = AdvancedRules()
        for rule in engine.findAll(for: Request(url: url, subdocument: false, thirdParty: false)) {
            guard let content = rule.cosmeticContent else { continue }
            if rule.action.contains(.cssDisplayNone) || rule.action.contains(.cssInject) {
                if rule.action.contains(.extendedCSS) {
                    result.extendedCSS.append(content)
                } else {
                    result.css.append(content)
                }
            } else if rule.action == .scriptlet {
                // The parser traps on a bare "//scriptlet(" (audit finding 2); check first.
                guard ConverterInput.isWellFormedScriptlet(content),
                    let parsed = try? ScriptletParser.parse(cosmeticRuleContent: content)
                else { continue }
                result.scriptlets.append(Scriptlet(name: parsed.name, args: parsed.args))
            } else if rule.action == .scriptInject {
                result.skippedScripts += 1
            }
        }
        return result
    }
}
