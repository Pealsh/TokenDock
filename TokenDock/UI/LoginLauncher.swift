import AppKit
import Foundation

/// The CLI login/logout flow for each provider.
extension Provider {
    var loginScriptFilename: String {
        switch self {
        case .claude: return "TokenDock-login-claude.command"
        case .codex: return "TokenDock-login-codex.command"
        }
    }

    var logoutScriptFilename: String {
        switch self {
        case .claude: return "TokenDock-logout-claude.command"
        case .codex: return "TokenDock-logout-codex.command"
        }
    }

    var loginCommandLine: String {
        switch self {
        case .claude: return "claude auth login"
        case .codex: return "codex login"
        }
    }

    var logoutCommandLine: String {
        switch self {
        case .claude: return "claude auth logout"
        case .codex: return "codex logout"
        }
    }

    /// The CLI's own name, as spoken of in the logout confirmation's
    /// wording (spec §2) — Claude's CLI is still called "Claude Code"
    /// there, Codex's just "Codex".
    var cliDisplayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        }
    }

    /// The Accounts tab's "CLI からもログアウト…" confirmation text (spec §2,
    /// verbatim for Claude).
    var logoutConfirmMessage: String {
        logoutConfirmMessage(language: .japanese)
    }

    func logoutConfirmMessage(language: AppLanguage) -> String {
        language.text("%1$@ からもログアウトします。ターミナルで使っている %1$@ も使えなくなります。よろしいですか？", cliDisplayName)
    }
}

/// A CLI command TokenDock can launch for a provider: either sign in, or
/// sign out of the CLI entirely (`AccountsModel`'s "CLI からもログアウト").
enum LauncherCommand: Equatable {
    case login(Provider)
    case logout(Provider)
}

extension LauncherCommand {
    var provider: Provider {
        switch self {
        case .login(let provider), .logout(let provider): return provider
        }
    }

    var scriptFilename: String {
        switch self {
        case .login(let provider): return provider.loginScriptFilename
        case .logout(let provider): return provider.logoutScriptFilename
        }
    }

    var commandLine: String {
        switch self {
        case .login(let provider): return provider.loginCommandLine
        case .logout(let provider): return provider.logoutCommandLine
        }
    }
}

/// Opens a provider's CLI login/logout in Terminal, without any
/// Automation/AppleScript permission: writes a `.command` file and hands
/// it to `NSWorkspace`, which Terminal runs like any double-clicked
/// script. TokenDock never judges success/failure itself — the next API
/// poll picks up the new (or cleared) credentials on its own.
enum LoginLauncher {
    static func scriptContent(for command: LauncherCommand) -> String {
        "#!/bin/zsh -l\n\(command.commandLine)\n"
    }

    /// Writes the command's script into `directory` and makes it
    /// executable (owner-only). Doesn't open it — `launch` does that in
    /// production; tests call this directly to inspect the file.
    @discardableResult
    static func writeScript(for command: LauncherCommand, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(command.scriptFilename)
        try scriptContent(for: command).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }

    /// Writes the script into `directory` and opens it. Returns `false`
    /// (without opening anything) when the script couldn't be written, so
    /// the caller can signal the failure.
    @discardableResult
    static func launch(
        _ command: LauncherCommand,
        directory: URL = FileManager.default.temporaryDirectory,
        open: (URL) -> Void = { NSWorkspace.shared.open($0) }
    ) -> Bool {
        guard let url = try? writeScript(for: command, in: directory) else { return false }
        open(url)
        return true
    }
}
