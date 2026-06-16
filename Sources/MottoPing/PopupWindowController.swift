import AppKit

final class PopupWindowController: NSWindowController {
    private var closeTimer: Timer?

    init(motto: Motto, duration: TimeInterval) {
        let contentView = PopupView(text: motto.text)
        let screen = NSScreen.screens.first ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let windowSize = contentView.preferredWindowSize(maxHeight: visibleFrame.height - 80)
        let window = NSPanel(
            contentRect: NSRect(origin: .zero, size: windowSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.contentView = contentView
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .transient]
        window.hidesOnDeactivate = false
        super.init(window: window)
        contentView.onClose = { [weak self] in self?.close() }
        closeTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            self?.close()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showInPrimaryScreen() {
        guard let window else { return }
        let screen = NSScreen.screens.first ?? NSScreen.main
        let frame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 20
        let origin = NSPoint(
            x: frame.maxX - window.frame.width - margin,
            y: frame.maxY - window.frame.height
        )
        window.setFrameOrigin(origin)
        window.orderFrontRegardless()
    }

    override func close() {
        closeTimer?.invalidate()
        closeTimer = nil
        super.close()
    }
}

private final class PopupView: NSView {
    var onClose: (() -> Void)?

    private let text: String
    private let textView: WrappedTextView
    private let visualEffectView = NSVisualEffectView()
    private let borderView = BorderView()
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "MottoPing")
    private let copyButton = NSButton(title: "", target: nil, action: nil)
    private let closeButton = NSButton(title: "", target: nil, action: nil)
    private let contentWidth: CGFloat = 320
    private let horizontalPadding: CGFloat = 18
    private let topPadding: CGFloat = 14
    private let bottomPadding: CGFloat = 16
    private let headerHeight: CGFloat = 24
    private let fontSize: CGFloat = 14

    init(text: String) {
        self.text = text
        textView = WrappedTextView(text: text, fontSize: fontSize)
        super.init(frame: .zero)
        wantsLayer = true

        visualEffectView.material = .popover
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.state = .active
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = 14
        visualEffectView.layer?.masksToBounds = true
        visualEffectView.translatesAutoresizingMaskIntoConstraints = false

        borderView.translatesAutoresizingMaskIntoConstraints = false

        iconView.image = NSImage(systemSymbolName: "quote.bubble.fill", accessibilityDescription: "MottoPing")
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        iconView.contentTintColor = .secondaryLabelColor
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        textView.translatesAutoresizingMaskIntoConstraints = false

        copyButton.image = NSImage(systemSymbolName: "doc.on.doc.fill", accessibilityDescription: "复制")
        copyButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        copyButton.imagePosition = .imageOnly
        copyButton.bezelStyle = .inline
        copyButton.isBordered = false
        copyButton.contentTintColor = .secondaryLabelColor
        copyButton.target = self
        copyButton.action = #selector(copyTapped)
        copyButton.toolTip = "复制格言"
        copyButton.translatesAutoresizingMaskIntoConstraints = false

        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "关闭")
        closeButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        closeButton.imagePosition = .imageOnly
        closeButton.bezelStyle = .inline
        closeButton.isBordered = false
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(closeTapped)
        closeButton.toolTip = "关闭"
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        addSubview(visualEffectView)
        addSubview(borderView)
        addSubview(iconView)
        addSubview(titleLabel)
        addSubview(textView)
        addSubview(copyButton)
        addSubview(closeButton)

        NSLayoutConstraint.activate([
            visualEffectView.topAnchor.constraint(equalTo: topAnchor),
            visualEffectView.leadingAnchor.constraint(equalTo: leadingAnchor),
            visualEffectView.trailingAnchor.constraint(equalTo: trailingAnchor),
            visualEffectView.bottomAnchor.constraint(equalTo: bottomAnchor),

            borderView.topAnchor.constraint(equalTo: topAnchor),
            borderView.leadingAnchor.constraint(equalTo: leadingAnchor),
            borderView.trailingAnchor.constraint(equalTo: trailingAnchor),
            borderView.bottomAnchor.constraint(equalTo: bottomAnchor),

            iconView.topAnchor.constraint(equalTo: topAnchor, constant: topPadding),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalPadding),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            titleLabel.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 7),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: copyButton.leadingAnchor, constant: -8),

            copyButton.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            copyButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
            copyButton.widthAnchor.constraint(equalToConstant: 36),
            copyButton.heightAnchor.constraint(equalToConstant: 32),

            closeButton.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            closeButton.widthAnchor.constraint(equalToConstant: 36),
            closeButton.heightAnchor.constraint(equalToConstant: 32),

            textView.topAnchor.constraint(equalTo: topAnchor, constant: topPadding + headerHeight + 10),
            textView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalPadding),
            textView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontalPadding),
            textView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -bottomPadding)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func closeTapped() {
        onClose?()
    }

    @objc private func copyTapped() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    func preferredWindowSize(maxHeight: CGFloat) -> CGSize {
        let textWidth = contentWidth - horizontalPadding * 2
        let boundingRect = WrappedTextView.boundingRect(for: text, fontSize: fontSize, width: textWidth)
        let height = ceil(boundingRect.height) + topPadding + headerHeight + 10 + bottomPadding
        return CGSize(width: contentWidth, height: min(max(height, 84), maxHeight))
    }
}

private final class BorderView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private final class WrappedTextView: NSView {
    private let attributedText: NSAttributedString

    init(text: String, fontSize: CGFloat) {
        attributedText = Self.attributedString(for: text, fontSize: fontSize)
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool {
        true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        attributedText.draw(
            with: bounds,
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
    }

    static func boundingRect(for text: String, fontSize: CGFloat, width: CGFloat) -> NSRect {
        attributedString(for: text, fontSize: fontSize).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
    }

    private static func attributedString(for text: String, fontSize: CGFloat) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byCharWrapping
        paragraph.lineSpacing = 2

        return NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph
            ]
        )
    }
}
