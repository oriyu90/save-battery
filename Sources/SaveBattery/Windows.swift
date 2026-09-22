// SPDX-License-Identifier: MIT

import AppKit

/// Base class for the app's small utility windows. The app runs in accessory
/// mode, so windows must be explicitly activated to come to the front.
class UtilityWindowController: NSWindowController, NSWindowDelegate {
    init(title: String, contentSize: NSSize) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func showAndActivate() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Hide instead of close so the window can be shown again later.
        sender.orderOut(nil)
        return false
    }
}

/// Diagnostics window: report text plus copy/refresh buttons.
///
/// The report itself is generated asynchronously by the app delegate; the
/// window only renders the finished string so the main thread never blocks
/// on external tools such as pmset.
final class DiagnosticsWindowController: UtilityWindowController {
    private var textView: NSTextView!
    private var copyButton: NSButton!
    private var lastReport = ""
    private var refreshHandler: (() -> Void)?

    init() {
        let contentSize = NSSize(width: 560, height: 460)
        super.init(title: L10n.t("diag.title"), contentSize: contentSize)

        guard let window else { return }
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        window.contentView = stack
        if let contentView = window.contentView {
            stack.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: contentView.topAnchor),
                stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
                stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            ])
        }

        let header = NSTextField(labelWithString: L10n.t("diag.header"))
        header.font = NSFont.boldSystemFont(ofSize: 13)
        stack.addArrangedSubview(header)

        let refreshButton = NSButton(
            title: L10n.t("diag.refresh"),
            target: self,
            action: #selector(refreshReport)
        )
        copyButton = NSButton(
            title: L10n.t("diag.copy"),
            target: self,
            action: #selector(copyReport)
        )
        let buttons = NSStackView(views: [refreshButton, copyButton])
        buttons.orientation = .horizontal
        stack.addArrangedSubview(buttons)

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 340))
        scrollView.hasVerticalScroller = true
        let container = NSTextContainer(containerSize: NSSize(width: 520, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        textView = NSTextView(frame: scrollView.bounds, textContainer: container)
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        scrollView.documentView = textView
        stack.addArrangedSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.heightAnchor.constraint(equalToConstant: 340),
            scrollView.widthAnchor.constraint(equalToConstant: 520),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Sets the handler invoked when the user presses Refresh. The handler
    /// must regenerate the report asynchronously and call `display`.
    func setRefreshHandler(_ handler: @escaping () -> Void) {
        refreshHandler = handler
    }

    /// Shows the window and renders a finished report.
    func display(report: String) {
        lastReport = report
        textView.string = report
        showAndActivate()
    }

    @objc private func refreshReport() {
        refreshHandler?()
    }

    @objc private func copyReport() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(lastReport, forType: .string)
        copyButton.title = L10n.t("diag.copied")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.copyButton.title = L10n.t("diag.copy")
        }
    }
}

/// Setup guide for the Shortcuts integration, including a field to rename the
/// shortcut the app looks for.
final class GuideWindowController: UtilityWindowController {
    private var nameField: NSTextField!
    private var onNameChanged: ((String) -> Void)?

    init() {
        let contentSize = NSSize(width: 540, height: 420)
        super.init(title: L10n.t("guide.title"), contentSize: contentSize)

        guard let window else { return }
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        window.contentView = stack
        if let contentView = window.contentView {
            stack.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: contentView.topAnchor),
                stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            ])
        }

        let guideText = NSTextField(wrappingLabelWithString: L10n.t("guide.body"))
        guideText.preferredMaxLayoutWidth = 500
        guideText.font = NSFont.systemFont(ofSize: 13)
        stack.addArrangedSubview(guideText)

        let nameRow = NSStackView()
        nameRow.orientation = .horizontal
        nameRow.spacing = 8
        let nameLabel = NSTextField(labelWithString: L10n.t("guide.shortcutName"))
        nameField = NSTextField(string: Settings.shortcutName)
        nameField.target = self
        nameField.action = #selector(saveName)
        nameField.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            nameField.widthAnchor.constraint(equalToConstant: 220),
        ])
        let saveButton = NSButton(title: L10n.t("guide.saveName"), target: self, action: #selector(saveName))
        nameRow.addArrangedSubview(nameLabel)
        nameRow.addArrangedSubview(nameField)
        nameRow.addArrangedSubview(saveButton)
        stack.addArrangedSubview(nameRow)

        let openShortcuts = NSButton(
            title: L10n.t("guide.openShortcuts"),
            target: self,
            action: #selector(openShortcutsApp)
        )
        stack.addArrangedSubview(openShortcuts)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func setOnNameChanged(_ handler: @escaping (String) -> Void) {
        onNameChanged = handler
    }

    @objc private func saveName() {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        Settings.setShortcutName(name)
        onNameChanged?(name)
    }

    @objc private func openShortcutsApp() {
        guard let url = URL(string: "shortcuts://") else { return }
        NSWorkspace.shared.open(url)
    }
}
