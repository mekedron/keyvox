import CoreGraphics
import KeyVoxPredictiveKeyboard
import Testing
import UIKit
@testable import KeyVox_iOS

/// The language key sits just before the space bar, or before the keys a field shows in its place,
/// on the letter, number, and symbol pages, in Compact Keys, and in the emoji search, a letter key
/// wide, the space bar giving up its room, and never on the number pad. It shows a globe, or
/// another sign where the system's globe shares the row, and held, it lists the languages with the
/// one in use over the key.
struct KeyboardLanguageKeyTests {
    private let rowWidth: CGFloat = 394
    private let spacing = KeyboardStyle.keySpacing

    private func bottomRow(
        _ page: KeyboardSymbolPage,
        keysMode: KeyboardKeysMode = .full,
        isEmojiSearch: Bool = false,
        showsEmojiKey: Bool = true,
        showsLanguageKey: Bool,
        showsNextKeyboardKey: Bool = false,
        keyboardType: UIKeyboardType = .default
    ) -> [KeyboardKeyModel] {
        KeyboardSymbolLayout.rows(
            for: page,
            keysMode: keysMode,
            isEmojiSearch: isEmojiSearch,
            showsEmojiKey: showsEmojiKey,
            showsLanguageKey: showsLanguageKey,
            showsNextKeyboardKey: showsNextKeyboardKey,
            fieldKeys: KeyboardFieldKeys(keyboardType: keyboardType, returnKeyType: .default)
        ).last ?? []
    }

    @Test func theLanguageKeySitsJustBeforeTheSpaceBarOnEveryPage() {
        let pages: [(KeyboardSymbolPage, KeyboardKeysMode)] = [
            (.letters, .full), (.primary, .full), (.alternate, .full), (.primary, .compact),
        ]
        for (page, keysMode) in pages {
            for isEmojiSearch in [false, true] {
                for showsEmojiKey in [false, true] {
                    for showsNextKeyboardKey in [false, true] {
                        let comment: Comment = "\(page) \(keysMode) \(isEmojiSearch) \(showsEmojiKey) \(showsNextKeyboardKey)"
                        let without = bottomRow(
                            page, keysMode: keysMode, isEmojiSearch: isEmojiSearch, showsEmojiKey: showsEmojiKey,
                            showsLanguageKey: false, showsNextKeyboardKey: showsNextKeyboardKey
                        )
                        let with = bottomRow(
                            page, keysMode: keysMode, isEmojiSearch: isEmojiSearch, showsEmojiKey: showsEmojiKey,
                            showsLanguageKey: true, showsNextKeyboardKey: showsNextKeyboardKey
                        )
                        #expect(without.contains { $0.kind == .typingLanguage } == false, comment)
                        #expect(with.filter { $0.kind == .typingLanguage }.count == 1, comment)
                        let languageKeyIndex = with.firstIndex { $0.kind == .typingLanguage }
                        let spaceIndex = with.firstIndex { $0.kind == .space }
                        #expect(languageKeyIndex.map { $0 + 1 } == spaceIndex, comment)
                        // Every other key stays, in order, and the row stays as wide.
                        #expect(with.filter { $0.kind != .typingLanguage }.map(\.kind) == without.map(\.kind), comment)
                        let widthWith: CGFloat = with.map(\.widthUnits).reduce(0, +)
                        let widthWithout: CGFloat = without.map(\.widthUnits).reduce(0, +)
                        #expect(abs(widthWith - widthWithout) < 0.001, comment)
                        #expect(with.first { $0.kind == .typingLanguage }?.widthUnits == 1, comment)
                    }
                }
            }
        }
    }

    @Test func aFieldsKeysFollowTheLanguageKey() {
        let expectations: [(UIKeyboardType, [KeyboardKeyKind])] = [
            (.URL, [.typingLanguage, .character("."), .character("/"), .character(KeyboardFieldKeys.commonWebEnding), .returnKey]),
            (.webSearch, [.typingLanguage, .space, .character("."), .returnKey]),
            (.emailAddress, [.typingLanguage, .space, .character("@"), .character("."), .returnKey]),
            (.twitter, [.typingLanguage, .space, .character("@"), .character("#")]),
        ]
        for (keyboardType, trailing) in expectations {
            let row = bottomRow(.letters, showsLanguageKey: true, keyboardType: keyboardType).map(\.kind)
            #expect(Array(row.suffix(trailing.count)) == trailing, "\(keyboardType.rawValue)")
            #expect(Array(row.prefix(2)) == [.numberSymbols, .emoji], "\(keyboardType.rawValue)")
        }
    }

