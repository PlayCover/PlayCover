//
//  PlayAppExtensions.swift
//  PlayCover
//
//  Created by TheMoonThatRises on 10/2/23.
//

import Foundation

extension PlayApp {
    func loadDiscordIPC() {
        if self.container.doesExist() {
            let appTmp = self.container.containerUrl.appendingPathComponent("Data")
                .appendingPathComponent("tmp")

            try? FileManager.default.createDirectory(at: appTmp, withIntermediateDirectories: false)

            appTmp.enumerateContents { url, _ in
                if url.lastPathComponent.range(of: "discord-ipc-[0-9]", options: .regularExpression) != nil {
                    do {
                        try FileManager.default.removeItem(at: url)
                    } catch {
                        print("failed to remove discord ipc: \(error)")
                    }
                }
            }

            guard self.settings.settings.discordActivity.enable else {
                return
            }

            let userTmp = FileManager.default.temporaryDirectory.path

            for ipcPort in 0..<10 {
                let socketPath = userTmp + "/discord-ipc-\(ipcPort)"
                if FileManager.default.fileExists(atPath: socketPath) {
                    do {
                        try FileManager.default.createSymbolicLink(atPath: appTmp
                            .appendingPathComponent("discord-ipc-\(ipcPort)").path,
                                                                   withDestinationPath: socketPath)
                        print("Successfully linked discordipc for \(self.info.bundleIdentifier)")
                        return
                    } catch {
                        print(error)
                        continue
                    }
                }
            }

            print("Unable to link discordipc for \(self.info.bundleIdentifier)")
        }
    }

    func createAlias() {
        do {
            try FileManager.default.createDirectory(atPath: aliasURL.path,
                                                    withIntermediateDirectories: true,
                                                    attributes: nil)
            let iconStems = aliasIconStems()
            url.enumerateContents(options: [.skipsSubdirectoryDescendants]) { ctxUrl, _ in
                let fileName = ctxUrl.lastPathComponent
                let aliasItem = self.aliasURL.appendingPathComponent(fileName)

                // LaunchServices and IconServices on macOS 27 reject symlinks pointing outside
                // the alias bundle for Info.plist (-54 permErr) and icon resources (blank
                // placeholder icon). Copy those files (APFS CoW clone) while keeping all other
                // bundle contents symlinked; the alias is rebuilt on init and before launch.
                if PlayApp.shouldCopyItemForAlias(fileName: fileName, iconStems: iconStems) {
                    try FileManager.default.copyItem(at: ctxUrl, to: aliasItem)
                } else {
                    try FileManager.default.createSymbolicLink(at: aliasItem,
                                                               withDestinationURL: ctxUrl)
                }
            }
        } catch {
            Log.shared.log(error.localizedDescription)
        }
    }

    private func aliasIconStems() -> Set<String> {
        var rawNames = ["CFBundleIcons", "CFBundleIcons~ipad", "CFBundleIcons~iphone"]
            .compactMap { info[dictionary: $0]?["CFBundlePrimaryIcon"] as? [String: Any] }
            .flatMap { primary -> [String] in
                var names = primary["CFBundleIconFiles"] as? [String] ?? []
                if let iconName = primary["CFBundleIconName"] as? String {
                    names.append(iconName)
                }
                return names
            }

        rawNames.append(contentsOf: info[strings: "CFBundleIconFiles"] ?? [])
        rawNames.append(contentsOf: [
            info[string: "CFBundleIconFile"],
            info[string: "CFBundleIconName"]
        ].compactMap { $0 })

        let stems = Set(
            rawNames
                .filter { !$0.contains("/") }
                .map { PlayApp.stripIconExtension($0) }
                .filter { !$0.isEmpty }
        )
        return stems.isEmpty ? ["AppIcon", "Icon"] : stems
    }

    private static func stripIconExtension(_ name: String) -> String {
        let lower = name.lowercased()
        for ext in [".png", ".icns", ".icon"] where lower.hasSuffix(ext) {
            return String(name.dropLast(ext.count))
        }
        return name
    }

    private static func shouldCopyItemForAlias(fileName: String, iconStems: Set<String>) -> Bool {
        if fileName == "Info.plist" || fileName == "Assets.car" {
            return true
        }

        let lower = fileName.lowercased()
        if lower.hasSuffix(".icns") || lower.hasSuffix(".icon") {
            return true
        }

        guard lower.hasSuffix(".png") else {
            return false
        }

        let fileStem = String(fileName.dropLast(4))
        return iconStems.contains { stem in
            guard fileStem.hasPrefix(stem) else { return false }
            if fileStem.count == stem.count {
                return true
            }
            let nextChar = fileStem[fileStem.index(fileStem.startIndex, offsetBy: stem.count)]
            return nextChar == "@" || nextChar == "~" || nextChar == "-" || (nextChar.isASCII && nextChar.isNumber)
        }
    }

    func removeAlias() {
        FileManager.default.delete(at: aliasURL)
    }
}
