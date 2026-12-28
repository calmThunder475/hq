import HQModel
import Testing

@Suite("Files HQ leaves out")
struct LeftOutTests {
    @Test(arguments: [
        ".env", "app/.env.local", "prod.env", "server.pem", "cert.p12", "a/b/private.key", "id_rsa", "id_ed25519.pub",
        ".npmrc", ".netrc", "login.keychain-db", "credentials.json", "Credentials", "secrets.yml", "Secrets/a.txt",
        ".ssh/config", ".aws/credentials", ".git/config", "passwords.txt", "x.mobileprovision",
    ]) func secretsAreLeftOut(path: String) {
        #expect(LeftOut().why(path) == .secret)
    }

    @Test(arguments: [
        "README.md", ".env.example", "Sources/Login.swift", "Sources/Build/Plan.swift", "keyboard.swift", "env.swift",
        ".github/workflows/ci.yml", ".gitignore", "docs/environment.md",
    ]) func ordinaryFilesAreRead(path: String) {
        #expect(LeftOut().why(path) == nil)
    }

    @Test func buildFoldersAndBigFilesAreSkipped() {
        #expect(LeftOut().why("node_modules/x/index.js") == .build)
        #expect(LeftOut().why("web/dist/app.js") == .build)
        #expect(LeftOut().why("video.mov", bytes: LeftOut.largest + 1) == .big)
        #expect(LeftOut().why("video.mov", bytes: LeftOut.largest) == nil)
        #expect(
            LeftOut().skipsFolder("a/DerivedData") && LeftOut().skipsFolder(".git") && !LeftOut().skipsFolder("src"))
    }

    @Test func theProjectsOwnSecretPatternsCount() {
        let own = LeftOut(
            gitignore:
                "# secrets here\n*.log\n/config/private/\n**/api-token.txt\n!keep.token\nfirebase-auth*.json\n*\n")
        #expect(own.ownPatterns == ["config/private", "api-token.txt", "firebase-auth*.json"])
        #expect(own.why("config/private/a.txt") == .secret)
        #expect(own.why("deep/down/api-token.txt") == .secret)
        #expect(own.why("firebase-auth-prod.json") == .secret)
        #expect(own.why("app.log") == nil, "ignored, but not a secret")
    }

    @Test func aShellWordThatNamesOneIsFound() {
        #expect(LeftOut().secret(inWord: "HEAD:.env") == ".env")
        #expect(LeftOut().secret(inWord: "--file=conf/secrets.json") == "conf/secrets.json")
        #expect(LeftOut().secret(inWord: "credentials") == nil, "a word, not a file")
    }

    @Test func aBriefNeverNamesALeftOutFile() {
        let brief = ProjectBrief(what: " An app ", problems: ["key", ""], files: ["README.md", ".env", "README.md"])
        let clean = brief.cleaned(LeftOut()) { $0.replacingOccurrences(of: "key", with: "[redacted]") }
        #expect(clean.files == ["README.md"] && clean.what == "An app" && clean.problems == ["[redacted]"])
    }

    @Test func goingOnIsRecognised() {
        #expect(ContinueWords.isContinue("Continue where I left off"))
        #expect(ContinueWords.isContinue("Do the next step in the brief"))
        #expect(!ContinueWords.isContinue("Add a dark theme"))
    }
}
