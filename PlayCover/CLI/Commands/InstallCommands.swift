//
//  InstallCommands.swift
//  PlayCover
//

import Foundation
import ArgumentParser

struct InstallCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "install",
        abstract: "Install an IPA file"
    )

    @Argument(help: "Path to the .ipa file")
    var ipaPath: String

    @Flag(name: .long, help: "Install PlayTools into the app")
    var playTools = false

    @Flag(name: .long, help: "Do not install PlayTools into the app")
    var noPlayTools = false

    @Option(name: .long, help: "App category (e.g. games, utilities)")
    var category: String?

    func run() throws {
        if playTools && noPlayTools {
            throw ValidationError("Use either --play-tools or --no-play-tools, not both.")
        }
        var options = InstallOptions()
        // Never leave this nil in CLI mode: nil would fall through to the GUI
        // alert path. Without flags, use the stored preference like before.
        options.installPlayTools = playTools
            ? true
            : (noPlayTools ? false : InstallPreferences.shared.alwaysInstallPlayTools)

        if let category = category {
            guard let parsed = CLICommandUtils.parseCategory(category) else {
                throw ValidationError("Unknown category: \(category)")
            }
            options.applicationType = parsed
        }

        let url = URL(fileURLWithPath: (ipaPath as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            CLIOut.error("File not found: \(url.path)")
            CLIOut.exit(.badArguments)
        }

        // CLI mode no longer installs PlayTools from AppsVM's initializer, so
        // make sure the framework is on disk before the IPA references it.
        if !noPlayTools {
            installPlayToolsOrExit()
        }

        var resultURL: URL?
        CLIContext.waitForCompletion { done in
            Installer.install(ipaUrl: url, export: false, options: options) { finalURL in
                resultURL = finalURL
                done()
            }
        }
        CLIProgressRenderer.shared.terminateLineIfNeeded()

        guard let resultURL = resultURL else {
            CLIOut.exit(.generalError)
        }

        verifyPlayToolsInjection(in: resultURL)

        AppsVM.shared.fetchApps()
        CLIOut.line("Installed: \(resultURL.path)")
        CLIOut.exit(.success)
    }

    private func installPlayToolsOrExit() {
        do {
            try PlayTools.installOnSystem()
        } catch {
            CLIOut.error(error.localizedDescription)
            CLIOut.exit(.generalError)
        }
        if (try? PlayTools.isInstalled()) != true {
            CLIOut.error("PlayTools is not installed; aborting install")
            CLIOut.exit(.generalError)
        }
    }

    /// The injection callback reports failures asynchronously; verify the load
    /// command is present before claiming success.
    private func verifyPlayToolsInjection(in appURL: URL) {
        guard !noPlayTools else { return }
        let infoURL = appURL.appendingPathComponent("Info").appendingPathExtension("plist")
        let info = AppInfo(contentsOf: infoURL)
        let executable = try? PlayTools.installedInExec(
            atURL: appURL.appendingPathComponent(info.executableName))
        if executable == false {
            CLIOut.error("PlayTools was not injected into \(appURL.lastPathComponent)")
            CLIOut.exit(.generalError)
        }
    }
}

struct ExportCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "export",
        abstract: "Inject PlayTools into an IPA and export it"
    )

    @Argument(help: "Path to the .ipa file")
    var ipaPath: String

    @Option(name: [.short, .long], help: "Output path of the exported .ipa")
    var output: String

    func run() throws {
        let url = URL(fileURLWithPath: (ipaPath as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            CLIOut.error("File not found: \(url.path)")
            CLIOut.exit(.badArguments)
        }

        var resultURL: URL?
        let options = InstallOptions(installPlayTools: InstallPreferences.shared.alwaysInstallPlayTools)
        CLIContext.waitForCompletion { done in
            Installer.install(ipaUrl: url, export: true, options: options) { finalURL in
                resultURL = finalURL
                done()
            }
        }
        CLIProgressRenderer.shared.terminateLineIfNeeded()

        guard let resultURL = resultURL else {
            CLIOut.exit(.generalError)
        }

        let destination = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: resultURL, to: destination)
        } catch {
            CLIOut.error(error.localizedDescription)
            CLIOut.exit(.generalError)
        }
        CLIOut.line("Exported: \(destination.path)")
        CLIOut.exit(.success)
    }
}

enum CLICommandUtils {
    static func parseCategory(_ value: String) -> LSApplicationCategoryType? {
        let raw = value.contains(".") ? value : "public.app-category.\(value.lowercased())"
        return LSApplicationCategoryType(rawValue: raw)
    }
}
