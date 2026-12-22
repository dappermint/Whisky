//
//  SteamClientPatch.swift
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

/// One of the three pieces that keep compatibility tools usable on macOS.
public enum SteamClientPatchPart: String, CaseIterable, Sendable {
    /// Steam's `package/*.installed` verification manifests, kept in sync with
    /// the patched files so startup verification passes without freezing updates.
    case manifest
    /// The compare in `steamclient.dylib` that decides whether compatibility
    /// tools exist at all.
    case client
    /// The check in the interface bundle that hides the Compatibility settings.
    case interface
}

/// What state the macOS Steam client is in.
public enum SteamClientPatchStatus: Equatable, Sendable {
    /// Steam is not installed.
    case steamNotInstalled
    /// Untouched.
    case notApplied
    /// All three parts are in place.
    case applied
    /// Some parts survived and some did not, which is what a Steam update
    /// leaves behind.
    case partiallyApplied(missing: [SteamClientPatchPart])
    /// A part could not be found in the shape this knows how to edit, so the
    /// client has changed too much to patch blindly.
    case unrecognised(SteamClientPatchPart)
}

/// Errors thrown while patching the macOS Steam client.
public enum SteamClientPatchError: LocalizedError, Equatable {
    case steamNotInstalled
    case steamRunning
    case notFound(SteamClientPatchPart)
    case signingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .steamNotInstalled:
            String(localized: "steam.patch.error.notInstalled")
        case .steamRunning:
            String(localized: "steam.patch.error.running")
        case let .notFound(part):
            String(localized: "steam.patch.error.notFound \(part.rawValue)")
        case let .signingFailed(message):
            String(localized: "steam.patch.error.signing \(message)")
        }
    }
}

/// Makes compatibility tools usable in the macOS Steam client, and puts it back.
///
/// Valve builds the whole compatibility manager for macOS and then switches it
/// off with a string compare: `CCompatManager`'s constructor sets a byte to
/// whether the platform reads as Linux, and the only function that asks whether
/// tools are enabled reads that byte and nothing else. No setting reaches it.
/// The interface hides its Compatibility pages behind the same question in
/// JavaScript.
///
/// So three pieces work together: the `steamclient.dylib` gate, the
/// `steamui/library.js` gate, and Steam's `package/*.installed` verification
/// manifests. Updating `.installed` (with a recomputed trailing `SHA1=`) lets
/// startup verification pass without writing `steam.cfg`, so Steam still checks
/// for and installs real updates automatically.
///
/// Nothing here hunts for a fixed offset. The client is found by the shape of
/// the code around the compare, so a Steam update moves it without breaking
/// this, and anything that no longer matches is reported rather than patched.
public enum SteamClientPatch {
    // MARK: - Locations

    static func clientDirectory(steamRoot: URL) -> URL {
        steamRoot
            .appending(path: "Steam.AppBundle")
            .appending(path: "Steam")
            .appending(path: "Contents")
            .appending(path: "MacOS")
    }

    static func dylib(steamRoot: URL) -> URL {
        clientDirectory(steamRoot: steamRoot).appending(path: "steamclient.dylib")
    }

    static func interfaceBundle(steamRoot: URL) -> URL {
        clientDirectory(steamRoot: steamRoot).appending(path: "steamui").appending(path: "library.js")
    }

    /// The bootstrapper reads this from its own directory. A copy in the data
    /// root is ignored and the repair runs anyway, which is a full afternoon's
    /// worth of confusing evidence.
    static func inhibitFile(steamRoot: URL) -> URL {
        clientDirectory(steamRoot: steamRoot).appending(path: "steam.cfg")
    }

    static func backup(of url: URL) -> URL {
        url.appendingPathExtension("valve-original")
    }

    static let inhibitContents = """
    BootStrapperInhibitAll=enable
    BootStrapperInhibitClientChecksum=enable
    BootStrapperInhibitUpdateOnLaunch=enable

    """

    // MARK: - Status

    /// What state the client is in, without changing anything.
    public static func status(steamRoot: URL = HostSteam.defaultRoot) -> SteamClientPatchStatus {
        guard HostSteam.installRoot(at: steamRoot) != nil else { return .steamNotInstalled }

        let client = clientState(steamRoot: steamRoot)
        if client == .unrecognised { return .unrecognised(.client) }

        let interface = interfaceState(steamRoot: steamRoot)
        if interface == .unrecognised { return .unrecognised(.interface) }

        var missing: [SteamClientPatchPart] = []
        if !isManifestSynced(steamRoot: steamRoot) { missing.append(.manifest) }
        if client == .patchable { missing.append(.client) }
        if interface == .patchable { missing.append(.interface) }

        if missing.isEmpty { return .applied }
        if client == .patchable, interface == .patchable { return .notApplied }
        return .partiallyApplied(missing: missing)
    }

