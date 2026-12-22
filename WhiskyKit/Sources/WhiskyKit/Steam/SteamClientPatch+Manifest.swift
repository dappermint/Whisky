//
//  SteamClientPatch+Manifest.swift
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

import CryptoKit
import Darwin
import Foundation
import zlib

/// Keeps Steam's `package/*.installed` verification manifests in step with the
/// patched files so startup verification passes without `steam.cfg` freezing
/// client updates.
extension SteamClientPatch {
    /// Relative paths inside `Steam.AppBundle/Steam/Contents/MacOS` that
    /// Whisky modifies and records in `package/*.installed`.
    static let patchedRelativePaths = [
        "steamclient.dylib",
        "steamui/library.js"
    ]

    /// The three fields Steam records for each entry in `package/*.installed`:
    /// `<relativePath>,<size>;<mtime>;<crc32>`.
    struct ManifestFileStats: Equatable, Sendable {
        let size: Int64
        let mtime: Int64
        let crc32: UInt32
    }

    static func packageDirectory(steamRoot: URL) -> URL {
        clientDirectory(steamRoot: steamRoot).appending(path: "package")
    }

    /// Every `*.installed` manifest present in Steam's `package/` directory
    /// (covering stable `signed`, `signed-2`, and beta channels).
    static func installedManifestFiles(steamRoot: URL) -> [URL] {
        let directory = packageDirectory(steamRoot: steamRoot)
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        )
        else { return [] }
        return entries
            .filter { $0.pathExtension == "installed" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Standard IEEE 802.3 CRC-32 matching `BVerifyInstalledFiles` in `steam_osx`.
    static func crc32(of data: Data) -> UInt32 {
        data.withUnsafeBytes { buffer in
            guard let base = buffer.bindMemory(to: Bytef.self).baseAddress else { return 0 }
            var crc: uLong = zlib.crc32(0, nil, 0)
            var offset = 0
            while offset < buffer.count {
                let chunk = min(buffer.count - offset, Int(uInt.max))
                crc = zlib.crc32(crc, base.advanced(by: offset), uInt(chunk))
                offset += chunk
            }
            return UInt32(truncatingIfNeeded: crc)
        }
    }

    static func manifestFileStats(for url: URL) throws -> ManifestFileStats {
        let path = url.path(percentEncoded: false)
        var info = stat()
        guard stat(path, &info) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        let data = try Data(contentsOf: url)
        return ManifestFileStats(
            size: Int64(data.count),
            mtime: Int64(info.st_mtimespec.tv_sec),
            crc32: crc32(of: data)
        )
    }

    static func sha1Hex(of data: Data) -> String {
        Insecure.SHA1.hash(data: data)
            .map { String(format: "%02X", $0) }
            .joined()
    }

    /// Verifies the trailing `SHA1=<40 hex>` line against every byte preceding it.
    static func verifyInstalledManifestSHA1(_ content: String) -> Bool {
        guard let range = sha1LineRange(in: content) else { return false }
        let body = content[..<range.lowerBound]
        let line = content[range].trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("SHA1=") else { return false }
        let expected = String(line.dropFirst("SHA1=".count)).uppercased()
        guard expected.count == 40 else { return false }
        return sha1Hex(of: Data(body.utf8)) == expected
    }

    /// Rewrites matching entries in a `.installed` manifest and recomputes its
    /// trailing `SHA1=`.
    ///
    /// Returns `nil` when the file has no `SHA1=` trailer or none of the
    /// requested paths appear in it.
    static func updatingInstalledManifest(
        _ content: String, updates: [String: ManifestFileStats]
    ) -> String? {
        guard let shaRange = sha1LineRange(in: content) else { return nil }
        let body = String(content[..<shaRange.lowerBound])
        let lineEnding = body.contains("\r\n") ? "\r\n" : "\n"
        var lines = body.components(separatedBy: lineEnding)
        var matchedAny = false

        for index in lines.indices {
            let line = lines[index]
            guard let comma = line.firstIndex(of: ",") else { continue }
            let path = String(line[..<comma])
            guard let stats = updates[path] else { continue }
            lines[index] = "\(path),\(stats.size);\(stats.mtime);\(stats.crc32)"
            matchedAny = true
        }
        guard matchedAny else { return nil }

        let newBody = lines.joined(separator: lineEnding)
        let digest = sha1Hex(of: Data(newBody.utf8))
        return "\(newBody)SHA1=\(digest)\(lineEnding)"
    }

    /// Whether every `package/*.installed` manifest matches the on-disk patched
    /// files and no legacy Whisky `steam.cfg` is freezing client updates.
    static func isManifestSynced(steamRoot: URL) -> Bool {
        if isLegacyWhiskyInhibitFile(inhibitFile(steamRoot: steamRoot)) {
            return false
        }

        let manifests = installedManifestFiles(steamRoot: steamRoot)
        guard !manifests.isEmpty else { return true }

        let clientDir = clientDirectory(steamRoot: steamRoot)
        var onDisk: [String: ManifestFileStats] = [:]
        for relativePath in patchedRelativePaths {
            guard let stats = try? manifestFileStats(for: clientDir.appending(path: relativePath))
            else { return false }
            onDisk[relativePath] = stats
        }

        for manifestURL in manifests {
            guard let content = try? String(contentsOf: manifestURL, encoding: .utf8),
                  verifyInstalledManifestSHA1(content)
            else { return false }

            let recorded = parseManifestEntries(in: content, matching: Set(patchedRelativePaths))
            for (path, stats) in recorded where onDisk[path] != stats {
                return false
            }
        }
        return true
    }

    /// Updates every `package/*.installed` manifest for the patched files on disk.
    static func syncInstalledManifests(steamRoot: URL) throws {
        let manifests = installedManifestFiles(steamRoot: steamRoot)
        guard !manifests.isEmpty else { return }

        let clientDir = clientDirectory(steamRoot: steamRoot)
        var updates: [String: ManifestFileStats] = [:]
        for relativePath in patchedRelativePaths {
            let fileURL = clientDir.appending(path: relativePath)
            if FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) {
                updates[relativePath] = try manifestFileStats(for: fileURL)
            }
        }
        guard !updates.isEmpty else { return }

        for manifestURL in manifests {
            guard let content = try? String(contentsOf: manifestURL, encoding: .utf8),
                  let updated = updatingInstalledManifest(content, updates: updates)
            else { continue }
            try updated.write(to: manifestURL, atomically: true, encoding: .utf8)
        }
    }

