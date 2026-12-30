import AppKit

/// Chooses the date and time of an alarm, in a popover on the note.
final class AlarmPicker: NSViewController {
    /// Called with the date, or nil if it was cancelled.
    var onDone: ((Date?) -> Void)?
    private let picker = NSDatePicker()

    init(date: Date) {
        super.init(nibName: nil, bundle: nil)
        picker.dateValue = date
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        picker.locale = Locale(identifier: "en_GB") // 24-hour clock
        picker.minDate = .now
        picker.setAccessibilityLabel("Alarm date and time")
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelPressed))
        cancel.keyEquivalent = "\u{1b}"
        let set = NSButton(title: "Set Alarm", target: self, action: #selector(setPressed))
        set.keyEquivalent = "\r"
        let buttons = NSStackView(views: [cancel, set])
        let stack = NSStackView(views: [picker, buttons])
        stack.orientation = .vertical
        stack.alignment = .trailing
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        view = stack
    }

    @objc private func cancelPressed() { onDone?(nil) }

    @objc private func setPressed() {
        // The picker has no seconds: ring when the minute starts.
        let date = Calendar.current.dateInterval(of: .minute, for: picker.dateValue)?.start ?? picker.dateValue
        onDone?(date)
    }
}
