//
//  SteamClientPatchManifestTests.swift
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

import CryptoKit
import Foundation
import Testing
@testable import WhiskyKit

@Suite("SteamClientPatch Manifest Tests")
struct SteamClientPatchManifestTests {
    private func makeManifest(entries: [String], osver: Int = -67) -> String {
        let body = (entries + ["OSVER=\(osver)", "VERSION=3"]).joined(separator: "\n") + "\n"
        let sha1 = Insecure.SHA1.hash(data: Data(body.utf8))
            .map { String(format: "%02X", $0) }
            .joined()
        return body + "SHA1=\(sha1)\n"
    }

    @Test("CRC-32 matches standard IEEE 802.3 test vector")
    func computesStandardCRC32() {
        #expect(SteamClientPatch.crc32(of: Data("123456789".utf8)) == 0xCBF4_3926)
        #expect(SteamClientPatch.crc32(of: Data()) == 0)
    }

    @Test("Updates patched file entries and recomputes the manifest SHA-1")
    func updatesEntriesAndRecomputesSHA1() throws {
        let original = makeManifest(entries: [
            "chromehtml.dylib,2886768;1792620922;2589504512",
            "steamclient.dylib,52628544;1792620924;3130157501",
            "steamui/library.js,506373;1792451166;3208337799",
            "vgui2_s.dylib,1361584;1792620924;796944987"
        ])

        let updated = try #require(SteamClientPatch.updatingInstalledManifest(
            original,
            updates: [
                "steamclient.dylib": SteamClientPatch.ManifestFileStats(
                    size: 52_594_000, mtime: 1_793_992_202, crc32: 2_745_072_835
                ),
                "steamui/library.js": SteamClientPatch.ManifestFileStats(
                    size: 506_362, mtime: 1_793_992_202, crc32: 1_173_285_924
                )
            ]
        ))

        #expect(updated.contains("chromehtml.dylib,2886768;1792620922;2589504512\n"))
        #expect(updated.contains("steamclient.dylib,52594000;1793992202;2745072835\n"))
        #expect(updated.contains("steamui/library.js,506362;1793992202;1173285924\n"))
        #expect(updated.contains("vgui2_s.dylib,1361584;1792620924;796944987\n"))
        #expect(SteamClientPatch.verifyInstalledManifestSHA1(updated))
        #expect(updated != original)
    }

    @Test("Rejects a manifest whose SHA-1 does not match its body")
    func rejectsTamperedManifest() {
        let valid = makeManifest(entries: [
            "steamclient.dylib,100;1700000000;12345"
        ])
        #expect(SteamClientPatch.verifyInstalledManifestSHA1(valid))

        let tampered = valid.replacingOccurrences(of: "12345", with: "99999")
        #expect(SteamClientPatch.verifyInstalledManifestSHA1(tampered) == false)
        #expect(SteamClientPatch.verifyInstalledManifestSHA1("steamclient.dylib,100;1700000000;12345\n") == false)
    }

    @Test("Syncing updates every .installed manifest in package/")
    func syncsEveryInstalledManifestOnDisk() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "manifest_\(UUID().uuidString)")
        let clientDir = SteamClientPatch.clientDirectory(steamRoot: root)
        let packageDir = clientDir.appending(path: "package")
        let steamuiDir = clientDir.appending(path: "steamui")
        try FileManager.default.createDirectory(at: packageDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: steamuiDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let dylibURL = clientDir.appending(path: "steamclient.dylib")
        let jsURL = steamuiDir.appending(path: "library.js")
        try Data("patched-dylib-bytes".utf8).write(to: dylibURL)
        try Data("function $(){return!0/*whisky*/}".utf8).write(to: jsURL)

        let staleManifest = makeManifest(entries: [
            "steamclient.dylib,1;1;1",
            "steamui/library.js,2;2;2"
        ])
        let signed = packageDir.appending(path: "steam_client_signed_osx.installed")
        let signed2 = packageDir.appending(path: "steam_client_signed-2_osx.installed")
        try staleManifest.write(to: signed, atomically: true, encoding: .utf8)
        try staleManifest.write(to: signed2, atomically: true, encoding: .utf8)

        #expect(SteamClientPatch.isManifestSynced(steamRoot: root) == false)

        try SteamClientPatch.syncInstalledManifests(steamRoot: root)

        #expect(SteamClientPatch.isManifestSynced(steamRoot: root))
        for file in [signed, signed2] {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(SteamClientPatch.verifyInstalledManifestSHA1(text))
        }
    }

    @Test("Legacy Whisky steam.cfg marks manifest out of sync and is cleaned up while custom configs stay")
    func cleansLegacyWhiskyInhibitWithoutTouchingCustomConfig() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "cfg_\(UUID().uuidString)")
        let clientDir = SteamClientPatch.clientDirectory(steamRoot: root)
        try FileManager.default.createDirectory(at: clientDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let cfgURL = SteamClientPatch.inhibitFile(steamRoot: root)
        try SteamClientPatch.inhibitContents.write(to: cfgURL, atomically: true, encoding: .utf8)

        #expect(SteamClientPatch.isLegacyWhiskyInhibitFile(cfgURL))
        #expect(SteamClientPatch.isManifestSynced(steamRoot: root) == false)

        SteamClientPatch.removeLegacyInhibitIfOwned(steamRoot: root)
        #expect(FileManager.default.fileExists(atPath: cfgURL.path(percentEncoded: false)) == false)
        #expect(SteamClientPatch.isManifestSynced(steamRoot: root))

        let custom = "ClientDownloadHost=custom.example.com\nBootStrapperInhibitAll=enable\n"
        try custom.write(to: cfgURL, atomically: true, encoding: .utf8)
        #expect(SteamClientPatch.isLegacyWhiskyInhibitFile(cfgURL) == false)

        SteamClientPatch.removeLegacyInhibitIfOwned(steamRoot: root)
        #expect(FileManager.default.fileExists(atPath: cfgURL.path(percentEncoded: false)))
    }

    @Test("Re-signing preserves the requested code signing identifier instead of a temp filename")
    func resignPreservesExplicitIdentifier() throws {
        let tempDir = FileManager.default.temporaryDirectory.appending(path: "sign_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let staging = tempDir.appending(path: "steamclient.dylib.patching")
        try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: staging)

        try SteamClientPatch.resign(staging, identifier: "steamclient.dylib")

        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/codesign")
        process.arguments = ["-dv", staging.path(percentEncoded: false)]
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        let output = String(bytes: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()

        #expect(process.terminationStatus == 0)
        #expect(output.contains("Identifier=steamclient.dylib\n"))
        #expect(!output.contains("Identifier=steamclient.dylib.patching"))
    }

    /// Reads the real `package/*.installed` manifest on disk when Steam is
    /// installed (without writing anything) to prove the parser and SHA-1
    /// computation match Valve's actual file format.
    @Test("Validates and round-trips real installed Steam manifests read-only")
    func validatesRealInstalledManifestsReadOnly() throws {
        guard HostSteam.installRoot() != nil else { return }
        let manifests = SteamClientPatch.installedManifestFiles(steamRoot: HostSteam.defaultRoot)
        guard !manifests.isEmpty else { return }

        for manifestURL in manifests {
            let content = try String(contentsOf: manifestURL, encoding: .utf8)
            #expect(SteamClientPatch.verifyInstalledManifestSHA1(content))

            let clientDir = SteamClientPatch.clientDirectory(steamRoot: HostSteam.defaultRoot)
            let dylibStats = try SteamClientPatch.manifestFileStats(
                for: clientDir.appending(path: "steamclient.dylib")
            )
            let jsStats = try SteamClientPatch.manifestFileStats(
                for: clientDir.appending(path: "steamui/library.js")
            )
            let updated = try #require(SteamClientPatch.updatingInstalledManifest(
                content,
                updates: [
                    "steamclient.dylib": dylibStats,
                    "steamui/library.js": jsStats
                ]
            ))
            #expect(SteamClientPatch.verifyInstalledManifestSHA1(updated))
        }
    }
}
