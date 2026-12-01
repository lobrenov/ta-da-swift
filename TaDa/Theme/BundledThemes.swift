// The twelve bundled schemes and the five theme sets that pair them, from the Theme tokens artboard.
import SwiftUI

nonisolated extension Theme {
    static let all: [Theme] = [
        Theme(name: "Blueberry Light", isDark: false,
              bg: 0xffffff, side: 0xf5f5f7, surface: 0xe4e9f4, border: 0xebebec, code: 0xf5f5f5,
              fg: 0x3a3a40, strong: 0x202023, muted: 0x6b6b73, accent: 0x1c4aa6, due: 0xf59f00,
              deadline: 0xe03131, done: 0x2b9348, doing: 0x1098ad, blocked: 0xf76707, link: 0xb5179e),
        Theme(name: "Blueberry Dark", isDark: true,
              bg: 0x18181b, side: 0x121214, surface: 0x28344e, border: 0x2c2c2f, code: 0x222225,
              fg: 0xdcdce1, strong: 0xececee, muted: 0x9a9aa3, accent: 0x5b8def, due: 0xffc233,
              deadline: 0xff6b6b, done: 0x5ad16b, doing: 0x4cc9e0, blocked: 0xff9a4a, link: 0xf272c8),
        Theme(name: "Grape Light", isDark: false,
              bg: 0xffffff, side: 0xf5f5f7, surface: 0xede9fc, border: 0xebebec, code: 0xf5f5f5,
              fg: 0x3a3a40, strong: 0x202023, muted: 0x6b6b73, accent: 0x6b44e6, due: 0xf59f00,
              deadline: 0xe03131, done: 0x2b9348, doing: 0x1098ad, blocked: 0xf76707, link: 0xd6336c),
        Theme(name: "Grape Dark", isDark: true,
              bg: 0x18181b, side: 0x121214, surface: 0x393452, border: 0x2c2c2f, code: 0x222225,
              fg: 0xdcdce1, strong: 0xececee, muted: 0x9a9aa3, accent: 0xa08bff, due: 0xffc233,
              deadline: 0xff6b6b, done: 0x5ad16b, doing: 0x4cc9e0, blocked: 0xff9a4a, link: 0xff7aa8),
        Theme(name: "Notebook Light", isDark: false,
              bg: 0xf7f5ef, side: 0xefece4, surface: 0xd9d8d4, border: 0xe4e3de, code: 0xeeece6,
              fg: 0x3b3d45, strong: 0x202226, muted: 0x676860, accent: 0x2f4fbf, due: 0xb8862b,
              deadline: 0xc0392b, done: 0x4a8a3c, doing: 0x2a8a99, blocked: 0xc4652f, link: 0x8a4f9e),
        Theme(name: "Notebook Dark", isDark: true,
              bg: 0x1b1c1f, side: 0x151618, surface: 0x39393b, border: 0x2e2e30, code: 0x242528,
              fg: 0xd4d2cc, strong: 0xe7e6e3, muted: 0x8f8d87, accent: 0x8ea6ff, due: 0xe2b764,
              deadline: 0xe8776a, done: 0x8fc77d, doing: 0x7cc4cf, blocked: 0xe59a6a, link: 0xc59ad6),
        Theme(name: "Ayu Light", isDark: false,
              bg: 0xf8f9fa, side: 0xeff0f1, surface: 0xdfe1e2, border: 0xe8eaeb, code: 0xf0f1f3,
              fg: 0x5c6166, strong: 0x333538, muted: 0x686868, accent: 0x3096dc, due: 0xb88435,
              deadline: 0xe56a6b, done: 0x5ba038, doing: 0x3ca07f, blocked: 0xcf794d, link: 0x9e75c7),
        Theme(name: "Ayu Mirage", isDark: true,
              bg: 0x1f2430, side: 0x191e27, surface: 0x3b3f47, border: 0x30353f, code: 0x282c37,
              fg: 0xcccac2, strong: 0xe3e2dd, muted: 0x8e8e8d, accent: 0x6dcbfa, due: 0xfacc6e,
              deadline: 0xed8274, done: 0x87d96c, doing: 0x90e1c6, blocked: 0xf3a771, link: 0xdabafa),
        Theme(name: "Catppuccin Latte", isDark: false,
              bg: 0xeff1f5, side: 0xe7e9ec, surface: 0xd5d7df, border: 0xdfe1e7, code: 0xe7e9ee,
              fg: 0x4c4f69, strong: 0x2a2b3a, muted: 0x66697f, accent: 0x1e66f5, due: 0xc07a19,
              deadline: 0xd20f39, done: 0x3f9d2a, doing: 0x179299, blocked: 0xd84e2b, link: 0xc965af),
        Theme(name: "Catppuccin Mocha", isDark: true,
              bg: 0x1e1e2e, side: 0x191926, surface: 0x3a3b4e, border: 0x303042, code: 0x272738,
              fg: 0xcdd6f4, strong: 0xe4e8f9, muted: 0x8489a1, accent: 0x89b4fa, due: 0xf9e2af,
              deadline: 0xf38ba8, done: 0xa6e3a1, doing: 0x94e2d5, blocked: 0xf6b6ac, link: 0xf5c2e7),
    ]
}

nonisolated extension ThemeSet {
    static let all: [ThemeSet] = [
        ThemeSet(name: "Blueberry", light: "Blueberry Light", dark: "Blueberry Dark"),
        ThemeSet(name: "Grape", light: "Grape Light", dark: "Grape Dark"),
        ThemeSet(name: "Notebook", light: "Notebook Light", dark: "Notebook Dark"),
        ThemeSet(name: "Ayu", light: "Ayu Light", dark: "Ayu Mirage"),
        ThemeSet(name: "Catppuccin", light: "Catppuccin Latte", dark: "Catppuccin Mocha"),
    ]
    /// The set a new install starts with.
    static let standard = all[0]
}
