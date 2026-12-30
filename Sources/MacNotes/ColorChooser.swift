import AppKit
import MacNotesCore

/// The system's colour panel. There is only one, so it changes only what it was last opened for.
@MainActor
final class ColorChooser: NSObject {
    /// The note the panel is open for, if it is open for one.
    private(set) var noteID: String?
    private var onChoose: ((RGB) -> Void)?

    func begin(current: RGB, noteID: String?, onChoose: @escaping (RGB) -> Void) {
        end() // so that setting the panel's colour does not change what it was open for
        let panel = NSColorPanel.shared
        // Setting the colour also tells whoever used the panel last, who may be gone.
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.showsAlpha = false
        panel.color = NSColor(current)
        panel.setTarget(self)
        panel.setAction(#selector(colorChosen(_:)))
        self.noteID = noteID
        self.onChoose = onChoose
    }

    func show() {
        NSApp.activate()
        NSColorPanel.shared.makeKeyAndOrderFront(nil)
    }

    func end() {
        noteID = nil
        onChoose = nil
    }

    @objc func colorChosen(_ sender: NSColorPanel) {
        guard let color = sender.color.usingColorSpace(.sRGB) else { return }
        onChoose?(RGB(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent))
    }
}
