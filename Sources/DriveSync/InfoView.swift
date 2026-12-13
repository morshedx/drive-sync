import AppKit

/// The status rows at the top of a menu: a bold title, an optional progress bar, and a small detail line.
final class InfoView: NSView {
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let progress = NSProgressIndicator()
    private let stack = NSStackView()

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Tokens.Size.info, height: Tokens.Size.alertFieldHeight))
        autoresizingMask = [.width]

        title.font = Tokens.Font.menuBold
        detail.font = Tokens.Font.small
        detail.textColor = Tokens.Color.menuTextSecondary
        detail.preferredMaxLayoutWidth = Tokens.Size.info - Tokens.Space.s6 - Tokens.Space.s5
        progress.style = .bar
        progress.isIndeterminate = false
        progress.controlSize = .small

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Tokens.Space.s1
        stack.edgeInsets = NSEdgeInsets(top: Tokens.Space.s1, left: Tokens.Space.s6, bottom: Tokens.Space.s2, right: Tokens.Space.s5)
        stack.translatesAutoresizingMaskIntoConstraints = false
        [title, progress, detail].forEach(stack.addArrangedSubview)
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            progress.widthAnchor.constraint(equalTo: detail.widthAnchor),
            detail.widthAnchor.constraint(equalToConstant: detail.preferredMaxLayoutWidth),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func set(title text: String, detail info: String?, progress value: (done: Int, total: Int)? = nil, danger: Bool = false) {
        title.stringValue = text
        title.textColor = danger ? Tokens.Color.danger : Tokens.Color.menuTextSecondary
        detail.stringValue = info ?? ""
        detail.isHidden = info == nil
        if let value {
            progress.maxValue = Double(max(value.total, 1))
            progress.doubleValue = Double(value.done)
            progress.isHidden = false
        } else {
            progress.isHidden = true
        }
        setFrameSize(NSSize(width: frame.width, height: stack.fittingSize.height))
    }
}
