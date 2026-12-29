import AppKit

final class PopupWindowController: NSWindowController {
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    var onFavoriteChanged: ((Bool) -> Void)?
    var onDelete: (() -> Void)?
    var onClosed: (() -> Void)?

    private var closeTimer: Timer?
    private var didNotifyClosed = false
    private let displayDuration: TimeInterval
    private var remainingDuration: TimeInterval
    private(set) var isPinned = false

    init(motto: Motto, duration: TimeInterval) {
        displayDuration = duration
        remainingDuration = duration
        let contentView = PopupView(text: motto.text, isFavorite: motto.isFavorite)
        let screen = NSScreen.screens.first ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let windowSize = contentView.preferredWindowSize(maxHeight: visibleFrame.height - 80)
        let window = NSPanel(
            contentRect: NSRect(origin: .zero, size: windowSize),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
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
        window.minSize = PopupView.minimumWindowSize()
        window.maxSize = PopupView.maximumWindowSize(for: visibleFrame)
        super.init(window: window)
        contentView.onClose = { [weak self] in self?.close() }
        contentView.onPrevious = { [weak self] in self?.onPrevious?() }
        contentView.onPinChanged = { [weak self] pinned in
            self?.setPinned(pinned)
        }
        contentView.onNext = { [weak self] in
            self?.onNext?()
        }
        contentView.onFavoriteChanged = { [weak self] isFavorite in
            self?.onFavoriteChanged?(isFavorite)
        }
        contentView.onDelete = { [weak self] in
            self?.confirmDelete(mottoText: motto.text)
        }
        scheduleAutoClose(after: duration)
    }

    private func confirmDelete(mottoText: String) {
        let resumeDuration: TimeInterval
        if let closeTimer, closeTimer.isValid {
            resumeDuration = max(closeTimer.fireDate.timeIntervalSinceNow, 0)
        } else {
            resumeDuration = remainingDuration
        }
        closeTimer?.invalidate()
        closeTimer = nil

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "删除这条格言？"
        alert.informativeText = String(mottoText.prefix(160))
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")

        if alert.runModal() == .alertFirstButtonReturn {
            onDelete?()
            close()
        } else if !isPinned {
            scheduleAutoClose(after: resumeDuration > 0 ? resumeDuration : displayDuration)
        }
    }

    private func scheduleAutoClose(after interval: TimeInterval) {
        closeTimer?.invalidate()
        closeTimer = nil
        guard !isPinned, interval > 0 else { return }
        remainingDuration = interval
        closeTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            guard let self, !self.isPinned else { return }
            self.close()
        }
    }

    private func setPinned(_ pinned: Bool) {
        isPinned = pinned
        if pinned {
            if let timer = closeTimer, timer.isValid {
                remainingDuration = max(timer.fireDate.timeIntervalSinceNow, 0)
            }
            closeTimer?.invalidate()
            closeTimer = nil
        } else {
            scheduleAutoClose(after: remainingDuration > 0 ? remainingDuration : displayDuration)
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
            y: frame.maxY - window.frame.height - margin
        )
        window.setFrameOrigin(origin)
        window.orderFrontRegardless()
    }

    override func close() {
        closeTimer?.invalidate()
        closeTimer = nil
        let shouldNotify = !didNotifyClosed
        didNotifyClosed = true
        super.close()
        if shouldNotify {
            onClosed?()
        }
    }
}

private final class PopupView: NSView {
    var onClose: (() -> Void)?
    var onPinChanged: ((Bool) -> Void)?
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    var onFavoriteChanged: ((Bool) -> Void)?
    var onDelete: (() -> Void)?