    /// Whether anything has to be done, which is the question a menu item asks.
    public static func needsApplying(steamRoot: URL = HostSteam.defaultRoot) -> Bool {
        switch status(steamRoot: steamRoot) {
        case .notApplied, .partiallyApplied: true
        case .applied, .steamNotInstalled, .unrecognised: false
        }
    }

    enum PartState { case patched, patchable, unrecognised }

    static func isInhibited(steamRoot: URL) -> Bool {
        guard let text = try? String(contentsOf: inhibitFile(steamRoot: steamRoot), encoding: .utf8)
        else { return false }
        return text.contains("BootStrapperInhibitClientChecksum=enable")
    }

    static func clientState(steamRoot: URL) -> PartState {
        guard let data = try? Data(contentsOf: dylib(steamRoot: steamRoot)),
              let slice = MachOImage.arm64Slice(of: data),
              let gate = findCompatGate(in: data, slice: slice)
        else { return .unrecognised }
        return gate.isPatched ? .patched : .patchable
    }

    static func interfaceState(steamRoot: URL) -> PartState {
        guard let source = try? String(contentsOf: interfaceBundle(steamRoot: steamRoot), encoding: .utf8)
        else { return .unrecognised }
        if interfaceGate(in: source) != nil { return .patchable }
        return isInterfaceOpened(source) ? .patched : .unrecognised
    }

    // MARK: - Applying

    /// Applies whatever is missing, leaving anything already done alone.
    ///
    /// Updates `package/*.installed` so startup verification passes without
    /// `steam.cfg`, and cleans up any legacy Whisky `steam.cfg` so Steam can
    /// resume automatic updates.
    ///
    /// - Throws: ``SteamClientPatchError``.
    public static func apply(steamRoot: URL = HostSteam.defaultRoot) throws {
        guard HostSteam.installRoot(at: steamRoot) != nil else {
            throw SteamClientPatchError.steamNotInstalled
        }
        guard !HostSteamProcess.isRunning() else { throw SteamClientPatchError.steamRunning }

        try applyClientPatch(steamRoot: steamRoot)
        try applyInterfacePatch(steamRoot: steamRoot)
        try syncInstalledManifests(steamRoot: steamRoot)
        removeLegacyInhibitIfOwned(steamRoot: steamRoot)
    }

