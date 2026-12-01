//
//  DistributionConfig.swift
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
import SemanticVersion

public enum DistributionConfig {
    private static let runtimeRepository = "dappermint/winecx-gptk"
    public static let runtimeReleaseURL = "https://api.github.com/repos/\(runtimeRepository)/releases/latest"

    public struct RuntimeRelease: Sendable {
        public let version: SemanticVersion
        public let archiveURL: URL
        public let sha256: String
    }

    public enum ReleaseError: LocalizedError {
        case httpStatus(Int)
        case invalidTag
        case missingArchive
        case invalidDigest

        public var errorDescription: String? {
            switch self {
            case let .httpStatus(statusCode):
                "GitHub returned HTTP \(statusCode) while looking up the Wine release."
            case .invalidTag:
                "The GitHub release has an invalid Wine runtime tag."
            case .missingArchive:
                "The Wine runtime archive is missing from the GitHub release."
            case .invalidDigest:
                "The Wine runtime archive has no valid SHA-256 checksum in the GitHub release."
            }
        }
    }

    /// Fetches the latest published Wine runtime and pins its archive to the matching tag.
    public static func latestRuntime(session: URLSession = .shared) async throws -> RuntimeRelease {
        guard let url = URL(string: runtimeReleaseURL) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard response.statusCode == 200 else { throw ReleaseError.httpStatus(response.statusCode) }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let release = try decoder.decode(GitHubRelease.self, from: data)
        guard let tag = release.tagName.wholeMatch(of: #/runtime-v([0-9]+\.[0-9]+\.[0-9]+)/#),
              let version = SemanticVersion(String(tag.1))
        else { throw ReleaseError.invalidTag }

        let archiveName = "Libraries.tar.gz"
        guard let archive = release.assets.first(where: { $0.name == archiveName && $0.state == "uploaded" }) else {
            throw ReleaseError.missingArchive
        }
        guard let digest = archive.digest?.wholeMatch(of: #/sha256:([a-fA-F0-9]{64})/#) else {
            throw ReleaseError.invalidDigest
        }
        let archivePath = "\(runtimeRepository)/releases/download/\(release.tagName)/\(archiveName)"
        guard let archiveURL = URL(string: "https://github.com/\(archivePath)") else { throw URLError(.badURL) }
        return RuntimeRelease(version: version, archiveURL: archiveURL, sha256: digest.1.lowercased())
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let state: String
            let digest: String?
        }

        let tagName: String
        let assets: [Asset]
    }
}
