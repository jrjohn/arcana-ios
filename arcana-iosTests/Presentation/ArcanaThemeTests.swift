//
//  ArcanaThemeTests.swift
//  arcana-iosTests
//
//  README: "Modern Arcana Theme - Professional purple gradient". Checks that the palette the
//  views use resolves to the documented purple gradient (#667eea -> #764ba2) via Color(hex:).
//

import Testing
import SwiftUI
import UIKit
@testable import arcana_ios

private func rgba(_ color: Color) -> (Int, Int, Int, Int) {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
    return (Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()), Int((a * 255).rounded()))
}

@Suite("ArcanaTheme - purple gradient palette")
struct ArcanaThemeTests {

    @Test("primary gradient colours are the documented purple and violet")
    func primaryPurpleGradient() {
        #expect(rgba(ArcanaTheme.Colors.primaryPurple) == (0x66, 0x7e, 0xea, 255))
        #expect(rgba(ArcanaTheme.Colors.primaryViolet) == (0x76, 0x4b, 0xa2, 255))
    }

    @Test("Color(hex:) parses RGB, RRGGBB and AARRGGBB")
    func hexParsing() {
        #expect(rgba(Color(hex: "#f0a")) == (0xff, 0x00, 0xaa, 255))
        #expect(rgba(Color(hex: "10B981")) == (0x10, 0xb9, 0x81, 255))
        #expect(rgba(Color(hex: "80FF0000")) == (0xff, 0x00, 0x00, 0x80))
        #expect(rgba(Color(hex: "zz")) == (0, 0, 0, 255))
    }
}
