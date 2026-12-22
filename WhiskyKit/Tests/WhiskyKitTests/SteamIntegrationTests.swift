//
//  SteamIntegrationTests.swift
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

private final class IntegrationHarness: @unchecked Sendable {
    let tempRoot: URL
    let steamRoot: URL
    let toolsRoot: URL
    let legacyToolsRoot: URL
    let configURL: URL
    let whiskyCmd: URL

    var steamRunning = false
    var patchState: SteamClientPatchStatus = .notApplied
    var storedEnabled: Bool?

    var quitCount = 0
    var launchCount = 0
    var applyCount = 0
    var revertCount = 0

    init(configContents: String? = nil) throws {
        let fileManager = FileManager.default
        tempRoot = fileManager.temporaryDirectory.appending(path: "steamint_\(UUID().uuidString)")
        steamRoot = tempRoot.appending(path: "Steam")
        toolsRoot = SteamCompatTool.userToolsDirectory(steamRoot: steamRoot)
        legacyToolsRoot = tempRoot.appending(path: "legacy-tools")
        configURL = steamRoot.appending(path: "config").appending(path: "config.vdf")
        whiskyCmd = tempRoot.appending(path: "WhiskyCmd")

        try fileManager.createDirectory(
            at: SteamClientPatch.clientDirectory(steamRoot: steamRoot),
            withIntermediateDirectories: true
        )
        try fileManager.createDirectory(at: legacyToolsRoot, withIntermediateDirectories: true)
        try fileManager.createDirectory(
            at: configURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("#!/bin/bash\n".utf8).write(to: whiskyCmd)
        try fileManager.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: whiskyCmd.path(percentEncoded: false)
        )

        let config = configContents ?? """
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
        try config.write(to: configURL, atomically: true, encoding: .utf8)
    }

    func makeEnvironment() -> SteamIntegration.Environment {
        SteamIntegration.Environment(
            steamRoot: steamRoot,
            toolsRoot: toolsRoot,
            legacyToolsRoot: legacyToolsRoot,
            configURL: configURL,
            isSteamRunning: { self.steamRunning },
            quitSteam: {
                self.quitCount += 1
                self.steamRunning = false
            },
            launchSteam: {
                self.launchCount += 1
                self.steamRunning = true
            },
            applyPatch: { _ in
                self.applyCount += 1
                self.patchState = .applied
            },
            revertPatch: { _ in
                self.revertCount += 1
                self.patchState = .notApplied
            },
            patchStatus: { _ in self.patchState },
            readEnabled: { self.storedEnabled },
            writeEnabled: { self.storedEnabled = $0 }
        )
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: tempRoot)
    }
}

@Suite("SteamIntegration Coordinator Tests")
struct SteamIntegrationTests {
    @Test("Enable quits running Steam, patches, installs user tools, cleans legacy tools, seeds config, and relaunches")
    func enableDoesEverythingInOneShot() async throws {
        let harness = try IntegrationHarness()
        defer { harness.cleanUp() }
        harness.steamRunning = true
        // Place a legacy Whisky tool in /usr/local equivalent to verify cleanup.
        try SteamCompatTool.install(whiskyCmd: harness.whiskyCmd, at: harness.legacyToolsRoot)

        let env = harness.makeEnvironment()
        let result = try await SteamIntegration.enable(
            whiskyCmd: harness.whiskyCmd,
            runtimes: [(nil, nil), ("whisky-4.9.1", "4.9.1")],
            environment: env
        )

        #expect(result.restartedSteam)
        #expect(result.seededDefaultMapping)
        #expect(harness.quitCount == 1)
        #expect(harness.applyCount == 1)
        #expect(harness.launchCount == 1)
        #expect(harness.storedEnabled == true)
        #expect(SteamCompatTool.isInstalled(at: harness.toolsRoot))
        #expect(SteamCompatTool.isInstalled(at: harness.legacyToolsRoot) == false)
        #expect(SteamIntegration.state(environment: env) == .active)

        let config = try String(contentsOf: harness.configURL, encoding: .utf8)
        #expect(config.contains("\"whisky-proton\""))
    }

    @Test("Enable does not launch Steam if Steam was not running")
    func enableRespectsStoppedSteam() async throws {
        let harness = try IntegrationHarness()
        defer { harness.cleanUp() }
        harness.steamRunning = false

        let env = harness.makeEnvironment()
        let result = try await SteamIntegration.enable(
            whiskyCmd: harness.whiskyCmd, runtimes: [(nil, nil)], environment: env
        )

        #expect(result.restartedSteam == false)
        #expect(harness.quitCount == 0)
        #expect(harness.launchCount == 0)
        #expect(SteamIntegration.state(environment: env) == .active)
    }

    @Test("Enable fails before quitting Steam when the client build is unrecognised")
    func enableRefusesUnsupportedBuildBeforeQuitting() async throws {
        let harness = try IntegrationHarness()
        defer { harness.cleanUp() }
        harness.steamRunning = true
        harness.patchState = .unrecognised(.client)

        let env = harness.makeEnvironment()
        await #expect(throws: SteamClientPatchError.notFound(.client)) {
            try await SteamIntegration.enable(
                whiskyCmd: harness.whiskyCmd, runtimes: [(nil, nil)], environment: env
            )
        }

        #expect(harness.quitCount == 0)
        #expect(harness.applyCount == 0)
        #expect(harness.storedEnabled == nil)
    }

    @Test("Disable reverts patch, removes Whisky tools, clears flag, and restarts Steam if it was running")
    func disableRevertsEverythingCleanly() async throws {
        let harness = try IntegrationHarness()
        defer { harness.cleanUp() }
        let env = harness.makeEnvironment()
        _ = try await SteamIntegration.enable(
            whiskyCmd: harness.whiskyCmd, runtimes: [(nil, nil)], environment: env
        )
        harness.steamRunning = true

        try await SteamIntegration.disable(environment: env)

        #expect(harness.revertCount == 1)
        #expect(harness.quitCount == 1)
        #expect(harness.launchCount == 1)
        #expect(harness.storedEnabled == false)
        #expect(SteamCompatTool.isInstalled(at: harness.toolsRoot) == false)
        #expect(SteamIntegration.state(environment: env) == .disabled)
    }

    @Test("Auto-heal silently re-applies after a Steam update when Steam is closed")
    func autoHealSilentlyRepatchesWhenSteamClosed() async throws {
        let harness = try IntegrationHarness()
        defer { harness.cleanUp() }
        harness.storedEnabled = true
        harness.patchState = .notApplied // Steam just updated and overwrote binaries
        harness.steamRunning = false

        let env = harness.makeEnvironment()
        #expect(SteamIntegration.state(environment: env) == .needsReapply(steamRunning: false))

        let healed = SteamIntegration.healIfNeeded(
            whiskyCmd: harness.whiskyCmd, runtimes: [(nil, nil)], environment: env
        )

        #expect(healed == .active)
        #expect(harness.applyCount == 1)
        #expect(harness.quitCount == 0)
        #expect(SteamCompatTool.isInstalled(at: harness.toolsRoot))
    }

    @Test("Auto-heal does not kill running Steam after an update, and reports needsReapply")
    func autoHealDefersWhenSteamIsRunning() async throws {
        let harness = try IntegrationHarness()
        defer { harness.cleanUp() }
        harness.storedEnabled = true
        harness.patchState = .notApplied
        harness.steamRunning = true

        let env = harness.makeEnvironment()
        let state = SteamIntegration.healIfNeeded(
            whiskyCmd: harness.whiskyCmd, runtimes: [(nil, nil)], environment: env
        )

        #expect(state == .needsReapply(steamRunning: true))
        #expect(harness.quitCount == 0)
        #expect(harness.applyCount == 0)
        // Tools directory itself is safe to refresh while Steam runs.
        #expect(SteamCompatTool.isInstalled(at: harness.toolsRoot))
    }

    @Test("Auto-heal never patches when integration is disabled")
    func autoHealStaysOffWhenDisabled() async throws {
        let harness = try IntegrationHarness()
        defer { harness.cleanUp() }
        harness.storedEnabled = false
        harness.patchState = .notApplied
        harness.steamRunning = false

        let env = harness.makeEnvironment()
        let state = SteamIntegration.healIfNeeded(
            whiskyCmd: harness.whiskyCmd, runtimes: [(nil, nil)], environment: env
        )

        #expect(state == .disabled)
        #expect(harness.applyCount == 0)
    }

    @Test("Infers enabled for existing users upgrading from legacy steam.cfg or /usr/local tools")
    func infersEnabledForUpgradingUsers() throws {
        let harness = try IntegrationHarness()
        defer { harness.cleanUp() }
        harness.storedEnabled = nil
        harness.patchState = .partiallyApplied(missing: [.manifest])
        try SteamCompatTool.install(whiskyCmd: harness.whiskyCmd, at: harness.legacyToolsRoot)

        let env = harness.makeEnvironment()
        #expect(SteamIntegration.isEnabled(environment: env))
        #expect(SteamIntegration.state(environment: env) == .needsReapply(steamRunning: false))
    }
}
