//
//  SteamCompatToolRenameTests.swift
//  WhiskyKitTests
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
import Testing
@testable import WhiskyKit

@Suite("SteamCompatTool Rename Tests")
struct SteamCompatToolRenameTests {
    private func makeConfig(tool: String) -> String {
        """
        "InstallConfigStore"
        {
        \t"Software"
        \t{
        \t\t"CompatToolMapping"
        \t\t{
        \t\t\t"4164420"
        \t\t\t{
        \t\t\t\t"name"\t\t"\(tool)"
        \t\t\t\t"config"\t\t""
        \t\t\t\t"priority"\t\t"250"
        \t\t\t}
        \t\t\t"0"
        \t\t\t{
        \t\t\t\t"name"\t\t"\(tool)"
        \t\t\t\t"config"\t\t""
        \t\t\t\t"priority"\t\t"75"
        \t\t\t}
        \t\t}
        \t\t"Other"
        \t\t{
        \t\t\t"name"\t\t"whisky"
        \t\t}
        \t}
        }
        """
    }

    @Test("Every mapping moves onto the new identifier")
    func migratesEveryMapping() throws {
        let (text, count) = SteamCompatTool.migratingMappings(
            in: makeConfig(tool: "whisky"), from: "whisky", to: "whisky-proton"
        )

        #expect(count == 2)

        let block = try #require(SteamCompatTool.mappingBlockRange(in: text))
        #expect(text[block].components(separatedBy: "\"whisky-proton\"").count == 3)
        #expect(!text[block].contains("\"whisky\""))
    }

    /// The file holds far more of the client's state than the mappings, and a
    /// tool name is a plausible value elsewhere, so the edit has to stay inside
    /// the one block rather than sweeping the file.
    @Test("A matching name outside the mapping block is left alone")
    func leavesTheRestOfTheFileAlone() throws {
        let (text, _) = SteamCompatTool.migratingMappings(
            in: makeConfig(tool: "whisky"), from: "whisky", to: "whisky-proton"
        )

        let other = try #require(text.range(of: "\"Other\""))
        #expect(text[other.upperBound...].contains("\"name\"\t\t\"whisky\""))
    }

    @Test("A file already on the new identifier is not rewritten")
    func skipsAFileAlreadyMigrated() {
        let source = makeConfig(tool: "whisky-proton")

        let (text, count) = SteamCompatTool.migratingMappings(
            in: source, from: "whisky", to: "whisky-proton"
        )

        #expect(count == 0)
        #expect(text == source)
    }

    @Test("A file with no mappings at all is not rewritten")
    func skipsAFileWithNoMappings() {
        let source = "\"InstallConfigStore\"\n{\n}\n"

        let (text, count) = SteamCompatTool.migratingMappings(
            in: source, from: "whisky", to: "whisky-proton"
        )

        #expect(count == 0)
        #expect(text == source)
    }

    /// The block is found by matching braces, so a brace inside a quoted value
    /// must not end it early and strand the mappings that follow.
    @Test("A brace inside a value does not end the block early")
    func survivesABraceInsideAValue() {
        let source = """
        "CompatToolMapping"
        {
        \t"1"
        \t{
        \t\t"config"\t\t"}"
        \t\t"name"\t\t"whisky"
        \t}
        }
        """

        let (text, count) = SteamCompatTool.migratingMappings(
            in: source, from: "whisky", to: "whisky-proton"
        )

        #expect(count == 1)
        #expect(text.contains("\"whisky-proton\""))
    }

