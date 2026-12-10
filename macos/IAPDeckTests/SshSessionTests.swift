import Testing
@testable import IAPDeckKit

@Suite struct SshSessionTests {
    @Test func testTerminalEnvironmentAddsTermAndLocale() {
        let env = SshSession.terminalEnvironment(["PATH": "/bin", "HOME": "/Users/u"])
        #expect(env.contains("TERM=xterm-256color"))
        #expect(env.contains("COLORTERM=truecolor"))
        #expect(env.contains("LANG=en_US.UTF-8"))
        #expect(env.contains("PATH=/bin"))
        #expect(env.contains("HOME=/Users/u"))
    }

    @Test func testTerminalEnvironmentKeepsUserLocaleAndOverridesTerm() {
        let env = SshSession.terminalEnvironment(["LANG": "es_ES.UTF-8", "TERM": "dumb"])
        #expect(env.contains("LANG=es_ES.UTF-8"))
        #expect(!env.contains("LANG=en_US.UTF-8"))
        #expect(env.contains("TERM=xterm-256color"))
        #expect(!env.contains("TERM=dumb"))
    }
}
