//
//  SteamSettingsSection.swift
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

import SwiftUI
import WhiskyKit

/// One-toggle native macOS Steam integration: patches the client without
/// freezing updates, installs Whisky into Steam's user-writable tools folder,
/// and keeps compatibility tools active after Steam self-updates.
struct SteamSettingsSection: View {
    @ObservedObject private var monitor = SteamIntegrationMonitor.shared

    private var toggleBinding: Binding<Bool> {
        Binding(
            get: {
                switch monitor.state {
                case .active, .needsReapply:
                    true
                case .disabled, .steamNotInstalled, .unsupportedSteamBuild:
                    false
                }
            },
            set: { enabled in
                if enabled {
                    monitor.enable()
                } else {
                    monitor.disable()
                }
            }
        )
    }

    private var toggleDisabled: Bool {
        if monitor.isBusy { return true }
        switch monitor.state {
        case .steamNotInstalled, .unsupportedSteamBuild:
            return true
        case .active, .disabled, .needsReapply:
            return false
        }
    }

    var body: some View {
        Section {
            Toggle("settings.steam.toggle", isOn: toggleBinding)
                .disabled(toggleDisabled)

            HStack(spacing: 8) {
                statusRow
                Spacer()
                if monitor.isBusy {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    actionButton
                }
            }
        } header: {
            Text("settings.steam.title")
        } footer: {
            Text("settings.steam.footer")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .task {
            monitor.healInBackground()
        }
        .alert(
            "steam.patch.menu",
            isPresented: Binding(
                get: { monitor.errorMessage != nil },
                set: { if !$0 { monitor.errorMessage = nil } }
            )
        ) {
            Button("button.ok", role: .cancel) {}
        } message: {
            Text(monitor.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        switch monitor.state {
        case .active:
            Label("settings.steam.status.active", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.caption)
        case .needsReapply(steamRunning: true):
            Label("settings.steam.status.needsRestart", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                .foregroundStyle(.orange)
                .font(.caption)
        case .needsReapply(steamRunning: false):
            Label("settings.steam.status.needsReapply", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                .foregroundStyle(.orange)
                .font(.caption)
        case .disabled:
            Text("settings.steam.status.disabled")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .steamNotInstalled:
            Text("settings.steam.status.notInstalled")
                .font(.caption)
                .foregroundStyle(.secondary)
        case let .unsupportedSteamBuild(part):
            Label(
                String(localized: "steam.patch.error.notFound \(part.rawValue)"),
                systemImage: "exclamationmark.triangle.fill"
            )
            .foregroundStyle(.orange)
            .font(.caption)
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        switch monitor.state {
        case .needsReapply(steamRunning: true):
            Button("settings.steam.action.restartAndReapply") {
                monitor.enable()
            }
            .controlSize(.small)
        case .needsReapply(steamRunning: false):
            Button("settings.steam.action.reapply") {
                monitor.enable()
            }
            .controlSize(.small)
        case .active where !HostSteamProcess.isRunning():
            Button("settings.steam.action.openSteam") {
                monitor.openSteam()
            }
            .controlSize(.small)
        case .active, .disabled, .steamNotInstalled, .unsupportedSteamBuild:
            EmptyView()
        }
    }
}
