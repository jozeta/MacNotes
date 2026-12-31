import AppKit
import MacNotesCore
import SwiftUI

/// The settings window, with a toolbar tab per page like other Mac apps.
@MainActor
enum SettingsWindow {
    static func make(
        preferences: Preferences, hotKeys: HotKeys, loginItem: LoginItem, notesFolder: URL, chooseColor: @escaping () -> Void,
        chooseLabelColor: @escaping (NoteLabel) -> Void = { _ in }
    ) -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        func add(_ title: String, _ symbol: String, _ view: some View) {
            let host = NSHostingController(rootView: view.frame(width: 480).fixedSize(horizontal: false, vertical: true))
            host.sizingOptions = .preferredContentSize
            host.title = title
            let item = NSTabViewItem(viewController: host)
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }
        add("General", "gearshape", GeneralSettings(preferences: preferences, loginItem: loginItem, notesFolder: notesFolder))
        add("Note Style", "paintbrush", StyleSettings(preferences: preferences, chooseColor: chooseColor))
        add(groups, "rectangle.stack", GroupSettings(preferences: preferences))
        add(labels, "tag", LabelSettings(preferences: preferences, chooseColor: chooseLabelColor))
        let recorder = ShortcutRecorder(preferences: preferences, hotKeys: hotKeys)
        add("Shortcuts", "keyboard", ShortcutSettings(preferences: preferences, recorder: recorder))
        add("About", "info.circle", AboutView())
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    static let labels = "Labels", groups = "Groups"

    static func select(_ title: String, in window: NSWindow) {
        guard let tabs = window.contentViewController as? NSTabViewController,
              let index = tabs.tabViewItems.firstIndex(where: { $0.label == title }) else { return }
        tabs.selectedTabViewItemIndex = index
    }

    static func selectAbout(in window: NSWindow) {
        guard let tabs = window.contentViewController as? NSTabViewController else { return }
        tabs.selectedTabViewItemIndex = tabs.tabViewItems.count - 1
    }
}

private struct GeneralSettings: View {
    @Bindable var preferences: Preferences
    let loginItem: LoginItem
    let notesFolder: URL

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Open at login", isOn: Binding { loginItem.isOn } set: { loginItem.set($0) })
                        .disabled(!loginItem.isAvailable)
                    if let message = loginItem.message { Text(message).font(.callout).foregroundStyle(.secondary) }
                    if loginItem.needsApproval { Button("Open System Settings") { loginItem.openSystemSettings() } }
                }
                Toggle("Show icon in the Dock", isOn: $preferences.showDockIcon)
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Check for updates at startup", isOn: $preferences.checksForUpdates)
                    Text("Asks GitHub for the newest version. Nothing about you or your notes is sent.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section("New notes") {
                Picker("Position", selection: $preferences.newNotePosition) {
                    Text("Stuck to Desktop").tag(PositionMode.desktop)
                    Text("Always on Top").tag(PositionMode.onTop)
                    Text("Normal Window").tag(PositionMode.normal)
                }
            }
            Section("Alarms") {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Offer an alarm for dates you write", isOn: $preferences.offersAlarms)
                    Text("Shows a button at the bottom of the note. Dates are found on this Mac.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section("Files") {
                Picker("Empty trash after", selection: $preferences.trashDays) {
                    ForEach([7, 30, 90], id: \.self) { Text("\($0) days").tag(Int?.some($0)) }
                    Text("Never").tag(Int?.none)
                }
                LabeledContent("Notes folder") {
                    Button("Show in Finder") { NSWorkspace.shared.open(DataFolder.toShow(notes: notesFolder)) }
                }
            }
        }
        .formStyle(.grouped)
        // It may have been changed in System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in loginItem.refresh() }
    }
}

