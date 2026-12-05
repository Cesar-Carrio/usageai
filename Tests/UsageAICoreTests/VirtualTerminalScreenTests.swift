import Testing
@testable import UsageAICore

@Suite("VirtualTerminalScreen")
struct VirtualTerminalScreenTests {
    @Test("Strips SGR colors and renders cursor positioning")
    func cursorPositioningAndColors() {
        var screen = VirtualTerminalScreen(rows: 10, cols: 60)
        screen.feed("\u{1B}[2;5H\u{1B}[32mHello\u{1B}[0m\u{1B}[2;12HWorld")
        let lines = screen.renderedLines()
        #expect(lines.count == 1)
        #expect(lines[0] == "Hello  World")
    }

    @Test("Handles cursor forward C, erase line K, and carriage return")
    func forwardEraseAndCR() {
        var screen = VirtualTerminalScreen(rows: 5, cols: 50)
        screen.feed("ABCDEF\r\u{1B}[2CXY\u{1B}[K")
        let lines = screen.renderedLines()
        #expect(lines == ["ABXY"])
    }

    @Test("Preserves multi-byte Unicode block bars")
    func unicodeBars() {
        var screen = VirtualTerminalScreen(rows: 8, cols: 60)
        screen.feed("Weekly limit (SuperGrok Heavy)\r\n")
        screen.feed("█████████░░░░░░░░░░░░░░░░░░░░░ 29%\r\n")
        screen.feed("Resets: December 7, 22:32")
        let lines = screen.renderedLines()
        #expect(lines.count == 3)
        #expect(lines[1].contains("29%"))
        #expect(lines[2] == "Resets: December 7, 22:32")
    }
}
