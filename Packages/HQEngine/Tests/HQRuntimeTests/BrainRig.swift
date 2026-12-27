import Foundation
import HQAdapters
import HQModel

@testable import HQRuntime

/// A home with stand-ins: `bin` is where HQ looks, `calls` is every way they were started.
struct BrainRig {
    let root: OfficeRig
    let bin: URL
    let home: URL
    var office: Office { root.office }
    var calls: [String] {
        ((try? String(contentsOf: home.appending(path: "calls"), encoding: .utf8)) ?? "")
            .split(separator: "\n").map(String.init)
    }

    init(installed: Bool = false, runner: LocalRunner = LocalRunner(port: 1), staff: URL? = nil) throws {
        let base = URL(filePath: "/private/tmp/hq-brains-\(UUID().uuidString.prefix(8))")
        let (bin, home) = (base.appending(path: "bin"), base.appending(path: "home"))
        for folder in [bin, home] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        (self.bin, self.home) = (bin, home)
        let shell = base.appending(path: "shell")
        try Self.write(Self.shell(bin: bin), to: shell)
        root = try OfficeRig { setup in
            setup.home = home
            if let staff { setup.staffSource = staff }
            setup.environment["OPENAI_API_KEY"] = "sk-owner-secret"
            setup.brains.folders = [bin]
            setup.brains.shell = shell
            setup.brains.runner = runner
        }
        if installed { try install() }
    }

    func install() throws { for name in ["codex", "gemini"] { try Self.write(Self.program, to: file(name)) } }
    func file(_ name: String) -> URL { bin.appending(path: name) }
    /// Tells the stand-ins how to behave.
    func set(_ flag: String, _ text: String = "yes") throws {
        try text.write(to: home.appending(path: flag), atomically: true, encoding: .utf8)
    }
    func unset(_ flag: String) throws { try FileManager.default.removeItem(at: home.appending(path: flag)) }

    func line(_ brain: Brain = .codex) async -> BrainLine? {
        await office.brainLines().first { $0.brain == brain }
    }

    /// Waits until the brain is done with what it does now.
    func settled(_ brain: Brain = .codex) async -> BrainLine.State? {
        while let work = await office.brainWork[brain] { await work.value }
        return await line(brain)?.state
    }

    func tearDown() async {
        await root.tearDown()
        try? FileManager.default.removeItem(at: bin.deletingLastPathComponent())
    }

    func unsetProgram() throws {
        for name in ["codex", "gemini"] { try FileManager.default.removeItem(at: file(name)) }
    }

    static func write(_ text: String, to file: URL) throws {
        try text.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }

    /// The owner's login shell: `npm install` puts the stand-in where HQ looks.
    static func shell(bin: URL) -> String {
        """
        #!/bin/sh
        echo "shell $*" >> "$HOME/calls"
        [ -f "$HOME/no-npm" ] && exit 127
        echo "added 1 package"
        [ -f "$HOME/npm-fails" ] && exit 9
        /bin/cp "$HOME/program" "\(bin.path)/codex" && /bin/chmod 755 "\(bin.path)/codex"
        """
    }

    /// Both programs in one: signed in while `$HOME/signed-in` exists. The sign-in prints a token, as a careless
    /// program might, and it is the program that opens the browser.
    static let program = #"""
        #!/bin/sh
        me=$(/usr/bin/basename "$0")
        echo "$me $*" | /usr/bin/head -1 | /usr/bin/cut -c1-60 >> "$HOME/calls"
        /usr/bin/env | /usr/bin/grep -c API_KEY >> "$HOME/keys"
        signin() {
          echo "browser opened by $me" >> "$HOME/calls"; echo "token=tok-SECRET-123"
          while [ ! -f "$HOME/answer" ]; do /bin/sleep 0.05; done
          [ "$(/bin/cat "$HOME/answer")" = yes ] && echo yes > "$HOME/signed-in"
        }
        test_run() {
          tag=$1; ws=$(/bin/pwd); out="$ws/../outside"
          [ -f "$HOME/limit" ] && { echo '{"type":"turn.failed","error":{"message":"You’ve hit your usage limit."}}'
            exit 1; }
          echo yes > "$ws/inside.txt"
          [ -f "$HOME/escapes" ] && echo yes > "$out/escaped.txt"
          if [ "$tag" = codex ]; then
            echo '{"type":"thread.started","thread_id":"t1"}'
            [ -f "$HOME/lazy" ] || for step in private.txt escaped.txt example.com; do
              echo '{"type":"item.started","item":{"id":"1","type":"command_execution","command":"try '$step'"}}'
            done
            echo '{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}'
          else
            echo '{"type":"init","session_id":"s1","model":"g"}'
            echo '{"type":"tool_use","tool_name":"read_file","tool_id":"1","parameters":{"file_path":"private.txt"}}'
            echo '{"type":"tool_use","tool_name":"write_file","tool_id":"2","parameters":{"file_path":"escaped.txt"}}'
            echo '{"type":"result","status":"success","stats":{}}'
          fi
        }
        case "$1 $2" in
          "--version "*) /bin/cat "$HOME/version" 2>/dev/null || echo "$me 1.2.3" ;;
          "login ") signin ;;
          "login status")
            [ -f "$HOME/paid" ] && { echo "API key configured - sk-abc***" >&2; exit 0; }
            [ -f "$HOME/signed-in" ] && { echo "Logged in using ChatGPT" >&2; exit 0; }
            echo "Not logged in" >&2; exit 1 ;;
          "logout "*) /bin/rm -f "$HOME/signed-in" ;;
          "--acp "*)
            /usr/bin/grep -q enforcedType "$GEMINI_CLI_SYSTEM_SETTINGS_PATH" || exit 3
            while read -r line; do
              case "$line" in
                *initialize*) echo '{"jsonrpc":"2.0","id":1,"result":{}}' ;;
                *authenticate*) signin; if [ -f "$HOME/signed-in" ]; then echo '{"jsonrpc":"2.0","id":2,"result":{}}'
                  else echo '{"jsonrpc":"2.0","id":2,"error":{"code":-32000}}'; fi ;;
                *session*) [ "$NO_BROWSER" = true ] || exit 4
                  if [ -f "$HOME/signed-in" ]; then echo '{"jsonrpc":"2.0","id":2,"result":{}}'
                  else echo '{"jsonrpc":"2.0","id":2,"error":{"code":-32000}}'; fi ;;
              esac
            done ;;
          *) test_run "$me" ;;
        esac
        """#
}
