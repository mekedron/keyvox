import Foundation
import Testing
@testable import KeyVox_iOS

struct KeyboardDraftRecordTests {
    private static let date = Date(timeIntervalSince1970: 1_796_000_000)

    @Test func aFieldEditDraftRoundTripsThroughTheSharedJSON() throws {
        let record = KeyboardDraftRecord(
            text: "Привет 👋🏽, мир",
            caretUTF16Offset: 9,
            updatedAt: Self.date,
            fieldEdit: KeyboardDraftRecord.FieldEdit(
                originalText: "Привет мир",
                isSelection: false,
                originalCaretUTF16Offset: 6,
                documentIdentifier: "6F1C2D3E-0000-4000-8000-000000000001"
            )
        )

        let data = try #require(record.encoded())
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let fieldEdit = try #require(json["fieldEdit"] as? [String: Any])

        #expect(Set(json.keys) == ["text", "caretUTF16Offset", "updatedAt", "fieldEdit"])
        #expect(Set(fieldEdit.keys) == ["originalText", "isSelection", "originalCaretUTF16Offset", "documentIdentifier"])
        #expect(json["updatedAt"] as? String == "2026-11-30T00:53:20Z")
        #expect(json["caretUTF16Offset"] as? Int == 9)
        #expect(fieldEdit["isSelection"] as? Bool == false)
        #expect(KeyboardDraftRecord.decoded(from: data) == record)
    }

    @Test func aPlainDraftLeavesOutTheFieldEdit() throws {
        let record = KeyboardDraftRecord(text: "Dictated", caretUTF16Offset: 8, updatedAt: Self.date)
        let selection = KeyboardDraftRecord(
            text: "x",
            caretUTF16Offset: 1,
            updatedAt: Self.date,
            fieldEdit: .init(originalText: "y", isSelection: true, originalCaretUTF16Offset: 1, documentIdentifier: nil)
        )

        let data = try #require(record.encoded())
        let selectionData = try #require(selection.encoded())
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let selectionJSON = try #require(try JSONSerialization.jsonObject(with: selectionData) as? [String: Any])
        let selectionFieldEdit = try #require(selectionJSON["fieldEdit"] as? [String: Any])

        #expect(Set(json.keys) == ["text", "caretUTF16Offset", "updatedAt"])
        #expect(Set(selectionFieldEdit.keys) == ["originalText", "isSelection", "originalCaretUTF16Offset"])
        #expect(KeyboardDraftRecord.decoded(from: selectionData) == selection)
    }

    @Test func readsDraftsWrittenByTheDraftEditorStore() throws {
        let withFractions = #"{"text":"Hi","caretUTF16Offset":2,"updatedAt":"2026-11-30T00:53:20.250Z"}"#
        let withExtraKeys = #"{"text":"Hi","caretUTF16Offset":2,"updatedAt":"2026-11-30T00:53:20Z","fieldEdit":{"originalText":"Ho","isSelection":false,"originalCaretUTF16Offset":1},"future":1}"#

        let fractions = try #require(KeyboardDraftRecord.decoded(from: Data(withFractions.utf8)))
        let extra = try #require(KeyboardDraftRecord.decoded(from: Data(withExtraKeys.utf8)))

        #expect(abs(fractions.updatedAt.timeIntervalSince(Self.date) - 0.25) < 0.001)
        #expect(fractions.fieldEdit == nil)
        #expect(extra.fieldEdit?.originalText == "Ho")
        #expect(extra.fieldEdit?.documentIdentifier == nil)
        #expect(KeyboardDraftRecord.decoded(from: Data("not json".utf8)) == nil)
    }

