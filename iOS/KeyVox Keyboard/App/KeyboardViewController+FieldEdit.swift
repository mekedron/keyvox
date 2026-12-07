import UIKit

/// Edit Field on the toolbar: reads the field's text, or its selection, into the keyboard's draft
/// and asks for the draft editor (`KeyboardDraftPresenting`); and, for the draft editor's Insert,
/// puts the edited text back in place of the field's text when that is safe
/// (`replaceFieldText(for:with:caretUTF16Offset:)`). While a walk moves the cursor, the host's reports
/// of text and selection changes go to it, typing is held, and tapping the status in the suggestion
/// bar stops it.
extension KeyboardViewController: KeyboardDraftPresenting {}

extension KeyboardViewController {
    func activateFieldEditBindings() {
        guard let rootContainerView else { return }
        rootContainerView.editFieldButton.addTarget(self, action: #selector(handleEditFieldTap), for: .touchUpInside)
        rootContainerView.suggestionBarView.onStatusSelected = { [weak self] in
            self?.fieldEditController.cancel()
        }
        fieldEditController.onChange = { [weak self] in
            self?.applyFieldEditState()
        }
        fieldEditController.onWalkFinished = { [weak self] in
            // The host's reports went to the walk; the keyboard catches up with the field once.
            self?.handleTypingContextChange()
            self?.noteFieldChangeForDictation()
        }
        applyFieldEditState()
    }

    func deactivateFieldEditBindings() {
        fieldEditController.cancel()
        rootContainerView?.editFieldButton.removeTarget(self, action: #selector(handleEditFieldTap), for: .touchUpInside)
        rootContainerView?.suggestionBarView.onStatusSelected = nil
    }

    /// Hands a host report of a text or selection change to the walk under way; true when there is
    /// one, and the keyboard's own handling waits until it ends.
    func absorbsHostUpdateForFieldEdit() -> Bool {
        fieldEditController.hostDidUpdate()
    }

    /// Whether the suggestion bar shows Edit Field's status.
    var showsFieldEditStatus: Bool {
        fieldEditController.statusText != nil
    }

    @objc
    func handleEditFieldTap() {
        guard hasFullAccess else {
            setFullAccessInstructionsPresented(true)
            return
        }
        guard keyboardState == .idle, fieldEditController.isBusy == false else { return }
        interactionHaptics.emitMediumIfEnabled()
        let documentIdentifier = KeyboardDocumentIdentifier.read(from: textDocumentProxy)
        let proxy = makeFieldEditProxy()
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.fieldEditController.editField(
                proxy: proxy,
                documentIdentifier: documentIdentifier,
                presenter: self
            )
        }
    }

    /// For the draft editor's Insert on a draft begun from a field: replaces the field's text, or its
    /// selection, with `text` when every safety check passes. On `unsafe` nothing in the field
    /// changed, and the caller inserts `text` at the cursor instead or offers to copy it; on `failed`
    /// the field holds part of the change or all of it, and the caller must not insert it again.
    func replaceFieldText(
        for fieldEdit: KeyboardDraftRecord.FieldEdit,
        with text: String,
        caretUTF16Offset: Int?
    ) async -> KeyboardFieldTextReplacer.Outcome {
        await fieldEditController.replaceFieldText(
            fieldEdit,
            with: text,
            caretUTF16Offset: caretUTF16Offset,
            proxy: makeFieldEditProxy()
        )
    }

    private func makeFieldEditProxy() -> KeyboardTextDocumentProxyAdapter {
        KeyboardTextDocumentProxyAdapter(proxyProvider: { [weak self] in
            self?.textDocumentProxy
        })
    }

    private func applyFieldEditState() {
        rootContainerView?.suggestionBarView.showStatus(fieldEditController.statusText)
        rootContainerView?.keyGridView.isUserInteractionEnabled = fieldEditController.isBusy == false
        updateUI()
    }
}