    /// What stranded Casualties: Unknown. The tool had been renamed out from
    /// under the mapping, the client ran nothing, and said nothing.
    @Test("A mapping to a tool of ours that no longer exists moves to the default")
    func movesAMappingToAToolThatIsGone() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "config_\(UUID().uuidString).vdf")
        try makeConfig(tool: "whisky-proton-lane-5.0.0").write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let count = try SteamCompatTool.migrateMappings(
            in: url, keeping: ["whisky-proton", "whisky-proton-5.0.1"]
        )

        #expect(count == 2)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(!text.contains("lane"))
        let other = try #require(text.range(of: "\"Other\""))
        #expect(text[other.upperBound...].contains("\"name\"\t\t\"whisky\""))
    }

    @Test("A mapping to a tool that still exists, or to someone else's, is kept")
    func keepsLiveAndForeignMappings() {
        for tool in ["whisky-proton-5.0.1", "proton_9"] {
            let source = makeConfig(tool: tool)
            let (text, count) = SteamCompatTool.migratingMappings(in: source, to: SteamCompatTool.name) {
                SteamCompatTool.isOurs($0) && !["whisky-proton", "whisky-proton-5.0.1"].contains($0)
            }
            #expect(count == 0)
            #expect(text == source)
        }
    }

    // MARK: - Renaming

    private func makeRunner() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "cmd_\(UUID().uuidString)")
        try Data("#!/bin/bash\n".utf8).write(to: url)
        return url
    }

    /// The directory is named after the identifier, so a rename leaves the old
    /// one behind and the client lists two tools that both claim to be us.
    @Test("Installing clears an install left under the old identifier")
    func clearsThePreviousInstall() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appending(path: "tools_\(UUID().uuidString)")
        let stale = root.appending(path: SteamCompatTool.previousName)
        try fileManager.createDirectory(at: stale, withIntermediateDirectories: true)
        try Data().write(to: stale.appending(path: "whisky-run"))
        defer { try? fileManager.removeItem(at: root) }

        try SteamCompatTool.install(whiskyCmd: makeRunner(), at: root)

        #expect(!fileManager.fileExists(atPath: stale.path(percentEncoded: false)))
        #expect(SteamCompatTool.isInstalled(at: root))
    }

    /// Somebody else's directory can share the name, so the runner has to be
    /// there before we treat it as ours and delete it.
    @Test("A directory that is not one of ours is left alone")
    func leavesAnUnrelatedDirectoryAlone() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appending(path: "tools_\(UUID().uuidString)")
        let other = root.appending(path: SteamCompatTool.previousName)
        try fileManager.createDirectory(at: other, withIntermediateDirectories: true)
        try Data("keep me".utf8).write(to: other.appending(path: "notes.txt"))
        defer { try? fileManager.removeItem(at: root) }

        try SteamCompatTool.install(whiskyCmd: makeRunner(), at: root)

        #expect(fileManager.fileExists(atPath: other.appending(path: "notes.txt").path(percentEncoded: false)))
    }

    // MARK: - Default wildcard mapping

    @Test("Seeds the global wildcard mapping when CompatToolMapping exists without entry 0")
    func seedsWildcardInsideExistingMappingBlock() throws {
        let source = """
        "InstallConfigStore"
        {
        \t"Software"
        \t{
        \t\t"Valve"
        \t\t{
        \t\t\t"Steam"
        \t\t\t{
        \t\t\t\t"CompatToolMapping"
        \t\t\t\t{
        \t\t\t\t\t"553850"
        \t\t\t\t\t{
        \t\t\t\t\t\t"name"\t\t"whisky-proton"
        \t\t\t\t\t\t"config"\t\t""
        \t\t\t\t\t\t"priority"\t\t"250"
        \t\t\t\t\t}
        \t\t\t\t}
        \t\t\t}
        \t\t}
        \t}
        }
        """

        let (updated, inserted) = SteamCompatTool.ensuringDefaultMapping(in: source)
        #expect(inserted)

        let parsed = try VDFParser.parse(updated)
        let mapping = try #require(
            parsed["installconfigstore"]?.objectValue?["software"]?.objectValue?["valve"]?
                .objectValue?["steam"]?.objectValue?["compattoolmapping"]?.objectValue
        )
        #expect(mapping["0"]?.objectValue?["name"]?.stringValue == SteamCompatTool.name)
        #expect(mapping["0"]?.objectValue?["priority"]?.stringValue == "75")
        #expect(mapping["553850"]?.objectValue?["name"]?.stringValue == SteamCompatTool.name)
    }

    @Test("Leaves an existing global wildcard mapping untouched")
    func leavesExistingWildcardAlone() {
        let source = makeConfig(tool: "proton_9")

        let (updated, inserted) = SteamCompatTool.ensuringDefaultMapping(in: source)
        #expect(inserted == false)
        #expect(updated == source)
    }

    @Test("Creates CompatToolMapping inside Steam when a fresh config has none yet")
    func createsCompatToolMappingBlockWhenAbsent() throws {
        let source = """
        "InstallConfigStore"
        {
        \t"Software"
        \t{
        \t\t"Valve"
        \t\t{
        \t\t\t"Steam"
        \t\t\t{
        \t\t\t\t"AutoUpdateWindowEnabled"\t\t"0"
        \t\t\t}
        \t\t}
        \t}
        }
        """

        let (updated, inserted) = SteamCompatTool.ensuringDefaultMapping(in: source)
        #expect(inserted)

        let parsed = try VDFParser.parse(updated)
        let steam = try #require(
            parsed["installconfigstore"]?.objectValue?["software"]?.objectValue?["valve"]?
                .objectValue?["steam"]?.objectValue
        )
        #expect(steam["autoupdatewindowenabled"]?.stringValue == "0")
        #expect(steam["compattoolmapping"]?.objectValue?["0"]?.objectValue?["name"]?.stringValue == SteamCompatTool
            .name)
    }

    @Test("removeAll removes default, runtime-specific, and legacy Whisky tools while leaving foreign tools")
    func removeAllRemovesOnlyWhiskyTools() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appending(path: "removeall_\(UUID().uuidString)")
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: root) }

        let runner = try makeRunner()
        try fileManager.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: runner.path(percentEncoded: false)
        )
        defer { try? fileManager.removeItem(at: runner) }

        try SteamCompatTool.installAll(
            whiskyCmd: runner,
            runtimes: [(nil, nil), ("whisky-4.9.1", "4.9.1")],
            at: root
        )
        let legacy = root.appending(path: SteamCompatTool.previousName)
        try fileManager.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("#!/bin/bash\n".utf8).write(to: legacy.appending(path: SteamCompatTool.runnerName))

        let foreign = root.appending(path: "GE-Proton-10")
        try fileManager.createDirectory(at: foreign, withIntermediateDirectories: true)
        try Data("other".utf8).write(to: foreign.appending(path: "compatibilitytool.vdf"))

        try SteamCompatTool.removeAll(at: root)

        #expect(SteamCompatTool.isInstalled(at: root) == false)
        #expect(fileManager.fileExists(atPath: legacy.path(percentEncoded: false)) == false)
        #expect(fileManager.fileExists(
            atPath: SteamCompatTool.toolDirectory(for: "whisky-4.9.1", at: root)
                .path(percentEncoded: false)
        ) == false)
        #expect(fileManager.fileExists(atPath: foreign.path(percentEncoded: false)))
    }
}