    private let text: String
    private var isPinned = false
    private var isFavorite: Bool
    private var interaction: Interaction = .none
    private let scrollView = NSScrollView()
    private let textView = NSTextView()
    private let visualEffectView = NSVisualEffectView()
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "MottoPing")
    private let previousButton = NSButton(title: "", target: nil, action: nil)
    private let nextButton = NSButton(title: "", target: nil, action: nil)
    private let favoriteButton = NSButton(title: "", target: nil, action: nil)
    private let deleteButton = NSButton(title: "", target: nil, action: nil)
    private let pinButton = NSButton(title: "", target: nil, action: nil)
    private let closeButton = NSButton(title: "", target: nil, action: nil)
    private let defaultContentWidth: CGFloat = 320
    private let horizontalPadding: CGFloat = 18
    private let topPadding: CGFloat = 14
    private let bottomPadding: CGFloat = 16
    private let headerHeight: CGFloat = 24
    private let fontSize: CGFloat = 15
    private let minTextAreaHeight: CGFloat = 84
    private let edgeThreshold: CGFloat = 10
    private static let minWindowWidth: CGFloat = 260
    private static let maxWindowWidth: CGFloat = 640

    private enum Interaction {
        case none
        case move(startMouse: NSPoint, startOrigin: NSPoint)
        case resize(edges: ResizeEdges, startFrame: NSRect, startMouse: NSPoint)
    }

    private struct ResizeEdges: OptionSet {
        let rawValue: Int

        static let left = ResizeEdges(rawValue: 1 << 0)
        static let right = ResizeEdges(rawValue: 1 << 1)
        static let top = ResizeEdges(rawValue: 1 << 2)
        static let bottom = ResizeEdges(rawValue: 1 << 3)
    }

    init(text: String, isFavorite: Bool) {
        self.text = text
        self.isFavorite = isFavorite
        super.init(frame: .zero)
        wantsLayer = true

        visualEffectView.material = .popover
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.state = .active
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = 14
        visualEffectView.layer?.masksToBounds = true
        visualEffectView.translatesAutoresizingMaskIntoConstraints = false

        iconView.image = NSImage(systemSymbolName: "quote.bubble.fill", accessibilityDescription: "MottoPing")
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        iconView.contentTintColor = .secondaryLabelColor
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        configureTextView()
        configureScrollView()

        previousButton.image = NSImage(systemSymbolName: "chevron.left.circle.fill", accessibilityDescription: "上一条")
        previousButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        previousButton.imagePosition = .imageOnly
        previousButton.bezelStyle = .inline
        previousButton.isBordered = false
        previousButton.contentTintColor = .secondaryLabelColor
        previousButton.target = self
        previousButton.action = #selector(previousTapped)
        previousButton.toolTip = "上一条格言（Page Up）"
        previousButton.translatesAutoresizingMaskIntoConstraints = false

        nextButton.image = NSImage(systemSymbolName: "chevron.right.circle.fill", accessibilityDescription: "下一条")
        nextButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        nextButton.imagePosition = .imageOnly
        nextButton.bezelStyle = .inline
        nextButton.isBordered = false
        nextButton.contentTintColor = .secondaryLabelColor
        nextButton.target = self
        nextButton.action = #selector(nextTapped)
        nextButton.toolTip = "下一条格言（Page Down）"
        nextButton.translatesAutoresizingMaskIntoConstraints = false

        configureFavoriteButton()

        deleteButton.image = NSImage(systemSymbolName: "trash", accessibilityDescription: "删除")
        deleteButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        deleteButton.imagePosition = .imageOnly
        deleteButton.bezelStyle = .inline
        deleteButton.isBordered = false
        deleteButton.contentTintColor = .secondaryLabelColor
        deleteButton.target = self
        deleteButton.action = #selector(deleteTapped)
        deleteButton.toolTip = "从格言库删除这条格言"
        deleteButton.translatesAutoresizingMaskIntoConstraints = false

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

        pinButton.image = Self.rotatedPinImage(isPinned: false)
        pinButton.imagePosition = .imageOnly
        pinButton.bezelStyle = .inline
        pinButton.isBordered = false
        pinButton.contentTintColor = .secondaryLabelColor
        pinButton.target = self
        pinButton.action = #selector(pinTapped)
        pinButton.toolTip = "钉住，保持显示"
        pinButton.setAccessibilityLabel("钉住")
        pinButton.translatesAutoresizingMaskIntoConstraints = false

        addSubview(visualEffectView)
        addSubview(iconView)
        addSubview(titleLabel)
        addSubview(scrollView)
        addSubview(previousButton)
        addSubview(nextButton)
        addSubview(favoriteButton)
        addSubview(pinButton)
        addSubview(closeButton)
        addSubview(deleteButton)

        NSLayoutConstraint.activate([
            visualEffectView.topAnchor.constraint(equalTo: topAnchor),
            visualEffectView.leadingAnchor.constraint(equalTo: leadingAnchor),
            visualEffectView.trailingAnchor.constraint(equalTo: trailingAnchor),
            visualEffectView.bottomAnchor.constraint(equalTo: bottomAnchor),

            iconView.topAnchor.constraint(equalTo: topAnchor, constant: topPadding),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalPadding),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            titleLabel.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 7),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: previousButton.leadingAnchor, constant: -8),

            previousButton.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            previousButton.trailingAnchor.constraint(equalTo: nextButton.leadingAnchor),
            previousButton.widthAnchor.constraint(equalToConstant: 30),
            previousButton.heightAnchor.constraint(equalToConstant: 30),

            nextButton.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            nextButton.trailingAnchor.constraint(equalTo: favoriteButton.leadingAnchor),
            nextButton.widthAnchor.constraint(equalToConstant: 30),
            nextButton.heightAnchor.constraint(equalToConstant: 30),

            favoriteButton.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            favoriteButton.trailingAnchor.constraint(equalTo: deleteButton.leadingAnchor, constant: -2),
            favoriteButton.widthAnchor.constraint(equalToConstant: 30),
            favoriteButton.heightAnchor.constraint(equalToConstant: 30),

            pinButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            pinButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            pinButton.widthAnchor.constraint(equalToConstant: 30),
            pinButton.heightAnchor.constraint(equalToConstant: 30),

            deleteButton.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            deleteButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
            deleteButton.widthAnchor.constraint(equalToConstant: 30),
            deleteButton.heightAnchor.constraint(equalToConstant: 30),

            closeButton.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            closeButton.widthAnchor.constraint(equalToConstant: 30),
            closeButton.heightAnchor.constraint(equalToConstant: 30),

            scrollView.topAnchor.constraint(equalTo: topAnchor, constant: topPadding + headerHeight + 10),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalPadding),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontalPadding),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -bottomPadding)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateTextLayoutForCurrentWidth()
    }

    override func layout() {
        super.layout()
        updateTextLayoutForCurrentWidth()
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addEdgeCursorRects()
    }

    private func configureTextView() {
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.isRichText = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.textStorage?.setAttributedString(Self.attributedString(for: text, fontSize: fontSize))
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    }

    private func configureScrollView() {
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 28, right: 28)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
    }

    @objc private func closeTapped() {
        onClose?()
    }

    @objc private func nextTapped() {
        onNext?()
    }

    @objc private func previousTapped() {
        onPrevious?()
    }

    @objc private func deleteTapped() {
        onDelete?()
    }

    @objc private func pinTapped() {
        isPinned.toggle()
        pinButton.image = Self.rotatedPinImage(isPinned: isPinned)
        pinButton.contentTintColor = isPinned ? .controlAccentColor : .secondaryLabelColor
        pinButton.toolTip = isPinned ? "取消钉住，恢复自动关闭" : "钉住，保持显示"
        pinButton.setAccessibilityLabel(isPinned ? "取消钉住" : "钉住")
        onPinChanged?(isPinned)
    }

    private static func rotatedPinImage(isPinned: Bool) -> NSImage? {
        let description = isPinned ? "取消钉住" : "钉住"
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        guard let source = NSImage(
            systemSymbolName: isPinned ? "pin.fill" : "pin",
            accessibilityDescription: description
        )?.withSymbolConfiguration(configuration) else {
            return nil
        }

        let image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.translateBy(x: rect.midX, y: rect.midY)
            context.rotate(by: -CGFloat.pi / 4)
            source.draw(
                in: NSRect(x: -9, y: -9, width: 18, height: 18),
                from: .zero,
                operation: .sourceOver,
                fraction: 1
            )
            context.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func configureFavoriteButton() {
        favoriteButton.image = NSImage(
            systemSymbolName: isFavorite ? "star.fill" : "star",
            accessibilityDescription: isFavorite ? "取消收藏" : "收藏"
        )
        favoriteButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        favoriteButton.imagePosition = .imageOnly
        favoriteButton.bezelStyle = .inline
        favoriteButton.isBordered = false
        favoriteButton.contentTintColor = isFavorite ? .systemYellow : .secondaryLabelColor
        favoriteButton.target = self
        favoriteButton.action = #selector(favoriteTapped)
        favoriteButton.toolTip = isFavorite ? "取消收藏" : "收藏这条格言"
        favoriteButton.translatesAutoresizingMaskIntoConstraints = false
    }

    @objc private func favoriteTapped() {
        isFavorite.toggle()
        configureFavoriteButton()
        onFavoriteChanged?(isFavorite)
    }

    override func mouseDown(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        let edges = resizeEdges(at: location)
        if !edges.isEmpty, let window {
            interaction = .resize(edges: edges, startFrame: window.frame, startMouse: NSEvent.mouseLocation)
            return
        }
        if scrollView.frame.contains(location) {
            super.mouseDown(with: event)
            return
        }
        if let window {
            interaction = .move(startMouse: event.locationInWindow, startOrigin: window.frame.origin)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else {
            super.mouseDragged(with: event)
            return
        }

        switch interaction {
        case .none:
            super.mouseDragged(with: event)
        case let .move(startMouse, startOrigin):
            let currentLocation = event.locationInWindow
            let deltaX = currentLocation.x - startMouse.x
            let deltaY = currentLocation.y - startMouse.y
            window.setFrameOrigin(NSPoint(
                x: startOrigin.x + deltaX,
                y: startOrigin.y + deltaY
            ))
        case let .resize(edges, startFrame, startMouse):
            applyResize(edges: edges, startFrame: startFrame, startMouse: startMouse, currentMouse: NSEvent.mouseLocation)
            window.minSize = Self.minimumWindowSize()
            updateTextLayoutForCurrentWidth()
        }
    }

    override func mouseUp(with event: NSEvent) {
        interaction = .none
        super.mouseUp(with: event)
    }

    func preferredWindowSize(maxHeight: CGFloat) -> CGSize {
        let textWidth = defaultContentWidth - horizontalPadding * 2
        let fullTextHeight = ceil(Self.boundingRect(for: text, fontSize: fontSize, width: textWidth).height)
        let chromeHeight = Self.chromeHeight(topPadding: topPadding, headerHeight: headerHeight, bottomPadding: bottomPadding)
        let maxTextHeight = max(minTextAreaHeight, maxHeight - chromeHeight)
        let textAreaHeight = min(fullTextHeight, maxTextHeight)
        let windowHeight = chromeHeight + textAreaHeight
        return CGSize(width: defaultContentWidth, height: max(windowHeight, Self.minimumWindowSize().height))
    }

    static func minimumWindowSize() -> NSSize {
        let chromeHeight = chromeHeight(topPadding: 14, headerHeight: 24, bottomPadding: 16)
        return NSSize(width: minWindowWidth, height: chromeHeight + 84)
    }

    static func maximumWindowSize(for visibleFrame: NSRect) -> NSSize {
        NSSize(width: min(maxWindowWidth, visibleFrame.width - 40), height: visibleFrame.height - 40)
    }

    private static func chromeHeight(topPadding: CGFloat, headerHeight: CGFloat, bottomPadding: CGFloat) -> CGFloat {
        topPadding + headerHeight + 10 + bottomPadding
    }

    private func currentTextWidth() -> CGFloat {
        max(bounds.width - horizontalPadding * 2, 120)
    }

    private func updateTextLayoutForCurrentWidth() {
        updateTextViewDocumentSize(textWidth: currentTextWidth())
    }

    private func updateTextViewDocumentSize(textWidth: CGFloat) {
        guard let textContainer = textView.textContainer,
              let layoutManager = textView.layoutManager else { return }
        textContainer.containerSize = NSSize(width: textWidth, height: .greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: textContainer)
        let usedHeight = ceil(layoutManager.usedRect(for: textContainer).height)
        textView.setFrameSize(NSSize(width: textWidth, height: max(usedHeight, 1)))
    }

    private func resizeEdges(at point: NSPoint) -> ResizeEdges {
        guard bounds.width > 0, bounds.height > 0 else { return [] }
        var edges: ResizeEdges = []
        if point.x <= edgeThreshold {
            edges.insert(.left)
        }
        if point.x >= bounds.width - edgeThreshold {
            edges.insert(.right)
        }
        if point.y <= edgeThreshold {
            edges.insert(.bottom)
        }
        if point.y >= bounds.height - edgeThreshold {
            edges.insert(.top)
        }
        return edges
    }

    private func applyResize(edges: ResizeEdges, startFrame: NSRect, startMouse: NSPoint, currentMouse: NSPoint) {
        guard let window else { return }

        let dx = currentMouse.x - startMouse.x
        let dy = currentMouse.y - startMouse.y
        var frame = startFrame
        let minSize = Self.minimumWindowSize()
        let maxSize = window.maxSize

        if edges.contains(.right) {
            frame.size.width = min(max(frame.size.width + dx, minSize.width), maxSize.width)
        }
        if edges.contains(.left) {
            let newWidth = min(max(startFrame.width - dx, minSize.width), maxSize.width)
            frame.origin.x = startFrame.origin.x + (startFrame.width - newWidth)
            frame.size.width = newWidth
        }
        if edges.contains(.top) {
            frame.size.height = min(max(frame.size.height + dy, minSize.height), maxSize.height)
        }
        if edges.contains(.bottom) {
            let newHeight = min(max(startFrame.height - dy, minSize.height), maxSize.height)
            frame.origin.y = startFrame.origin.y + (startFrame.height - newHeight)
            frame.size.height = newHeight
        }

        window.setFrame(frame, display: true)
    }

    private func addEdgeCursorRects() {
        let thickness = edgeThreshold
        let size = bounds.size
        guard size.width > thickness * 2, size.height > thickness * 2 else { return }

        addCursorRect(NSRect(x: 0, y: size.height - thickness, width: size.width, height: thickness), cursor: .resizeUpDown)
        addCursorRect(NSRect(x: 0, y: 0, width: size.width, height: thickness), cursor: .resizeUpDown)
        addCursorRect(NSRect(x: 0, y: 0, width: thickness, height: size.height), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: size.width - thickness, y: 0, width: thickness, height: size.height), cursor: .resizeLeftRight)
    }

    private static func boundingRect(for text: String, fontSize: CGFloat, width: CGFloat) -> NSRect {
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
