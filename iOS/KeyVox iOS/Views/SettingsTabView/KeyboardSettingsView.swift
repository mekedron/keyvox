import KeyVoxKeyboardThemes
import SwiftUI

/// The KeyVox keyboard's settings, opened from the Keyboard row in Settings: the Toolbar card that
/// opens `KeyboardToolbarScreen`, then the typing toggles as single-line rows, then Adaptive Key
/// Targets, Swipe to Delete Words, Swipe to Restore Words, and 123 Works Like Shift with how they
/// work, then the
/// Languages row that opens `KeyboardLanguagesSettingsView`, then the layout options with their
/// descriptions, the Emoji Key among them, then resetting what the keyboard learned from the
/// user's typing.
struct KeyboardSettingsView: View {
    @EnvironmentObject private var settingsStore: AppSettingsStore
    @Binding var pendingDeletionConfirmation: SettingsPendingDeletionConfirmation?
    /// The section to bring as high on screen as it can go once the screen has appeared.
    var initialSection: KeyboardSettingsSection?
    @State private var hasShownInitialSection = false
    /// The section glowing for a moment after the screen brought it into view.
    @State private var glowingSection: KeyboardSettingsSection?
    /// Whether the device has a hinge, so the Split Keyboard card shows.
    @EnvironmentObject private var hingePresence: AppHingePresence