    static func applyClientPatch(steamRoot: URL) throws {
        let target = dylib(steamRoot: steamRoot)
        guard let data = try? Data(contentsOf: target),
              let slice = MachOImage.arm64Slice(of: data),
              let gate = findCompatGate(in: data, slice: slice)
        else { throw SteamClientPatchError.notFound(.client) }
        if gate.isPatched { return }

        try refreshBackup(of: target)

        var patched = data
        patched.replaceSubrange(
            gate.fileOffset ..< gate.fileOffset + 4, with: MachOImage.movImmediateOne(register: gate.register)
        )
        // Staged, so the real dylib is only ever replaced by a signed copy:
        // patching in place and resigning after leaves a library dyld refuses
        // if the resign fails, with the bootstrapper repair already inhibited.
        let staging = target.appendingPathExtension("patching")
        try? FileManager.default.removeItem(at: staging)
        try patched.write(to: staging)
        do {
            try resign(staging, identifier: target.lastPathComponent)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
        _ = try FileManager.default.replaceItemAt(target, withItemAt: staging)
    }

    static func applyInterfacePatch(steamRoot: URL) throws {
        let target = interfaceBundle(steamRoot: steamRoot)
        guard let source = try? String(contentsOf: target, encoding: .utf8)
        else { throw SteamClientPatchError.notFound(.interface) }
        guard let gate = interfaceGate(in: source) else {
            if isInterfaceOpened(source) { return }
            throw SteamClientPatchError.notFound(.interface)
        }

        try refreshBackup(of: target)

        try source.replacingCharacters(in: gate.range, with: openedInterfaceGate(named: gate.name))
            .write(to: target, atomically: true, encoding: .utf8)
    }

    /// Replaces any stored backup with `url` as it is now. Only called while
    /// the file on disk is unpatched, so it is always the right thing to keep:
    /// a backup kept just because one exists goes stale the moment Steam
    /// updates itself, and revert would then downgrade the client.
    static func refreshBackup(of url: URL) throws {
        let backup = backup(of: url)
        try? FileManager.default.removeItem(at: backup)
        try FileManager.default.copyItem(at: url, to: backup)
    }

    /// Puts everything back and restores the verification manifests.
    public static func revert(steamRoot: URL = HostSteam.defaultRoot) throws {
        guard !HostSteamProcess.isRunning() else { throw SteamClientPatchError.steamRunning }

        for target in [dylib(steamRoot: steamRoot), interfaceBundle(steamRoot: steamRoot)] {
            let backup = backup(of: target)
            guard FileManager.default.fileExists(atPath: backup.path(percentEncoded: false))
            else { continue }
            _ = try FileManager.default.replaceItemAt(target, withItemAt: backup)
        }
        try syncInstalledManifests(steamRoot: steamRoot)
        removeLegacyInhibitIfOwned(steamRoot: steamRoot)
    }

    // MARK: - The client's gate

    /// Where the compatibility gate is, and whether it is already open.
    struct CompatGate: Equatable {
        /// Byte offset of the instruction that decides the answer.
        let fileOffset: Int
        /// The register it writes, which the replacement has to write too.
        let register: UInt32
        /// Whether that instruction has already been replaced.
        let isPatched: Bool
    }

    /// Finds the compare that decides whether compatibility tools exist.
    ///
    /// The shape, rather than an address, because an address only holds until
    /// the next Steam update:
    ///
    /// ```
    /// adrp x1, <page of "linux">     ; a reference to the string
    /// add  x1, x1, #<offset>
    /// bl   _V_strnicmp               ; a few instructions later
    /// cmp  w0, #0
    /// cset wN, eq                    ; <- the answer
    /// strb wN, [xM, #imm]            ; stored on the manager
    /// ```
    ///
    /// A `mov wN, #1` where the `cset` was is the patch, and finding one there
    /// is how an already-patched client is recognised.
    static func findCompatGate(in data: Data, slice: MachOImage.Slice) -> CompatGate? {
        guard let text = MachOImage.section(named: "__text", segment: "__TEXT", in: data, slice: slice),
              let linux = MachOImage.address(of: "linux", in: data, slice: slice)
        else { return nil }

        let instructions = MachOImage.instructions(in: data, section: text)
        var pendingPages: [UInt32: UInt64] = [:]

        for (index, insn) in instructions.enumerated() {
            if let (register, page) = Arm64.adrp(insn, at: text.address &+ UInt64(index * 4)) {
                pendingPages[register] = page
                continue
            }
            guard let add = Arm64.addImmediate(insn),
                  let page = pendingPages[add.source],
                  page &+ UInt64(add.immediate) == linux
            else { continue }

            // The compare follows within a handful of instructions.
            for lookahead in (index + 1) ..< min(index + 10, instructions.count - 1) {
                let candidate = instructions[lookahead]
                let next = instructions[lookahead + 1]
                guard let stored = Arm64.storeByteRegister(next) else { continue }

                if let set = Arm64.csetEqual(candidate), set == stored {
                    return CompatGate(
                        fileOffset: text.fileOffset + lookahead * 4, register: set, isPatched: false
                    )
                }
                if let moved = Arm64.movImmediateOneRegister(candidate), moved == stored {
                    return CompatGate(
                        fileOffset: text.fileOffset + lookahead * 4, register: moved, isPatched: true
                    )
                }
            }
        }
        return nil
    }

    // MARK: - Signing

    /// Signs an edited file ad hoc, because the edit invalidates Valve's
    /// signature and dyld then refuses to load it.
    ///
    /// The stale signature is removed first: signing over it fails with "main
    /// executable failed strict validation". And a fresh copy is signed rather
    /// than the file in place, because `codesign` refuses anything carrying
    /// `com.apple.provenance`, which cannot be removed from a file that has it.
    static func resign(_ url: URL, identifier: String? = nil) throws {
        let staging = url.appendingPathExtension("signing")
        try? FileManager.default.removeItem(at: staging)
        try FileManager.default.copyItem(at: url, to: staging)
        defer { try? FileManager.default.removeItem(at: staging) }

        try run("/usr/bin/xattr", ["-c", staging.path(percentEncoded: false)])
        try? run("/usr/bin/codesign", ["--remove-signature", staging.path(percentEncoded: false)])
        var arguments = ["-f", "-s", "-"]
        if let identifier {
            arguments += ["-i", identifier]
        }
        arguments.append(staging.path(percentEncoded: false))
        try run("/usr/bin/codesign", arguments)

        _ = try FileManager.default.replaceItemAt(url, withItemAt: staging)
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice

        try process.run()
        let data = try? errors.fileHandleForReading.readToEnd()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let message = data.flatMap { String(bytes: $0, encoding: .utf8) } ?? ""
            throw SteamClientPatchError.signingFailed(
                message.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }
}
