//
//  SteamCompatTool+Mappings.swift
//  WhiskyKit
//
//  This file is part of Whisky.
//
//  Whisky is free software: you can redistribute it and/or modify it under the terms
//  of the GNU General Public License as published by the Free Software Foundation,
//  either version 3 of the License, or (at your option) any later version.
//
//  Whisky is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
//  without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
//  See the GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License along with Whisky.
//  If not, see https://www.gnu.org/licenses/.
//

import Foundation

public extension SteamCompatTool {
    /// Where the client keeps the per app tool mappings.
    static let configURL = URL(filePath: NSHomeDirectory())
        .appending(path: "Library")
        .appending(path: "Application Support")
        .appending(path: "Steam")
        .appending(path: "config")
        .appending(path: "config.vdf")

    /// Carries every game mapped to a tool of ours that no longer exists onto
    /// the default tool.
    ///
    /// Tool identifiers are derived from runtime names, so a runtime update or
    /// a change to how the identifier is spelled strands the games mapped to
    /// the old one. The client then runs nothing and says nothing. Pointing
    /// them at the default tool keeps them launching; the picker is still
    /// there to choose another runtime.
    ///
    /// Steam has to be down first. It holds the file open and rewrites it from
    /// memory on exit, so an edit made underneath a running client is undone
    /// the moment it quits.
    ///
    /// - Parameter installed: The identifiers of the tools that exist now.
    /// - Returns: How many mappings moved, which is zero when there is nothing
    ///   to carry and the file is left untouched.
    @discardableResult
    static func migrateMappings(in url: URL = configURL, keeping installed: Set<String>) throws -> Int {
        guard let source = try? String(contentsOf: url, encoding: .utf8) else { return 0 }

        let (migrated, count) = migratingMappings(in: source, to: name) { tool in
            isOurs(tool) && !installed.contains(tool)
        }
        guard count > 0 else { return 0 }

        try migrated.write(to: url, atomically: true, encoding: .utf8)
        return count
    }

    /// Whether `tool` is an identifier we have ever written.
    static func isOurs(_ tool: String) -> Bool {
        tool == previousName || tool == name || tool.hasPrefix("\(name)-")
    }

    /// Renames the tool inside `CompatToolMapping` and nowhere else in the file.
    static func migratingMappings(
        in source: String, from previous: String, to current: String
    ) -> (text: String, count: Int) {
        migratingMappings(in: source, to: current) { $0 == previous }
    }

    /// Renames every tool `stale` picks inside `CompatToolMapping` and nowhere
    /// else in the file.
    ///
    /// This edits the text rather than parsing and writing the file back,
    /// because the client's writer keeps its own key order and ours would not.
    /// A reordered `config.vdf` is a whole file diff over a one word change,
    /// and the file holds more of the client's state than we know how to keep.
    static func migratingMappings(
        in source: String, to current: String, where stale: (String) -> Bool
    ) -> (text: String, count: Int) {
        guard let block = mappingBlockRange(in: source) else { return (source, 0) }

        var rest = source[block]
        var result = ""
        var count = 0

        while let key = rest.range(of: "\"name\"") {
            result += rest[..<key.upperBound]

            var cursor = key.upperBound
            while cursor < rest.endIndex, rest[cursor].isWhitespace {
                cursor = rest.index(after: cursor)
            }
            result += rest[key.upperBound ..< cursor]

            if cursor < rest.endIndex, rest[cursor] == "\"",
               let close = rest[rest.index(after: cursor)...].firstIndex(of: "\"") {
                let tool = String(rest[rest.index(after: cursor) ..< close])
                if tool != current, stale(tool) {
                    result += "\"\(current)\""
                    cursor = rest.index(after: close)
                    count += 1
                }
            }
            rest = rest[cursor...]
        }
        result += rest

        guard count > 0 else { return (source, 0) }
        return (source[..<block.lowerBound] + result + source[block.upperBound...], count)
    }