    var body: some View {
        AppScrollScreen(additionalTopContentInset: AppScreenContentInset.tabPageTop) {
            ScrollViewReader { scroller in
                VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {
                    KeyboardToolbarCard()
                    typingSection
                    adaptiveKeyTargetsSection
                    deleteSwipeSection
                    restoreSwipeSection
                    pageKeyShiftSection
                    languagesSection
                    classicThemeSection
                        .appHighlightGlow(isActive: glowingSection == .classicTheme)
                        .id(KeyboardSettingsSection.classicTheme)
                    // Only a foldable's open inner display splits the keyboard.
                    if hingePresence.hasHinge {
                        splitKeyboardSection
                    }
                    emojiKeySection
                    compactKeysSection
                        .appHighlightGlow(isActive: glowingSection == .compactKeys)
                        .id(KeyboardSettingsSection.compactKeys)
                    openOnNumberPageSection
                    resetLearnedWordsSection
                }
                // A scroll asked for while the screen slides in is undone as it settles, so the
                // section is shown once the screen has finished appearing.
                .background(
                    ViewDidAppearObserver {
                        guard let initialSection, !hasShownInitialSection else { return }
                        hasShownInitialSection = true
                        withAnimation {
                            scroller.scrollTo(initialSection, anchor: .top)
                        } completion: {
                            pulseGlow(on: initialSection)
                        }
                    }
                )
            }
        }
        .navigationTitle(KeyboardSettingsCopy.screenTitle)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Glows the section in and out once, so the user sees which setting the screen opened for.
    private func pulseGlow(on section: KeyboardSettingsSection) {
        withAnimation(.easeOut(duration: 0.35)) {
            glowingSection = section
        } completion: {
            withAnimation(.easeIn(duration: 0.8)) {
                glowingSection = nil
            }
        }
    }

    private var languagesSection: some View {
        NavigationLink(value: SettingsDestination.keyboardLanguages) {
            AppCard {
                HStack(alignment: .center, spacing: 12) {
                    SettingsRow(
                        icon: "globe",
                        title: KeyboardLanguagesSettingsCopy.screenTitle,
                        description: KeyboardLanguagesSettingsCopy.screenDescription
                    ) {
                        EmptyView()
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 28, weight: .heavy))
                        .foregroundStyle(.yellow)
                        .frame(width: 56)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var typingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            AppCard {
                VStack(spacing: 16) {
                    if AppDevice.isPad == false {
                        SettingsRow(
                            icon: "iphone.radiowaves.left.and.right",
                            title: KeyboardSettingsCopy.hapticsTitle,
                            isOn: $settingsStore.keyboardHapticsEnabled
                        )
                        divider
                    }
                    SettingsRow(
                        icon: "textformat",
                        title: KeyboardSettingsCopy.autoCapitalizationTitle,
                        isOn: $settingsStore.autoCapitalizationEnabled
                    )
                    divider
                    SettingsRow(
                        icon: "text.badge.checkmark",
                        title: KeyboardSettingsCopy.autoCorrectionTitle,
                        isOn: $settingsStore.autoCorrectionEnabled
                    )
                    divider
                    SettingsRow(
                        icon: "capslock",
                        title: KeyboardSettingsCopy.capsLockTitle,
                        isOn: $settingsStore.shiftCapsLockEnabled
                    )
                    divider
                    SettingsRow(
                        icon: "text.word.spacing",
                        title: KeyboardSettingsCopy.predictiveTextTitle,
                        isOn: $settingsStore.predictiveTextEnabled
                    )
                    divider
                    SettingsRow(
                        icon: "hand.draw",
                        title: KeyboardSettingsCopy.swipeTypingTitle,
                        isOn: $settingsStore.swipeTypingEnabled
                    )
                    divider
                    SettingsRow(
                        icon: "space",
                        title: KeyboardSettingsCopy.periodShortcutTitle,
                        isOn: $settingsStore.periodShortcutEnabled
                    )
                }
            }

            Text(KeyboardSettingsCopy.periodShortcutDescription)
                .font(.appFont(15, variant: .light))
                .foregroundStyle(.white.opacity(0.7))
                .padding(.horizontal, AppTheme.cardPadding)
        }
    }

    /// The letter keys taking touches near their edges for the letter the typing likely wants next,
    /// with how it works, since the keys look the same either way.
    private var adaptiveKeyTargetsSection: some View {
        AppCard {
            SettingsRow(
                icon: "scope",
                title: KeyboardSettingsCopy.adaptiveKeyTargetsTitle,
                description: KeyboardSettingsCopy.adaptiveKeyTargetsDescription,
                isOn: $settingsStore.adaptiveKeyTargetsEnabled
            )
        }
    }

    /// The swipe from the delete key that deletes whole words, with how it works, since the
    /// keyboard itself never shows it, and, while it is on, how far it slides.
    private var deleteSwipeSection: some View {
        AppCard {
            VStack(alignment: .leading, spacing: 16) {
                SettingsRow(
                    icon: "delete.left",
                    title: KeyboardSettingsCopy.deleteSwipeTitle,
                    description: KeyboardSettingsCopy.deleteSwipeDescription,
                    isOn: $settingsStore.deleteSwipeEnabled
                )
                if settingsStore.deleteSwipeEnabled {
                    divider
                    KeyboardDeleteSwipeDistancesView()
                }
            }
        }
    }

    /// The swipe from Shift that brings back words delete just deleted, with how it works, since
    /// the keyboard itself never shows it.
    private var restoreSwipeSection: some View {
        AppCard {
            SettingsRow(
                icon: "shift",
                title: KeyboardSettingsCopy.restoreSwipeTitle,
                description: KeyboardSettingsCopy.restoreSwipeDescription,
                isOn: $settingsStore.restoreSwipeEnabled
            )
        }
    }

    /// The setting that makes 123 work like Shift, with how its taps work, since the keyboard itself
    /// shows only the locked page.
    private var pageKeyShiftSection: some View {
        AppCard {
            SettingsRow(
                icon: "textformat.123",
                title: KeyboardSettingsCopy.pageKeyShiftTitle,
                description: KeyboardSettingsCopy.pageKeyShiftDescription,
                isOn: $settingsStore.pageKeyShiftEnabled
            )
        }
    }

    private var classicThemeSection: some View {
        AppCard {
            SettingsRow(
                icon: "paintpalette",
                title: KeyboardSettingsCopy.classicThemeTitle,
                description: KeyboardSettingsCopy.classicThemeDescription,
                isOn: Binding(
                    get: { settingsStore.keyboardTheme == .classic },
                    set: { settingsStore.keyboardTheme = $0 ? .classic : .keyVox }
                )
            )
        }
    }

    /// The Split Keyboard switch with how to split and join the keys, which the keyboard itself
    /// never explains, and the switch that puts the split keyboard's number pad at the left edge.
    private var splitKeyboardSection: some View {
        AppCard {
            VStack(spacing: 16) {
                SettingsRow(
                    icon: "rectangle.split.2x1",
                    title: KeyboardSettingsCopy.splitKeyboardTitle,
                    description: KeyboardSettingsCopy.splitKeyboardDescription,
                    isOn: $settingsStore.splitKeyboardEnabled
                )
                divider
                SettingsRow(
                    icon: "hand.point.left",
                    title: KeyboardSettingsCopy.leftHandedNumberPadTitle,
                    isOn: $settingsStore.leftHandedKeyboardLayoutEnabled
                )
            }
        }
    }

    /// The emoji key on the keyboard's bottom row, with where the emoji keyboard is without it, as
    /// the keyboard itself never says.
    private var emojiKeySection: some View {
        AppCard {
            SettingsRow(
                // Drawn as an outline on this always-dark screen.
                icon: "face.smiling.inverse",
                title: KeyboardSettingsCopy.emojiKeyTitle,
                description: KeyboardSettingsCopy.emojiKeyDescription,
                isOn: $settingsStore.emojiKeyEnabled
            )
        }
    }

    private var compactKeysSection: some View {
        AppCard {
            SettingsRow(
                icon: "keyboard.chevron.compact.down",
                title: KeyboardSettingsCopy.compactKeysTitle,
                description: KeyboardSettingsCopy.compactKeysDescription,
                isOn: $settingsStore.compactKeysEnabled
            )
        }
    }

    private var openOnNumberPageSection: some View {
        AppCard {
            SettingsRow(
                icon: "textformat.123",
                title: KeyboardSettingsCopy.openOnNumberPageTitle,
                description: KeyboardSettingsCopy.openOnNumberPageDescription,
                isOn: $settingsStore.opensOnNumberPage
            )
        }
    }

    /// With one typing language the button asks to reset at once; with several it opens a menu of
    /// the languages and all of them, and the choice is what the confirmation resets.
    private var resetLearnedWordsSection: some View {
        VStack(spacing: 8) {
            let languages = settingsStore.keyboardTypingLanguageSelection.languages
            if languages.count > 1 {
                Menu {
                    ForEach(languages, id: \.identifier) { language in
                        Button(KeyboardTypingLanguageName.displayName(for: language.identifier)) {
                            pendingDeletionConfirmation = .learnedWords(.language(language.identifier))
                        }
                    }
                    Button(KeyboardSettingsCopy.resetLearnedWordsAllLanguagesTitle) {
                        pendingDeletionConfirmation = .learnedWords(.allLanguages)
                    }
                } label: {
                    resetLearnedWordsButton {}
                        .allowsHitTesting(false)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
            } else {
                resetLearnedWordsButton { pendingDeletionConfirmation = .learnedWords(.keyboard) }
            }

            Text(KeyboardSettingsCopy.resetLearnedWordsHint)
                .font(.appFont(15, variant: .light))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func resetLearnedWordsButton(action: @escaping () -> Void) -> some View {
        AppActionButton(
            title: KeyboardSettingsCopy.resetLearnedWordsTitle,
            style: .secondary,
            fillsWidth: true,
            size: .regular,
            fontSize: 16,
            action: action
        )
    }

    private var divider: some View {
        Divider()
            .overlay(.white.opacity(0.22))
    }
}
