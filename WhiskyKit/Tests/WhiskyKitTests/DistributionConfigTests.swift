//
//  DistributionConfigTests.swift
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

import XCTest
@testable import WhiskyKit

final class DistributionConfigTests: XCTestCase {
    private let digest = "9842da3ec082536a8b872dced01575eeb67fab42a2834bf9b00db82bdeba1717"

    override func tearDown() {
        HTTPStubProtocol.reset()
        super.tearDown()
    }

    func testResolvesPublishedRuntimeAndPinsArchiveToItsTag() async throws {
        let session = stubRelease()
        defer { session.invalidateAndCancel() }

        let release = try await DistributionConfig.latestRuntime(session: session)

        XCTAssertEqual(release.version.description, "4.9.0")
        XCTAssertEqual(release.sha256, digest)
        XCTAssertEqual(
            release.archiveURL.absoluteString,
            "https://github.com/dappermint/winecx-gptk/releases/download/runtime-v4.9.0/Libraries.tar.gz"
        )
        XCTAssertEqual(
            HTTPStubProtocol.requests.map { $0.url?.absoluteString },
            ["https://api.github.com/repos/dappermint/winecx-gptk/releases/latest"]
        )
    }

    func testRejectsInvalidRuntimeTags() async {
        for tag in ["app-v4.9.0", "runtime-v4.9", "runtime-v4.9.0-beta.1"] {
            let session = stubRelease(tag: tag)
            defer { session.invalidateAndCancel() }

            do {
                _ = try await DistributionConfig.latestRuntime(session: session)
                XCTFail("Accepted release tag \(tag)")
            } catch DistributionConfig.ReleaseError.invalidTag {
            } catch {
                XCTFail("Unexpected error for \(tag): \(error)")
            }
        }
    }

    func testRejectsMissingOrUnfinishedArchive() async {
        for (name, state) in [("WhiskyWineVersion.plist", "uploaded"), ("Libraries.tar.gz", "starter")] {
            let session = stubRelease(name: name, state: state)
            defer { session.invalidateAndCancel() }

            do {
                _ = try await DistributionConfig.latestRuntime(session: session)
                XCTFail("Accepted \(name) in state \(state)")
            } catch DistributionConfig.ReleaseError.missingArchive {
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testRequiresValidSHA256ForArchive() async {
        for advertisedDigest in ["null", "\"sha256:abcd\"", "\"md5:\(digest)\""] {
            let session = stubRelease(advertisedDigest: advertisedDigest)
            defer { session.invalidateAndCancel() }

            do {
                _ = try await DistributionConfig.latestRuntime(session: session)
                XCTFail("Accepted archive digest \(advertisedDigest)")
            } catch DistributionConfig.ReleaseError.invalidDigest {
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testSurfacesHTTPFailureEvenWithValidBody() async {
        let session = stubRelease(status: 503)
        defer { session.invalidateAndCancel() }

        do {
            _ = try await DistributionConfig.latestRuntime(session: session)
            XCTFail("Accepted failed release lookup")
        } catch DistributionConfig.ReleaseError.httpStatus(503) {
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    private func stubRelease(
        tag: String = "runtime-v4.9.0",
        name: String = "Libraries.tar.gz",
        state: String = "uploaded",
        advertisedDigest: String? = nil,
        status: Int = 200
    ) -> URLSession {
        let assetDigest = advertisedDigest ?? "\"sha256:\(digest)\""
        let body = Data("""
        {
          "tag_name": "\(tag)",
          "assets": [
            {"name": "Libraries.tar.gz.sha256", "state": "uploaded", "digest": "sha256:sidecar"},
            {"name": "\(name)", "state": "\(state)", "digest": \(assetDigest)}
          ]
        }
        """.utf8)
        HTTPStubProtocol.handler = { _ in .init(statusCode: status, body: body) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HTTPStubProtocol.self]
        return URLSession(configuration: config)
    }
}
