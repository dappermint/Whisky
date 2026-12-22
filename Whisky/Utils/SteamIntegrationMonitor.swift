//
//  SteamIntegrationMonitor.swift
//  Whisky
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

import AppKit
import Foundation
import os.log
import WhiskyKit

private let logger = Logger(
    subsystem: Bundle.whiskyBundleIdentifier, category: "SteamIntegrationMonitor"
)

/// Watches the native macOS Steam installation so Whisky keeps compatibility
/// tools active across automatic Steam updates and runtime changes.
@MainActor
final class SteamIntegrationMonitor: ObservableObject {
    static let shared = SteamIntegrationMonitor()

    private static let steamBundleIdentifier = "com.valvesoftware.steam"

    @Published private(set) var state: SteamIntegrationState = .disabled
    @Published private(set) var isBusy = false
    @Published var errorMessage: String?
    @Published var bannerDismissed = false

    private var started = false
    private var packageDirectoryDescriptor: Int32 = -1
    private var packageWatchSource: DispatchSourceFileSystemObject?
    private var pendingWatchWork: Task<Void, Never>?
    private var workspaceObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?

    private init() {}

    /// Starts watching Steam's package directory and app lifecycle, then runs
    /// an initial background heal/refresh.
    func start() {
        guard !started else { return }
        started = true

        installPackageWatcher()

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Self.steamBundleIdentifier else { return }
            Task { @MainActor [weak self] in
                // Give steam_osx a brief moment to finish flushing config.vdf on exit.
                try? await Task.sleep(for: .milliseconds(500))
                self?.healInBackground()
            }
        }

        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.healInBackground()
            }
        }

        healInBackground()
    }

    /// Recomputes integration state off the main thread.
    func refresh() {
        Task {
            let computed = await Task.detached(priority: .utility) {
                SteamIntegration.state()
            }.value
            state = computed
            if computed != .needsReapply(steamRunning: true) {
                bannerDismissed = false
            }
        }
    }

    /// Runs silent self-healing off the main thread when integration is enabled
    /// (re-applying automatically when Steam is closed, refreshing runtime tools
    /// in place when Steam is open).
    func healInBackground() {
        guard !isBusy else { return }
        guard let whiskyCmd = Bundle.main.url(forResource: "WhiskyCmd", withExtension: nil) else {
            refresh()
            return
        }
        let runtimes = Self.installedRuntimeDescriptors()
        Task {
            let updated = await Task.detached(priority: .utility) {
                SteamIntegration.healIfNeeded(whiskyCmd: whiskyCmd, runtimes: runtimes)
            }.value
            state = updated
            if updated != .needsReapply(steamRunning: true) {
                bannerDismissed = false
            }
        }
    }

    /// Enables or re-applies native Steam compatibility in one shot.
    func enable() {
        guard !isBusy else { return }
        guard let whiskyCmd = Bundle.main.url(forResource: "WhiskyCmd", withExtension: nil) else {
            errorMessage = String(localized: "steam.compattool.error.runnerMissing WhiskyCmd")
            return
        }
        let runtimes = Self.installedRuntimeDescriptors()
        isBusy = true
        errorMessage = nil

        Task {
            defer { isBusy = false }
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    try await SteamIntegration.enable(whiskyCmd: whiskyCmd, runtimes: runtimes)
                }.value
                installPackageWatcher()
                bannerDismissed = false
                state = await Task.detached(priority: .utility) { SteamIntegration.state() }.value
            } catch {
                logger.error("Failed to enable Steam integration: \(error.localizedDescription)")
                errorMessage = error.localizedDescription
                state = await Task.detached(priority: .utility) { SteamIntegration.state() }.value
            }
        }
    }

    /// Reverts Steam's files and removes Whisky's compatibility tools.
    func disable() {
        guard !isBusy else { return }
        isBusy = true
        errorMessage = nil

        Task {
            defer { isBusy = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try await SteamIntegration.disable()
                }.value
                bannerDismissed = false
                state = await Task.detached(priority: .utility) { SteamIntegration.state() }.value
            } catch {
                logger.error("Failed to disable Steam integration: \(error.localizedDescription)")
                errorMessage = error.localizedDescription
                state = await Task.detached(priority: .utility) { SteamIntegration.state() }.value
            }
        }
    }

    func openSteam() {
        Task {
            do {
                try await HostSteamProcess.launch(debugging: false)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Helpers

    private static func installedRuntimeDescriptors() -> [(runtime: String?, label: String?)] {
        let runtimes = WhiskyWineInstaller.installedRuntimes()
        if runtimes.isEmpty {
            return [(nil, nil)]
        }
        return runtimes.map { ($0.runtime, $0.isDefault ? nil : $0.displayName) }
    }

    private func installPackageWatcher() {
        guard packageWatchSource == nil else { return }
        let packageDir = HostSteam.defaultRoot
            .appending(path: "Steam.AppBundle")
            .appending(path: "Steam")
            .appending(path: "Contents")
            .appending(path: "MacOS")
            .appending(path: "package")
        let descriptor = open(packageDir.path(percentEncoded: false), O_EVTONLY)
        guard descriptor >= 0 else { return }
        packageDirectoryDescriptor = descriptor

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .rename, .extend],
            queue: .global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleDebouncedHeal()
            }
        }
        source.setCancelHandler {
            close(descriptor)
        }
        packageWatchSource = source
        source.resume()
    }

    private func scheduleDebouncedHeal() {
        pendingWatchWork?.cancel()
        pendingWatchWork = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.healInBackground()
        }
    }
}