    // MARK: - Legacy steam.cfg migration

    /// The keys earlier Whisky Preview builds wrote to `steam.cfg`.
    private static let legacyInhibitLines: Set<String> = [
        "BootStrapperInhibitAll=enable",
        "BootStrapperInhibitClientChecksum=enable",
        "BootStrapperInhibitUpdateOnLaunch=enable"
    ]

    /// Whether `url` is a `steam.cfg` written solely by earlier Whisky versions.
    ///
    /// A custom user `steam.cfg` carrying other directives (such as
    /// `ClientDownloadHost` or `Universe`) returns `false` and is never deleted.
    static func isLegacyWhiskyInhibitFile(_ url: URL) -> Bool {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return false }
        let meaningful = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        guard !meaningful.isEmpty else { return false }
        return meaningful.allSatisfy { legacyInhibitLines.contains($0) }
    }

    /// Removes a legacy Whisky `steam.cfg` so Steam can resume automatic updates,
    /// leaving any custom user `steam.cfg` alone.
    static func removeLegacyInhibitIfOwned(steamRoot: URL) {
        let file = inhibitFile(steamRoot: steamRoot)
        guard isLegacyWhiskyInhibitFile(file) else { return }
        try? FileManager.default.removeItem(at: file)
    }

    // MARK: - Helpers

    private static func sha1LineRange(in content: String) -> Range<String.Index>? {
        if let newlineSHA = content.range(of: "\nSHA1=", options: .backwards) {
            let start = content.index(after: newlineSHA.lowerBound)
            return start ..< content.endIndex
        }
        if content.hasPrefix("SHA1=") {
            return content.startIndex ..< content.endIndex
        }
        return nil
    }

    private static func parseManifestEntries(
        in content: String, matching paths: Set<String>
    ) -> [String: ManifestFileStats] {
        var result: [String: ManifestFileStats] = [:]
        for rawLine in content.split(whereSeparator: \.isNewline) {
            guard let comma = rawLine.firstIndex(of: ",") else { continue }
            let path = String(rawLine[..<comma])
            guard paths.contains(path) else { continue }
            let fields = rawLine[rawLine.index(after: comma)...].split(separator: ";")
            guard fields.count == 3,
                  let size = Int64(fields[0]),
                  let mtime = Int64(fields[1]),
                  let crc = UInt32(fields[2])
            else { continue }
            result[path] = ManifestFileStats(size: size, mtime: mtime, crc32: crc)
        }
        return result
    }
}