private struct StyleSettings: View {
    @Bindable var preferences: Preferences
    let chooseColor: () -> Void
    private let families = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 2) {
                    ForEach(ThemeID.allCases, id: \.self) { theme in
                        ThemeTile(theme: theme, color: preferences.newNoteColor, isSelected: preferences.noteStyle.theme == theme) {
                            preferences.noteStyle.theme = theme
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            } footer: {
                Text("The style applies to all notes. Each note keeps its own background colour.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section {
                Picker("Font", selection: $preferences.noteStyle.fontName) {
                    Text("Theme’s Font").tag(String?.none)
                    Divider()
                    ForEach(families, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                LabeledContent("Text size") {
                    HStack {
                        Slider(value: $preferences.noteStyle.fontSize, in: NoteStyle.fontSizes, step: 1) { Text("Text size") }
                            .labelsHidden()
                            .frame(width: 180)
                        Text("\(Int(preferences.noteStyle.fontSize)) pt").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
                Picker("Shadow", selection: $preferences.noteStyle.shadow) {
                    Text("None").tag(ShadowStrength.none)
                    Text("Light").tag(ShadowStrength.light)
                    Text("Medium").tag(ShadowStrength.medium)
                    Text("Strong").tag(ShadowStrength.strong)
                }
                .pickerStyle(.segmented)
                Picker("Padding", selection: $preferences.noteStyle.padding) {
                    Text("Small").tag(NotePadding.small)
                    Text("Medium").tag(NotePadding.medium)
                    Text("Large").tag(NotePadding.large)
                    Text("Extra Large").tag(NotePadding.extraLarge)
                }
                Toggle("Word wrap", isOn: $preferences.noteStyle.wrapsText)
            }
            Section {
                Picker("Transparency", selection: $preferences.transparency) {
                    Text("Light").tag(NoteTransparency.light)
                    Text("Medium").tag(NoteTransparency.medium)
                    Text("Strong").tag(NoteTransparency.strong)
                }
                .pickerStyle(.segmented)
                Toggle("Make all notes transparent", isOn: $preferences.allNotesAreTransparent)
            } footer: {
                Text("For one note, choose Transparent in its ⋯ menu. A note is solid while the pointer is over it or you write in it.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Default colour") {
                    ColorSwatches(color: $preferences.newNoteColor, chooseOther: chooseColor)
                }
            } footer: {
                Text("Used for new notes. To change a note you already have, use Background in its ⋯ menu.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// The preset colours, and a button for any other.
private struct ColorSwatches: View {
    @Binding var color: RGB
    let chooseOther: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(NoteColors.presets, id: \.name) { preset in
                swatch(preset.rgb, name: preset.name) { color = preset.rgb }
            }
            if !NoteColors.presets.contains(where: { $0.rgb == color }) {
                swatch(color, name: "Other colour", action: chooseOther)
            }
            Button("Other…", action: chooseOther)
        }
    }

    private func swatch(_ rgb: RGB, name: String, action: @escaping () -> Void) -> some View {
        let isSelected = rgb == color
        return Button(action: action) {
            Circle()
                .fill(Color(nsColor: NSColor(rgb)))
                .strokeBorder(.gray.opacity(0.6))
                .frame(width: 20, height: 20)
                .padding(3)
                .overlay { Circle().strokeBorder(.tint, lineWidth: isSelected ? 2 : 0) }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A small note in the look of a theme.
private struct ThemeTile: View {
    let theme: ThemeID
    let color: RGB
    let isSelected: Bool
    let choose: () -> Void

    var body: some View {
        let paper = NotePaper(theme: theme, color: color)
        Button(action: choose) {
            VStack(spacing: 6) {
                Image(size: CGSize(width: 92, height: 84)) { context in
                    context.withCGContext { cgContext in
                        cgContext.translateBy(x: 0, y: 84)
                        cgContext.scaleBy(x: 1, y: -1)
                        NSGraphicsContext.saveGraphicsState()
                        NSGraphicsContext.current = NSGraphicsContext(cgContext: cgContext, flipped: false)
                        let bounds = CGRect(x: 0, y: 0, width: 92, height: 84)
                        let rect = CGRect(x: 8, y: 12, width: 72, height: 66)
                        paper.drawShadow(.light, around: rect, in: bounds)
                        paper.draw(in: rect)
                        NSGraphicsContext.restoreGraphicsState()
                    }
                }
                .overlay {
                    Text("Aa")
                        .font(Font(NoteTextView.font(for: NoteStyle(theme: theme, fontSize: 20)) as CTFont))
                        .foregroundStyle(Color(nsColor: paper.textColor))
                        .offset(x: theme == .notebook ? 10 : -2)
                }
                Text(theme.title).fontWeight(isSelected ? .semibold : .regular)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 3)
            .background(isSelected ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: isSelected ? 2 : 0) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(theme.title) theme")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension ThemeID {
    var title: String {
        switch self {
        case .mac: "Mac"
        case .realistic: "Realistic"
        case .cartoon: "Cartoon"
        case .notebook: "Notebook"
        }
    }
}
