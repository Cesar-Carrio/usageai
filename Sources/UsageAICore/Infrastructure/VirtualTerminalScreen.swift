import Foundation

/// Minimal VT100/ANSI screen buffer that interprets cursor movement, line/screen clears,
/// and SGR escape sequences so full-screen TUI modals render as clean lines.
public struct VirtualTerminalScreen: Sendable {
    public let rows: Int
    public let cols: Int

    private var grid: [[Character]]
    private var cursorRow: Int = 0
    private var cursorCol: Int = 0

    private enum ParseState: Sendable {
        case normal
        case escape
        case csi(String)
        case osc
        case oscEscape
    }

    private var state: ParseState = .normal

    public init(rows: Int = 45, cols: Int = 120) {
        self.rows = max(1, rows)
        self.cols = max(1, cols)
        self.grid = Array(
            repeating: Array(repeating: " ", count: self.cols),
            count: self.rows
        )
    }

    public mutating func feed(_ text: String) {
        for ch in text {
            process(ch)
        }
    }

    public func renderedLines() -> [String] {
        grid.compactMap { row in
            let line = String(row).trimmingCharacters(in: CharacterSet(charactersIn: " \t\0"))
            return line.isEmpty ? nil : line
        }
    }

    public func renderedText() -> String {
        renderedLines().joined(separator: "\n")
    }

    private mutating func process(_ ch: Character) {
        switch state {
        case .normal:
            handleNormal(ch)
        case .escape:
            handleEscape(ch)
        case .csi(var buffer):
            if let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1,
               scalar.value >= 0x40 && scalar.value <= 0x7E {
                state = .normal
                handleCSI(params: buffer, final: ch)
            } else if buffer.count < 64 {
                buffer.append(ch)
                state = .csi(buffer)
            } else {
                state = .normal
            }
        case .osc:
            if ch == "\u{07}" {
                state = .normal
            } else if ch == "\u{1B}" {
                state = .oscEscape
            }
        case .oscEscape:
            if ch == "\\" {
                state = .normal
            } else if ch != "\u{1B}" {
                state = .osc
            }
        }
    }

    private mutating func handleNormal(_ ch: Character) {
        switch ch {
        case "\u{1B}":
            state = .escape
        case "\r\n":
            cursorCol = 0
            lineFeed()
        case "\r":
            cursorCol = 0
        case "\n":
            lineFeed()
        case "\u{08}":
            if cursorCol > 0 { cursorCol -= 1 }
        case "\t":
            let nextTab = ((cursorCol / 8) + 1) * 8
            cursorCol = min(cols - 1, nextTab)
        default:
            if let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1, scalar.value < 0x20 {
                return
            }
            writeCharacter(ch)
        }
    }

    private mutating func handleEscape(_ ch: Character) {
        switch ch {
        case "[":
            state = .csi("")
        case "]":
            state = .osc
        case "7":
            state = .normal
        case "8":
            state = .normal
        default:
            state = .normal
        }
    }

    private mutating func handleCSI(params: String, final: Character) {
        if params.hasPrefix("?") {
            // Private mode sequences (e.g. ?25l, ?1049h, ?2004h) — ignore safely
            if params == "?1049" && final == "h" {
                clearScreen()
                cursorRow = 0
                cursorCol = 0
            }
            return
        }

        let cleaned = params.trimmingCharacters(in: CharacterSet(charactersIn: ">!=<"))
        let numericParams = cleaned.split(separator: ";", omittingEmptySubsequences: false)
            .map { Int($0) }

        func param(_ index: Int, default defaultValue: Int) -> Int {
            guard index < numericParams.count, let value = numericParams[index], value > 0 else {
                return defaultValue
            }
            return value
        }

        switch final {
        case "H", "f":
            let row = min(rows - 1, max(0, param(0, default: 1) - 1))
            let col = min(cols - 1, max(0, param(1, default: 1) - 1))
            cursorRow = row
            cursorCol = col
        case "A":
            cursorRow = max(0, cursorRow - param(0, default: 1))
        case "B":
            cursorRow = min(rows - 1, cursorRow + param(0, default: 1))
        case "C":
            cursorCol = min(cols - 1, cursorCol + param(0, default: 1))
        case "D":
            cursorCol = max(0, cursorCol - param(0, default: 1))
        case "E":
            cursorRow = min(rows - 1, cursorRow + param(0, default: 1))
            cursorCol = 0
        case "F":
            cursorRow = max(0, cursorRow - param(0, default: 1))
            cursorCol = 0
        case "G":
            cursorCol = min(cols - 1, max(0, param(0, default: 1) - 1))
        case "d":
            cursorRow = min(rows - 1, max(0, param(0, default: 1) - 1))
        case "J":
            let mode = numericParams.first.flatMap { $0 } ?? 0
            switch mode {
            case 2, 3:
                clearScreen()
            case 1:
                clearLine(cursorRow, from: 0, to: cursorCol)
                for r in 0..<cursorRow {
                    clearLine(r, from: 0, to: cols - 1)
                }
            default:
                clearLine(cursorRow, from: cursorCol, to: cols - 1)
                if cursorRow + 1 < rows {
                    for r in (cursorRow + 1)..<rows {
                        clearLine(r, from: 0, to: cols - 1)
                    }
                }
            }
        case "K":
            let mode = numericParams.first.flatMap { $0 } ?? 0
            switch mode {
            case 2:
                clearLine(cursorRow, from: 0, to: cols - 1)
            case 1:
                clearLine(cursorRow, from: 0, to: cursorCol)
            default:
                clearLine(cursorRow, from: cursorCol, to: cols - 1)
            }
        default:
            break
        }
    }

    private mutating func writeCharacter(_ ch: Character) {
        if cursorCol >= cols {
            cursorCol = 0
            lineFeed()
        }
        grid[cursorRow][cursorCol] = ch
        cursorCol += 1
    }

    private mutating func lineFeed() {
        if cursorRow < rows - 1 {
            cursorRow += 1
        } else {
            grid.removeFirst()
            grid.append(Array(repeating: " ", count: cols))
        }
    }

    private mutating func clearScreen() {
        grid = Array(
            repeating: Array(repeating: " ", count: cols),
            count: rows
        )
    }

    private mutating func clearLine(_ row: Int, from startCol: Int, to endCol: Int) {
        guard row >= 0 && row < rows else { return }
        let lo = max(0, startCol)
        let hi = min(cols - 1, endCol)
        guard lo <= hi else { return }
        for c in lo...hi {
            grid[row][c] = " "
        }
    }
}
