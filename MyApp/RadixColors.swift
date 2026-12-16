import SwiftUI

/// Radix UI Colors (v3, dark scales). Values are copied verbatim from @radix-ui/colors.
///
/// Usage contract (Radix "Understanding the scale"):
/// - 1–2   app background, subtle background
/// - 3–5   component background: normal, hover, pressed / selected
/// - 6–8   borders: subtle separator, interactive border, strong / focus border
/// - 9–10  solid fills: default, hover
/// - 11–12 text: low contrast, high contrast
nonisolated enum Radix {
    /// Warm neutral gray, paired with amber.
    enum Sand {
        static let s1 = hex(0x111110)
        static let s2 = hex(0x191918)
        static let s3 = hex(0x222221)
        static let s4 = hex(0x2A2A28)
        static let s5 = hex(0x31312E)
        static let s6 = hex(0x3B3A37)
        static let s7 = hex(0x494844)
        static let s8 = hex(0x62605B)
        static let s9 = hex(0x6F6D66)
        static let s10 = hex(0x7C7B74)
        static let s11 = hex(0xB5B3AD)
        static let s12 = hex(0xEEEEEC)
    }

    /// The light Sand scale for an album's paper and ink.
    enum SandLight {
        static let s1 = hex(0xFDFDFC)
        static let s2 = hex(0xF9F9F8)
        static let s3 = hex(0xF1F0EF)
        static let s6 = hex(0xDAD9D6)
        static let s11 = hex(0x63635E)
        static let s12 = hex(0x21201C)
    }

    enum Amber {
        static let s1 = hex(0x16120C)
        static let s2 = hex(0x1D180F)
        static let s3 = hex(0x302008)
        static let s4 = hex(0x3F2700)
        static let s5 = hex(0x4D3000)
        static let s6 = hex(0x5C3D05)
        static let s7 = hex(0x714F19)
        static let s8 = hex(0x8F6424)
        static let s9 = hex(0xFFC53D)
        static let s10 = hex(0xFFD60A)
        static let s11 = hex(0xFFCA16)
        static let s12 = hex(0xFFE7B3)
    }

    enum Red {
        static let s3 = hex(0x3B1219)
        static let s6 = hex(0x72232D)
        static let s9 = hex(0xE5484D)
        static let s11 = hex(0xFF9592)
    }

    enum Green {
        static let s9 = hex(0x30A46C)
        static let s11 = hex(0x3DD68C)
    }

    enum Iris {
        static let s7 = hex(0x47468C)
        static let s8 = hex(0x5958B1)
        static let s9 = hex(0x6E6ADE)
        static let s11 = hex(0xB1A9FF)
    }

    enum Plum {
        static let s7 = hex(0x74407C)
        static let s8 = hex(0x92549C)
        static let s9 = hex(0xAB4ABA)
        static let s11 = hex(0xE796F3)
    }

    enum Teal {
        static let s7 = hex(0x1C655D)
        static let s8 = hex(0x207E73)
        static let s9 = hex(0x12A594)
        static let s11 = hex(0x0BD8B6)
    }

    /// Soft atmospheric blue-mist accents aligned with Gemini optical light design tokens.
    enum Mist {
        static let auraBlue = hex(0x6BA4FF)
        static let auraViolet = hex(0x9E8CFF)
        static let auraRose = hex(0xE08EC4)
        static let auraTeal = hex(0x5BD2C6)
        static let auraWarm = hex(0xF3BA7A)
    }

    /// Radix blackA overlay scale, for scrims over photography.
    static func blackA(_ step: Int) -> Color {
        Color.black.opacity(alpha(step))
    }

    /// Radix whiteA overlay scale, for translucent fills on top of photography.
    static func whiteA(_ step: Int) -> Color {
        Color.white.opacity(alpha(step))
    }

    private static func alpha(_ step: Int) -> Double {
        // blackA / whiteA v3: #…0d #…1a #…26 #…33 #…4d #…66 #…80 #…99 #…b3 #…cc #…e6 #…f2
        let table: [Double] = [0.05, 0.10, 0.15, 0.20, 0.30, 0.40, 0.50, 0.60, 0.70, 0.80, 0.90, 0.95]
        return table[min(max(step, 1), 12) - 1]
    }

    private static func hex(_ value: UInt32) -> Color {
        Color(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