    /// Ensures the global Steam Play wildcard (`"0"`) points at Whisky when no
    /// global tool is configured yet, so Windows titles can be installed and
    /// launched immediately without a second trip into Steam Settings.
    ///
    /// Leaves any existing `"0"` entry untouched. Steam must not be running,
    /// because it overwrites `config.vdf` from memory on exit.
    @discardableResult
    static func ensureDefaultMapping(
        in url: URL = configURL, tool: String = name, priority: Int = 75
    ) throws -> Bool {
        guard let source = try? String(contentsOf: url, encoding: .utf8) else { return false }
        let (updated, inserted) = ensuringDefaultMapping(in: source, tool: tool, priority: priority)
        guard inserted else { return false }
        try updated.write(to: url, atomically: true, encoding: .utf8)
        return true
    }

    /// Pure text edit that seeds `"0"` inside `CompatToolMapping` (or creates
    /// `CompatToolMapping` inside `Steam` when absent) without reformatting
    /// the rest of `config.vdf`.
    static func ensuringDefaultMapping(
        in source: String, tool: String = name, priority: Int = 75
    ) -> (text: String, inserted: Bool) {
        if let block = mappingBlockRange(in: source) {
            if hasTopLevelEntry(named: "0", in: source[block]) {
                return (source, false)
            }
            let indent = indentationForKey("\"CompatToolMapping\"", in: source)
            let childIndent = indent + "\t"
            let valueIndent = childIndent + "\t"
            let entry = """

            \(childIndent)"0"
            \(childIndent){
            \(valueIndent)"name"\t\t"\(tool)"
            \(valueIndent)"config"\t\t""
            \(valueIndent)"priority"\t\t"\(priority)"
            \(childIndent)}
            """
            let insertAt = source.index(after: block.lowerBound)
            var updated = source
            updated.insert(contentsOf: entry, at: insertAt)
            return (updated, true)
        }

        guard let steamBlock = namedBlockRange(named: "Steam", in: source) else {
            return (source, false)
        }
        let indent = indentationForKey("\"Steam\"", in: source)
        let mapIndent = indent + "\t"
        let entryIndent = mapIndent + "\t"
        let valueIndent = entryIndent + "\t"
        let blockText = """

        \(mapIndent)"CompatToolMapping"
        \(mapIndent){
        \(entryIndent)"0"
        \(entryIndent){
        \(valueIndent)"name"\t\t"\(tool)"
        \(valueIndent)"config"\t\t""
        \(valueIndent)"priority"\t\t"\(priority)"
        \(entryIndent)}
        \(mapIndent)}
        """
        let insertAt = source.index(after: steamBlock.lowerBound)
        var updated = source
        updated.insert(contentsOf: blockText, at: insertAt)
        return (updated, true)
    }

    /// The braces of the `CompatToolMapping` block, quotes accounted for.
    static func mappingBlockRange(in source: String) -> Range<String.Index>? {
        namedBlockRange(named: "CompatToolMapping", in: source)
    }

    private static func namedBlockRange(named name: String, in source: String) -> Range<String.Index>? {
        guard let key = source.range(of: "\"\(name)\""),
              let open = source[key.upperBound...].firstIndex(of: "{")
        else { return nil }

        var depth = 0
        var index = open
        var quoted = false
        var escaped = false

        while index < source.endIndex {
            let character = source[index]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                quoted.toggle()
            } else if !quoted, character == "{" {
                depth += 1
            } else if !quoted, character == "}" {
                depth -= 1
                if depth == 0 { return open ..< source.index(after: index) }
            }
            index = source.index(after: index)
        }
        return nil
    }

    private static func hasTopLevelEntry(named key: String, in block: Substring) -> Bool {
        var depth = 0
        var index = block.startIndex
        var quoted = false
        var escaped = false
        var tokenStart: String.Index?

        while index < block.endIndex {
            let character = block[index]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                if quoted {
                    if depth == 1, let start = tokenStart, block[start ..< index] == key {
                        return true
                    }
                    quoted = false
                    tokenStart = nil
                } else {
                    quoted = true
                    tokenStart = block.index(after: index)
                }
            } else if !quoted, character == "{" {
                depth += 1
            } else if !quoted, character == "}" {
                depth -= 1
            }
            index = block.index(after: index)
        }
        return false
    }

    private static func indentationForKey(_ key: String, in source: String) -> String {
        guard let range = source.range(of: key) else { return "" }
        let lineStart = source[..<range.lowerBound]
            .lastIndex(where: \.isNewline)
            .map { source.index(after: $0) } ?? source.startIndex
        return String(source[lineStart ..< range.lowerBound])
    }
}