    @Test func theNumberPadHasNoLanguageKey() {
        for keyboardType in [UIKeyboardType.numberPad, .decimalPad] {
            let rows = KeyboardSymbolLayout.rows(
                for: .numberPad,
                showsLanguageKey: true,
                fieldKeys: KeyboardFieldKeys(keyboardType: keyboardType, returnKeyType: .default)
            )
            #expect(rows.flatMap { $0 }.contains { $0.kind == .typingLanguage } == false)
        }
    }

    @Test func theLanguageKeyIsALetterKeyWideAndTheSpaceBarGivesUpItsRoom() throws {
        let topRowKeyWidth = (rowWidth - spacing * 9) / 10
        for isLandscape in [false, true] {
            let without = try #require(KeyboardLayoutGeometry.BottomRowLayout.widths(
                rowWidth: rowWidth, keyCount: 4, bottomRow: .standard, isLandscape: isLandscape
            ))
            let with = try #require(KeyboardLayoutGeometry.BottomRowLayout.widths(
                rowWidth: rowWidth, keyCount: 5, bottomRow: .standard, isLandscape: isLandscape
            ))
            // The page key, emoji, and return keep their widths.
            #expect(with[0] == without[0])
            #expect(with[1] == without[1])
            #expect(with[4] == without[3])
            #expect(abs(with[2] - topRowKeyWidth) < 0.001)
            #expect(abs(with[3] - (without[2] - topRowKeyWidth - spacing)) < 0.001)
            // With the globe of an iPhone with a Home button too, each takes a top-row key.
            let homeButton = try #require(KeyboardLayoutGeometry.BottomRowLayout.widths(
                rowWidth: rowWidth, keyCount: 6, bottomRow: .standard, isLandscape: isLandscape
            ))
            #expect(abs(homeButton[2] - topRowKeyWidth) < 0.001)
            #expect(abs(homeButton[3] - topRowKeyWidth) < 0.001)
            #expect(abs(homeButton[4] - (without[2] - (topRowKeyWidth + spacing) * 2)) < 0.001)
        }
    }

    @Test func everyBottomRowWithTheLanguageKeyFillsTheRow() {
        let bottomRows: [KeyboardFieldKeys.BottomRow] = [.standard, .webAddress, .webSearch, .email, .socialPost]
        for bottomRow in bottomRows {
            let trailing = KeyboardLayoutGeometry.BottomRowLayout.trailingKeyCount(of: bottomRow)
            for leadingCount in 1...KeyboardLayoutGeometry.BottomRowLayout.maximumLeadingKeyCount {
                for isLandscape in [false, true] {
                    let keyCount = leadingCount + trailing
                    let widths = KeyboardLayoutGeometry.BottomRowLayout.widths(
                        rowWidth: rowWidth,
                        keyCount: keyCount,
                        bottomRow: bottomRow,
                        isLandscape: isLandscape
                    )
                    let total = (widths ?? []).reduce(0, +) + spacing * CGFloat(keyCount - 1)
                    #expect(widths?.count == keyCount, "\(bottomRow) \(leadingCount) \(isLandscape)")
                    #expect(abs(total - rowWidth) < 0.001, "\(bottomRow) \(leadingCount) \(isLandscape)")
                }
            }
            #expect(KeyboardLayoutGeometry.BottomRowLayout.widths(
                rowWidth: rowWidth,
                keyCount: KeyboardLayoutGeometry.BottomRowLayout.maximumLeadingKeyCount + 1 + trailing,
                bottomRow: bottomRow,
                isLandscape: false
            ) == nil)
        }
    }

    @Test func everyRowWithTheLanguageKeyLaysOutJoinedAndSplitWithinTheGrid() throws {
        let fields: [UIKeyboardType] = [.default, .URL, .webSearch, .emailAddress, .twitter]
        let pages: [(KeyboardSymbolPage, KeyboardKeysMode)] = [
            (.letters, .full), (.primary, .full), (.alternate, .full), (.primary, .compact),
        ]
        for field in fields {
            let fieldKeys = KeyboardFieldKeys(keyboardType: field, returnKeyType: .default)
            for showsNextKeyboardKey in [false, true] {
                for showsEmojiKey in [false, true] {
                    for (page, keysMode) in pages {
                        let rows = KeyboardSymbolLayout.rows(
                            for: page,
                            keysMode: keysMode,
                            showsEmojiKey: showsEmojiKey,
                            showsLanguageKey: true,
                            showsNextKeyboardKey: showsNextKeyboardKey,
                            fieldKeys: fieldKeys
                        )
                        let row = try #require(rows.last)
                        let plan = KeyboardSplitRowPlan.resolve(
                            keys: row,
                            rowIndex: rows.count - 1,
                            rowCount: rows.count,
                            symbolPage: page,
                            keysMode: keysMode,
                            bottomRow: fieldKeys.bottomRow(on: page, keysMode: keysMode, isEmojiSearch: false),
                            letterRows: .current
                        )
                        let comment: Comment = "\(field.rawValue) \(page) \(keysMode) \(showsNextKeyboardKey) \(showsEmojiKey)"
                        for gridWidth: CGFloat in [793, 640] {
                            for isSplit in [false, true] {
                                let spans = try #require(
                                    plan.spans(isSplit: isSplit, gridWidth: gridWidth, isLandscape: true),
                                    comment
                                )
                                #expect(spans.keys.count == row.count, comment)
                                #expect(spans.keys.allSatisfy { $0.width > 0 && $0.x >= -0.001 && $0.maxX <= gridWidth + 0.001 }, comment)
                                for (key, next) in zip(spans.keys, spans.keys.dropFirst()) {
                                    #expect(next.x >= key.maxX + spacing - 0.001, comment)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @Test func theBottomRowIsTheSameInEveryLetterLayout() throws {
        let russian = KeyboardLetterRows(layout: try LetterKeyLayout.bundled(identifier: "Russian"))
        for letterRows in [KeyboardLetterRows.current, russian] {
            let rowCount = letterRows.rows.count + 1
            let row = bottomRow(.letters, showsLanguageKey: true)
            let plan = KeyboardSplitRowPlan.resolve(
                keys: row,
                rowIndex: rowCount - 1,
                rowCount: rowCount,
                symbolPage: .letters,
                keysMode: .full,
                bottomRow: .standard,
                letterRows: letterRows
            )
            guard case let .bottom(leadingKeyCount, keys) = plan else {
                Issue.record("\(letterRows.layoutIdentifier): \(plan)")
                continue
            }
            #expect(leadingKeyCount == 3, "\(letterRows.layoutIdentifier)")
            #expect(keys == .standard, "\(letterRows.layoutIdentifier)")
        }
    }

    @MainActor
    @Test func theLanguageKeyShowsAGlobeOrAnotherSignBesideTheSystemsGlobe() throws {
        let alone = try #require(bottomRow(.letters, showsLanguageKey: true).first { $0.kind == .typingLanguage })
        let besideGlobe = try #require(
            bottomRow(.letters, showsLanguageKey: true, showsNextKeyboardKey: true).first { $0.kind == .typingLanguage }
        )
        let nextKeyboard = try #require(
            bottomRow(.letters, showsLanguageKey: true, showsNextKeyboardKey: true).first { $0.kind == .nextKeyboard }
        )

        #expect(alone.systemImageName == "globe")
        #expect(besideGlobe.systemImageName != nextKeyboard.systemImageName)
        for symbol in [alone.systemImageName, besideGlobe.systemImageName] {
            let name = try #require(symbol)
            #expect(UIImage(systemName: name) != nil, "\(name)")
        }
        #expect(alone.isSpecialKey)
        #expect(alone.allowsPopup == false)
        #expect(alone.title.isEmpty)
        #expect(alone.accessibilityLabel.isEmpty == false)
        #expect(KeyboardKeyKind.typingLanguage.editsText == false)
    }

    @Test func heldTheKeyListsTheLanguagesWithTheOneInUseOverTheKey() throws {
        let menu = KeyboardLanguageKeyMenu(codes: ["EN", "RU", "DE"], currentIndex: 1)
        let offer = menu.offer
        #expect(offer.characters == ["EN", "RU", "DE"])
        #expect(offer.direction == .centered)
        #expect(offer.ownIndex == 1)
        #expect(menu.offset(toLanguageAt: 0) == -1)
        #expect(menu.offset(toLanguageAt: 1) == 0)
        #expect(menu.offset(toLanguageAt: 2) == 1)
        #expect(menu.offset(toLanguageAt: 3) == nil)

        let keyFrame = CGRect(x: 90, y: 160, width: 34, height: 42)
        let layout = HeldKeyPopupLayout(
            offer: offer,
            keyFrame: keyFrame,
            bounds: CGRect(x: 0, y: 0, width: 394, height: 220),
            metrics: HeldKeyPopupLayout.Metrics(
                cellWidth: keyFrame.width + KeyboardStyle.heldKeyPopupWebEndingCellWidthAddition,
                cellHeight: KeyboardStyle.heldKeyPopupCellHeight,
                padding: KeyboardStyle.heldKeyPopupPadding,
                gapAboveKey: KeyboardStyle.heldKeyPopupGapAboveKey,
                closingDistance: KeyboardStyle.heldKeyPopupClosingDistance
            )
        )
        let cells = try #require(layout.rows.last)
        #expect(cells.map(\.character) == ["EN", "RU", "DE"])
        #expect(layout.firstCell == cells[1])
        #expect(abs(layout.firstCell.frame.midX - keyFrame.midX) < 0.001)
    }
}
