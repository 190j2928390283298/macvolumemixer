import SwiftUI

/// An original 5 x 7 bitmap typeface for the LCD readouts and title bars.
struct PixelText: View {
    let text: String
    var pixel: CGFloat = 2
    var color: Color = .white

    init(_ text: String, pixel: CGFloat = 2, color: Color = .white) {
        self.text = text
        self.pixel = pixel
        self.color = color
    }

    var body: some View {
        let characters = Array(Self.plain(text))
        Canvas { context, _ in
            var path = Path()
            for (column, character) in characters.enumerated() {
                guard let rows = Self.glyphs[character] else { continue }
                for (y, bits) in rows.enumerated() {
                    for x in 0..<5 where bits & (16 >> x) != 0 {
                        path.addRect(CGRect(x: CGFloat(column * 6 + x) * pixel, y: CGFloat(y) * pixel,
                                            width: pixel, height: pixel))
                    }
                }
            }
            context.fill(path, with: .color(color))
        }
        .frame(width: max(CGFloat(characters.count * 6 - 1) * pixel, 0), height: 7 * pixel)
        .accessibilityElement()
        .accessibilityLabel(text)
    }

    /// Upper case without accents; anything the font lacks is left blank.
    static func plain(_ text: String) -> String {
        text.folding(options: .diacriticInsensitive, locale: nil).uppercased()
    }

    static let glyphs: [Character: [Int]] = [
        "A": [14, 17, 17, 31, 17, 17, 17],
        "B": [30, 17, 17, 30, 17, 17, 30],
        "C": [14, 17, 16, 16, 16, 17, 14],
        "D": [30, 17, 17, 17, 17, 17, 30],
        "E": [31, 16, 16, 30, 16, 16, 31],
        "F": [31, 16, 16, 30, 16, 16, 16],
        "G": [14, 17, 16, 23, 17, 17, 15],
        "H": [17, 17, 17, 31, 17, 17, 17],
        "I": [14, 4, 4, 4, 4, 4, 14],
        "J": [7, 2, 2, 2, 2, 18, 12],
        "K": [17, 18, 20, 24, 20, 18, 17],
        "L": [16, 16, 16, 16, 16, 16, 31],
        "M": [17, 27, 21, 21, 17, 17, 17],
        "N": [17, 25, 21, 19, 17, 17, 17],
        "O": [14, 17, 17, 17, 17, 17, 14],
        "P": [30, 17, 17, 30, 16, 16, 16],
        "Q": [14, 17, 17, 17, 21, 18, 13],
        "R": [30, 17, 17, 30, 20, 18, 17],
        "S": [15, 16, 16, 14, 1, 1, 30],
        "T": [31, 4, 4, 4, 4, 4, 4],
        "U": [17, 17, 17, 17, 17, 17, 14],
        "V": [17, 17, 17, 17, 17, 10, 4],
        "W": [17, 17, 17, 21, 21, 21, 10],
        "X": [17, 17, 10, 4, 10, 17, 17],
        "Y": [17, 17, 10, 4, 4, 4, 4],
        "Z": [31, 1, 2, 4, 8, 16, 31],
        "0": [14, 17, 19, 21, 25, 17, 14],
        "1": [4, 12, 4, 4, 4, 4, 14],
        "2": [14, 17, 1, 2, 4, 8, 31],
        "3": [30, 1, 1, 14, 1, 1, 30],
        "4": [2, 6, 10, 18, 31, 2, 2],
        "5": [31, 16, 30, 1, 1, 17, 14],
        "6": [6, 8, 16, 30, 17, 17, 14],
        "7": [31, 1, 2, 4, 8, 8, 8],
        "8": [14, 17, 17, 14, 17, 17, 14],
        "9": [14, 17, 17, 15, 1, 2, 12],
        ".": [0, 0, 0, 0, 0, 12, 12],
        ",": [0, 0, 0, 0, 12, 4, 8],
        ":": [0, 12, 12, 0, 12, 12, 0],
        "-": [0, 0, 0, 31, 0, 0, 0],
        "+": [0, 4, 4, 31, 4, 4, 0],
        "%": [25, 26, 2, 4, 8, 11, 19],
        "/": [1, 2, 2, 4, 8, 8, 16],
        "!": [4, 4, 4, 4, 4, 0, 4],
        "?": [14, 17, 1, 2, 4, 0, 4],
        "'": [4, 4, 8, 0, 0, 0, 0],
        "(": [2, 4, 8, 8, 8, 4, 2],
        ")": [8, 4, 2, 2, 2, 4, 8],
        "*": [0, 4, 21, 14, 21, 4, 0],
        "#": [10, 10, 31, 10, 31, 10, 10],
        "&": [12, 18, 20, 8, 21, 18, 13],
    ]
}

/// Scrolls long text one character at a time, the way old players did.
struct Marquee: View {
    let text: String
    let width: Int
    var pixel: CGFloat = 2
    var color: Color = .white
    var moving = true

    var body: some View {
        let full = Array(PixelText.plain(text))
        if full.count <= width || !moving {
            PixelText(String(full.prefix(width)), pixel: pixel, color: color)
                .frame(width: CGFloat(width * 6) * pixel, alignment: .leading)
                .accessibilityLabel(text)
        } else {
            let loop = full + Array("  ***  ")
            TimelineView(.periodic(from: .now, by: 0.18)) { timeline in
                let start = Int(timeline.date.timeIntervalSinceReferenceDate / 0.18) % loop.count
                PixelText(String((0..<width).map { loop[(start + $0) % loop.count] }), pixel: pixel, color: color)
            }
            .accessibilityElement()
            .accessibilityLabel(text)
        }
    }
}