    @Test func roundTripsThroughTheDefaultsKey() throws {
        let suiteName = "KeyboardDraftRecordTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let record = KeyboardDraftRecord(text: "Edited", caretUTF16Offset: 3, updatedAt: Self.date, fieldEdit: nil)

        #expect(KeyboardDraftRecord.read(from: defaults) == nil)
        #expect(record.write(to: defaults))
        #expect(defaults.data(forKey: "KeyVox.Keyboard.Draft") != nil)
        #expect(KeyboardDraftRecord.read(from: defaults) == record)

        // A draft saved as a JSON string reads the same.
        defaults.set(String(decoding: try #require(record.encoded()), as: UTF8.self), forKey: KeyboardDraftRecord.defaultsKey)
        #expect(KeyboardDraftRecord.read(from: defaults) == record)
    }

    @MainActor
    @Test func aDraftFromAFieldLeavesOutAttachmentsAndKeepsTheOriginal() {
        let result = KeyboardFieldTextReader.Result(
            scope: .wholeText,
            text: "Look \u{FFFC} here|",
            caretUTF16Offset: 12,
            isComplete: true,
            containsAttachments: true,
            hitCap: false,
            problem: nil
        )
        let identifier = UUID()

        let record = KeyboardDraftRecord(fieldRead: result, documentIdentifier: identifier, updatedAt: Self.date)

        #expect(record.text == "Look  here|")
        #expect(record.caretUTF16Offset == 11)
        #expect(record.fieldEdit?.originalText == "Look \u{FFFC} here|")
        #expect(record.fieldEdit?.originalCaretUTF16Offset == 12)
        #expect(record.fieldEdit?.documentIdentifier == identifier.uuidString)
        #expect(record.fieldEdit?.containsAttachments == true)
        #expect(record.holdsUserText == false)
    }

    @Test func whatCountsAsTheUsersText() {
        let fieldEdit = KeyboardDraftRecord.FieldEdit(originalText: "Hello", isSelection: false, originalCaretUTF16Offset: 5, documentIdentifier: nil)

        #expect(KeyboardDraftRecord(text: "", caretUTF16Offset: 0, updatedAt: Self.date).holdsUserText == false)
        #expect(KeyboardDraftRecord(text: "Dictated", caretUTF16Offset: 0, updatedAt: Self.date).holdsUserText)
        #expect(KeyboardDraftRecord(text: "Hello", caretUTF16Offset: 0, updatedAt: Self.date, fieldEdit: fieldEdit).holdsUserText == false)
        #expect(KeyboardDraftRecord(text: "Hello!", caretUTF16Offset: 0, updatedAt: Self.date, fieldEdit: fieldEdit).holdsUserText)
    }
}

@MainActor
struct KeyboardFieldEditControllerTests {
    private static let date = Date(timeIntervalSince1970: 1_796_000_000)

    private final class PresenterSpy: KeyboardDraftPresenting {
        var presented: [Bool] = []

        func presentDraftEditor(expanded: Bool) {
            presented.append(expanded)
        }
    }

    private struct Rig {
        let host: KeyboardFakeHostField
        let controller: KeyboardFieldEditController
        let defaults: UserDefaults
        let suiteName: String
        let presenter: PresenterSpy

        @MainActor
        init(host: KeyboardFakeHostField, maximumUTF16Length: Int = KeyboardFieldTextReader.maximumUTF16Length) {
            presenter = PresenterSpy()
            suiteName = "KeyboardFieldEditControllerTests.\(UUID().uuidString)"
            defaults = UserDefaults(suiteName: suiteName)!
            self.host = host
            let fixedDate = KeyboardFieldEditControllerTests.date
            let controller = KeyboardFieldEditController(
                defaults: defaults,
                maximumUTF16Length: maximumUTF16Length,
                sleep: { [unowned host] in host.sleep($0) },
                now: { [unowned host] in host.now },
                date: { fixedDate }
            )
            host.onHostUpdate = { [unowned controller] in _ = controller.hostDidUpdate() }
            self.controller = controller
        }

        @MainActor
        func editField() async -> KeyboardFieldEditController.EditOutcome {
            await controller.editField(proxy: host, documentIdentifier: nil, presenter: presenter)
        }

        func tearDown() {
            defaults.removePersistentDomain(forName: suiteName)
        }
    }

    @Test func editFieldSavesTheFieldAsTheDraftAndAsksForTheEditor() async throws {
        let rig = Rig(host: KeyboardFakeHostField("Dear team, the| plan changed. Ёлки 🎄", contextLimit: .characters(6)))
        defer { rig.tearDown() }

        let outcome = await rig.editField()

        let draft = try #require(KeyboardDraftRecord.read(from: rig.defaults))
        #expect(outcome == .opened(draft))
        #expect(draft.text == "Dear team, the plan changed. Ёлки 🎄")
        #expect(draft.caretUTF16Offset == 14)
        #expect(draft.updatedAt == Self.date)
        #expect(draft.fieldEdit?.originalText == draft.text)
        #expect(draft.fieldEdit?.isSelection == false)
        #expect(draft.fieldEdit?.originalCaretUTF16Offset == 14)
        #expect(rig.presenter.presented == [true])
        #expect(rig.controller.statusText == nil)
        #expect(rig.controller.isBusy == false)
        #expect(rig.host.caret == 14)
    }

    @Test func editFieldTakesOnlyTheSelection() async throws {
        let host = KeyboardFakeHostField(text: "One two three", caretUTF16Offset: 4, selectionUTF16Length: 3)
        let rig = Rig(host: host)
        defer { rig.tearDown() }

        _ = await rig.editField()

        let draft = try #require(KeyboardDraftRecord.read(from: rig.defaults))
        #expect(draft.text == "two")
        #expect(draft.caretUTF16Offset == 3)
        #expect(draft.fieldEdit?.isSelection == true)
        #expect(host.movesRequested.isEmpty)
    }

    @Test func editFieldNeverReplacesADraftHoldingTheUsersText() async {
        let rig = Rig(host: KeyboardFakeHostField("Field| text"))
        defer { rig.tearDown() }
        let dictated = KeyboardDraftRecord(text: "Dictated words", caretUTF16Offset: 14, updatedAt: Self.date)
        dictated.write(to: rig.defaults)

        let outcome = await rig.editField()

        #expect(outcome == .keptDraft)
        #expect(KeyboardDraftRecord.read(from: rig.defaults) == dictated)
        #expect(rig.presenter.presented == [true])
        #expect(rig.controller.statusText == KeyboardFieldEditController.keptDraftMessage)
        #expect(rig.host.movesRequested.isEmpty)
    }

    @Test func editFieldReplacesAnUntouchedDraftFromAnotherField() async throws {
        let rig = Rig(host: KeyboardFakeHostField("New| field"))
        defer { rig.tearDown() }
        let untouched = KeyboardDraftRecord(
            text: "Old",
            caretUTF16Offset: 3,
            updatedAt: Self.date,
            fieldEdit: .init(originalText: "Old", isSelection: false, originalCaretUTF16Offset: 3, documentIdentifier: nil)
        )
        untouched.write(to: rig.defaults)

        _ = await rig.editField()

        #expect(try #require(KeyboardDraftRecord.read(from: rig.defaults)).text == "New field")
    }

    @Test func aFieldPastTheCapSavesNothingAndSaysSo() async {
        let rig = Rig(host: KeyboardFakeHostField(text: String(repeating: "word ", count: 40), caretUTF16Offset: 10), maximumUTF16Length: 50)
        defer { rig.tearDown() }

        let outcome = await rig.editField()

        #expect(outcome == .tooLong)
        #expect(KeyboardDraftRecord.read(from: rig.defaults) == nil)
        #expect(rig.presenter.presented.isEmpty)
        #expect(rig.controller.statusText == KeyboardFieldEditController.tooLongMessage)
        #expect(rig.host.caret == 10)
    }

    @Test func anEditedDraftGoesBackInPlaceOfTheFieldsText() async throws {
        let rig = Rig(host: KeyboardFakeHostField("Hi Anna,| see you on Tuesday. — Н.", contextLimit: .characters(8)))
        defer { rig.tearDown() }
        _ = await rig.editField()
        let draft = try #require(KeyboardDraftRecord.read(from: rig.defaults))
        let fieldEdit = try #require(draft.fieldEdit)

        // The draft editor changes the text and Insert hands it back.
        let edited = "Hi Anna, see you on Thursday instead. — Н."
        let outcome = await rig.controller.replaceFieldText(fieldEdit, with: edited, caretUTF16Offset: 8, proxy: rig.host)

        #expect(outcome == .replaced)
        #expect(rig.host.text == edited)
        #expect(rig.host.caret == 8)
        #expect(rig.controller.isBusy == false)
        #expect(rig.controller.statusText == nil)
    }

    @Test func anEditedDraftForAFieldThatChangedLeavesTheFieldAlone() async throws {
        let rig = Rig(host: KeyboardFakeHostField("Draft| reply"))
        defer { rig.tearDown() }
        _ = await rig.editField()
        let fieldEdit = try #require(KeyboardDraftRecord.read(from: rig.defaults)?.fieldEdit)
        // The message was sent meanwhile, and the field is empty.
        rig.host.userSets("")

        let outcome = await rig.controller.replaceFieldText(fieldEdit, with: "Better reply", caretUTF16Offset: nil, proxy: rig.host)

        #expect(outcome == .unsafe(.lengthMismatch))
        #expect(rig.host.text.isEmpty)
        #expect(rig.host.editCount == 0)
    }
}
