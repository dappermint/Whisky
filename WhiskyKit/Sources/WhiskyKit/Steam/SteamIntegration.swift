//
//  SteamIntegration.swift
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

/// High-level state of Whisky's native macOS Steam client integration.
public enum SteamIntegrationState: Equatable, Sendable {
    /// Steam for macOS is not installed.
    case steamNotInstalled
    /// Integration is turned off.
    case disabled
    /// Client patch, `.installed` verification manifest, and compatibility tools
    /// are all in place.
    case active
    /// Integration is enabled, but Steam updated or legacy files need migrating.
    case needsReapply(steamRunning: Bool)
    /// Steam updated to a shape Whisky does not know how to patch.
    case unsupportedSteamBuild(SteamClientPatchPart)
}

/// Summary returned after enabling native Steam integration.
public struct SteamIntegrationEnableResult: Equatable, Sendable {
    public let restartedSteam: Bool
    public let seededDefaultMapping: Bool
}

/// Coordinates patching the macOS Steam client, installing Whisky's
/// compatibility tools into Steam's user-writable directory, seeding `config.vdf`,
/// and self-healing across automatic Steam updates.
public enum SteamIntegration {
    public static let enabledDefaultsKey = "steamIntegrationEnabled"

    /// Injectable I/O and process boundaries so the state machine can be tested
    /// without touching the developer's live Steam installation.
    public struct Environment: Sendable {
        public let steamRoot: URL
        public let toolsRoot: URL
        public let legacyToolsRoot: URL
        public let configURL: URL
        public let isSteamRunning: @Sendable () -> Bool
        public let quitSteam: @Sendable () async throws -> Void
        public let launchSteam: @Sendable () async throws -> Void
        public let applyPatch: @Sendable (URL) throws -> Void
        public let revertPatch: @Sendable (URL) throws -> Void
        public let patchStatus: @Sendable (URL) -> SteamClientPatchStatus
        public let readEnabled: @Sendable () -> Bool?
        public let writeEnabled: @Sendable (Bool) -> Void

        public init(
            steamRoot: URL = HostSteam.defaultRoot,
            toolsRoot: URL? = nil,
            legacyToolsRoot: URL = SteamCompatTool.sharedToolsDirectory,
            configURL: URL? = nil,
            isSteamRunning: @escaping @Sendable () -> Bool = { HostSteamProcess.isRunning() },
            quitSteam: @escaping @Sendable () async throws -> Void = { try await HostSteamProcess.quit() },
            launchSteam: @escaping @Sendable () async throws -> Void = {
                try await HostSteamProcess.launch(debugging: false)
            },
            applyPatch: @escaping @Sendable (URL) throws -> Void = { try SteamClientPatch.apply(steamRoot: $0) },
            revertPatch: @escaping @Sendable (URL) throws -> Void = { try SteamClientPatch.revert(steamRoot: $0) },
            patchStatus: @escaping @Sendable (URL) -> SteamClientPatchStatus = {
                SteamClientPatch.status(steamRoot: $0)
            },
            readEnabled: @escaping @Sendable () -> Bool? = {
                UserDefaults.standard.object(forKey: enabledDefaultsKey) as? Bool
            },
            writeEnabled: @escaping @Sendable (Bool) -> Void = {
                UserDefaults.standard.set($0, forKey: enabledDefaultsKey)
            }
        ) {
            self.steamRoot = steamRoot
            self.toolsRoot = toolsRoot ?? SteamCompatTool.userToolsDirectory(steamRoot: steamRoot)
            self.legacyToolsRoot = legacyToolsRoot
            self.configURL = configURL ?? steamRoot.appending(path: "config").appending(path: "config.vdf")
            self.isSteamRunning = isSteamRunning
            self.quitSteam = quitSteam
            self.launchSteam = launchSteam
            self.applyPatch = applyPatch
            self.revertPatch = revertPatch
            self.patchStatus = patchStatus
            self.readEnabled = readEnabled
            self.writeEnabled = writeEnabled
        }

        public static var live: Environment { Environment() }
    }

    /// Whether the user has enabled native Steam integration, inferring `true`
    /// for existing users who previously patched Steam or installed tools.
    public static func isEnabled(environment: Environment = .live) -> Bool {
        if let stored = environment.readEnabled() {
            return stored
        }
        switch environment.patchStatus(environment.steamRoot) {
        case .applied:
            return true
        case let .partiallyApplied(missing):
            // A user upgrading from legacy `steam.cfg` has client + interface
            // patched and only `.manifest` missing.
            let hasAnyPatchedCode = !missing.contains(.client) || !missing.contains(.interface)
            if hasAnyPatchedCode { return true }
        case .steamNotInstalled, .notApplied, .unrecognised:
            break
        }
        return SteamCompatTool.isInstalled(at: environment.toolsRoot)
            || SteamCompatTool.isInstalled(at: environment.legacyToolsRoot)
    }

