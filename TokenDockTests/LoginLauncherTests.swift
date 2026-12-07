import XCTest
@testable import TokenDock

final class LoginLauncherTests: XCTestCase {
    func makeTempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func test_claude_script_content() {
        XCTAssertEqual(LoginLauncher.scriptContent(for: .login(.claude)), "#!/bin/zsh -l\nclaude auth login\n")
    }

    func test_codex_script_content() {
        XCTAssertEqual(LoginLauncher.scriptContent(for: .login(.codex)), "#!/bin/zsh -l\ncodex login\n")
    }

    func test_claude_logout_script_content() {
        XCTAssertEqual(LoginLauncher.scriptContent(for: .logout(.claude)), "#!/bin/zsh -l\nclaude auth logout\n")
    }

    func test_codex_logout_script_content() {
        XCTAssertEqual(LoginLauncher.scriptContent(for: .logout(.codex)), "#!/bin/zsh -l\ncodex logout\n")
    }

    func test_writeScript_writes_executable_file_with_expected_name_and_content() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = try LoginLauncher.writeScript(for: .login(.codex), in: dir)

        XCTAssertEqual(url.lastPathComponent, "TokenDock-login-codex.command")
        let content = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(content, "#!/bin/zsh -l\ncodex login\n")

        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let permissions = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(permissions, 0o700)
    }

    func test_writeScript_writes_logout_script_with_expected_name_content_and_permissions() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = try LoginLauncher.writeScript(for: .logout(.claude), in: dir)

        XCTAssertEqual(url.lastPathComponent, "TokenDock-logout-claude.command")
        let content = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(content, "#!/bin/zsh -l\nclaude auth logout\n")

        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let permissions = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(permissions, 0o700)
    }

    func test_launch_opens_the_written_script_in_the_given_directory() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        var openedURL: URL?
        let ok = LoginLauncher.launch(.login(.claude), directory: dir) { url in
            openedURL = url
        }

        XCTAssertTrue(ok)
        XCTAssertEqual(openedURL, dir.appendingPathComponent("TokenDock-login-claude.command"))
    }

    func test_launch_reports_write_failure_and_does_not_open() {
        let missingDir = makeTempDir().appendingPathComponent("does-not-exist")
        defer { try? FileManager.default.removeItem(at: missingDir.deletingLastPathComponent()) }

        var opened = false
        let ok = LoginLauncher.launch(.logout(.codex), directory: missingDir) { _ in opened = true }

        XCTAssertFalse(ok)
        XCTAssertFalse(opened)
    }

    // MARK: - logoutConfirmMessage (Accounts タブの「CLI からもログアウト…」確認文言)

    func test_claude_logout_confirm_message() {
        XCTAssertEqual(
            Provider.claude.logoutConfirmMessage,
            "Claude Code からもログアウトします。ターミナルで使っている Claude Code も使えなくなります。よろしいですか？"
        )
    }

    func test_codex_logout_confirm_message() {
        XCTAssertEqual(
            Provider.codex.logoutConfirmMessage,
            "Codex からもログアウトします。ターミナルで使っている Codex も使えなくなります。よろしいですか？"
        )
    }
}