    /// Computes the current integration state without modifying anything on disk.
    public static func state(environment: Environment = .live) -> SteamIntegrationState {
        let patch = environment.patchStatus(environment.steamRoot)
        switch patch {
        case .steamNotInstalled:
            return .steamNotInstalled
        case let .unrecognised(part):
            return .unsupportedSteamBuild(part)
        case .applied, .notApplied, .partiallyApplied:
            break
        }

        guard isEnabled(environment: environment) else { return .disabled }

        let toolsReady = SteamCompatTool.isInstalled(at: environment.toolsRoot)
        if patch == .applied, toolsReady {
            return .active
        }
        return .needsReapply(steamRunning: environment.isSteamRunning())
    }

    /// Enables native Steam compatibility tools in a single step:
    /// quits Steam if running, patches client + interface + `.installed`
    /// manifests, installs user-directory compatibility tools, cleans legacy
    /// `/usr/local` duplicates, migrates/seeds `config.vdf`, and relaunches
    /// Steam if it was running.
    @discardableResult
    public static func enable(
        whiskyCmd: URL,
        runtimes: [(runtime: String?, label: String?)],
        environment: Environment = .live
    ) async throws -> SteamIntegrationEnableResult {
        switch environment.patchStatus(environment.steamRoot) {
        case .steamNotInstalled:
            throw SteamClientPatchError.steamNotInstalled
        case let .unrecognised(part):
            throw SteamClientPatchError.notFound(part)
        case .applied, .notApplied, .partiallyApplied:
            break
        }

        guard FileManager.default.fileExists(atPath: whiskyCmd.path(percentEncoded: false)) else {
            throw SteamCompatToolError.runnerMissing(whiskyCmd)
        }

        let wasRunning = environment.isSteamRunning()
        if wasRunning {
            try await environment.quitSteam()
        }

        try environment.applyPatch(environment.steamRoot)
        try SteamCompatTool.installAll(
            whiskyCmd: whiskyCmd, runtimes: runtimes, at: environment.toolsRoot
        )
        SteamCompatTool.cleanupLegacySharedTools(at: environment.legacyToolsRoot)

        let keeping = Set(runtimes.map { SteamCompatTool.name(for: $0.runtime) })
        try SteamCompatTool.migrateMappings(in: environment.configURL, keeping: keeping)
        let seeded = try SteamCompatTool.ensureDefaultMapping(in: environment.configURL)

        environment.writeEnabled(true)

        if wasRunning {
            try? await environment.launchSteam()
        }
        return SteamIntegrationEnableResult(
            restartedSteam: wasRunning, seededDefaultMapping: seeded
        )
    }

    /// Reverts the Steam client patch, restores `.installed` manifests, removes
    /// Whisky's compatibility tools, and restarts Steam if it was running.
    public static func disable(environment: Environment = .live) async throws {
        let wasRunning = environment.isSteamRunning()
        if wasRunning {
            try await environment.quitSteam()
        }

        try environment.revertPatch(environment.steamRoot)
        try SteamCompatTool.removeAll(at: environment.toolsRoot)
        SteamCompatTool.cleanupLegacySharedTools(at: environment.legacyToolsRoot)
        environment.writeEnabled(false)

        if wasRunning {
            try? await environment.launchSteam()
        }
    }

    /// Self-heals when integration is enabled:
    /// - If Steam is closed and needs re-applying (after a Steam update or
    ///   legacy migration), silently re-applies the patch, refreshes tools,
    ///   and updates `config.vdf`.
    /// - If Steam is running and needs re-applying, refreshes tools on disk
    ///   without interrupting Steam and returns `.needsReapply(steamRunning: true)`.
    /// - If already active, keeps runtime tools (and mappings when Steam is
    ///   closed) in sync.
    @discardableResult
    public static func healIfNeeded(
        whiskyCmd: URL,
        runtimes: [(runtime: String?, label: String?)],
        environment: Environment = .live
    ) -> SteamIntegrationState {
        let current = state(environment: environment)
        let keeping = Set(runtimes.map { SteamCompatTool.name(for: $0.runtime) })

        switch current {
        case .steamNotInstalled, .disabled, .unsupportedSteamBuild:
            return current

        case .active:
            try? SteamCompatTool.installAll(
                whiskyCmd: whiskyCmd, runtimes: runtimes, at: environment.toolsRoot
            )
            SteamCompatTool.cleanupLegacySharedTools(at: environment.legacyToolsRoot)
            if !environment.isSteamRunning() {
                _ = try? SteamCompatTool.migrateMappings(in: environment.configURL, keeping: keeping)
            }
            return state(environment: environment)

        case let .needsReapply(steamRunning):
            try? SteamCompatTool.installAll(
                whiskyCmd: whiskyCmd, runtimes: runtimes, at: environment.toolsRoot
            )
            SteamCompatTool.cleanupLegacySharedTools(at: environment.legacyToolsRoot)

            guard !steamRunning else {
                return state(environment: environment)
            }

            try? environment.applyPatch(environment.steamRoot)
            _ = try? SteamCompatTool.migrateMappings(in: environment.configURL, keeping: keeping)
            _ = try? SteamCompatTool.ensureDefaultMapping(in: environment.configURL)
            environment.writeEnabled(true)
            return state(environment: environment)
        }
    }
}
