import AppKit
import SwiftUI
import MaskBarCore

/// Reuse a small set of native editors while scrolling, without rebuilding
/// the settings page or creating text fields for offscreen rules.
struct RuleTable: NSViewRepresentable {
    let model: OverlayController
    let rules: [AliasRule]
    let language: InterfaceLanguage

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let table = RuleList()
        table.headerView = nil
        table.rowHeight = 48
        table.intercellSpacing = .zero
        table.style = .plain
        table.selectionHighlightStyle = .none
        table.backgroundColor = .clear
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        let column = NSTableColumn(identifier: .init("rule"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        scroll.documentView = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = scroll.documentView as? NSTableView else { return }
        context.coordinator.apply(rules, language: language, to: table)
    }

    @MainActor final class Coordinator: NSObject, NSTableViewDelegate, NSTableViewDataSource {
        let model: OverlayController
        private var language: InterfaceLanguage?
        private var rules: [AliasRule] = []

        init(model: OverlayController) { self.model = model }

        func apply(_ current: [AliasRule], language: InterfaceLanguage, to table: NSTableView) {
            guard self.language != language || rules != current else { return }
            let added = current.count > rules.count && !rules.isEmpty
            let reload = self.language != language || current.count != rules.count
            let previous = rules
            self.language = language
            rules = current
            if reload {
                table.reloadData()
                if added { table.scrollRowToVisible(current.count - 1) }
            } else {
                let visible = table.rows(in: table.visibleRect)
                for row in visible.location..<NSMaxRange(visible) where rules.indices.contains(row) && previous[row] != rules[row] {
                    let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? RuleCell
                    cell?.configure(rules[row], model: model)
                }
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int { rules.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard rules.indices.contains(row) else { return nil }
            let cell = tableView.makeView(withIdentifier: RuleCell.key, owner: nil) as? RuleCell ?? RuleCell()
            cell.configure(rules[row], model: model)
            return cell
        }
    }
}

/// The list has no row selection UI. Give embedded controls the first click
/// instead of requiring a separate click to select their row.
@MainActor private final class RuleList: NSTableView {
    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
        if let control = responder as? NSControl, control.isEnabled, control.isDescendant(of: self) {
            return true
        }
        return super.validateProposedFirstResponder(responder, for: event)
    }
}

@MainActor private final class RuleAliasField: NSTextField {
    override func setAccessibilityValue(_ accessibilityValue: Any?) {
        guard isEnabled, let text = accessibilityValue as? String else { return }
        stringValue = text
        sendAction(action, to: target)
    }
}

@MainActor private final class RuleCell: NSTableCellView, NSTextFieldDelegate {
    static let key = NSUserInterfaceItemIdentifier("AliasEditor")
    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let identifierLabel = NSTextField(labelWithString: "")
    private let alias = RuleAliasField()
    private let mode = NSSegmentedControl(labels: ["", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let remove = NSButton()
    private let separator = NSBox()
    private var bundleID = ""
    private var iconTask: Task<Void, Never>?
    private weak var model: OverlayController?

    init() {
        super.init(frame: .zero)
        identifier = Self.key
        name.font = .systemFont(ofSize: 13, weight: .medium)
        name.lineBreakMode = .byTruncatingTail
        identifierLabel.font = .monospacedSystemFont(ofSize: 10.5, weight: .regular)
        identifierLabel.textColor = .secondaryLabelColor
        identifierLabel.lineBreakMode = .byTruncatingMiddle
        icon.imageScaling = .scaleProportionallyUpOrDown
        alias.bezelStyle = .roundedBezel
        alias.focusRingType = .exterior
        alias.usesSingleLineMode = true
        alias.cell?.isScrollable = true
        alias.delegate = self
        alias.target = self
        alias.action = #selector(commitAlias)
        mode.controlSize = .small
        mode.segmentStyle = .rounded
        mode.selectedSegmentBezelColor = NSColor(Palette.accent)
        mode.target = self
        mode.action = #selector(selectMaskMode)
        remove.isBordered = false
        remove.image = NSImage(systemSymbolName: "minus.circle", accessibilityDescription: nil)
        remove.contentTintColor = .secondaryLabelColor
        remove.target = self
        remove.action = #selector(deleteRule)
        separator.boxType = .separator
        for view in [icon, name, identifierLabel, alias, mode, remove, separator] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Programmatic view") }

    override func layout() {
        super.layout()
        let buttonX = bounds.width - 36
        let modeWidth = max(98, mode.fittingSize.width)
        let modeX = buttonX - 10 - modeWidth
        let aliasX = max(100, min(218, modeX - 128))
        icon.frame = NSRect(x: 14, y: 10, width: 28, height: 28)
        name.frame = NSRect(x: 52, y: 23, width: aliasX - 60, height: 18)
        identifierLabel.frame = NSRect(x: 52, y: 8, width: aliasX - 60, height: 15)
        alias.frame = NSRect(x: aliasX, y: 12, width: max(0, modeX - aliasX - 12), height: 24)
        mode.frame = NSRect(x: modeX, y: 12, width: modeWidth, height: 24)
        remove.frame = NSRect(x: buttonX, y: 12, width: 24, height: 24)
        separator.frame = NSRect(x: 52, y: 0, width: bounds.width - 52, height: 1)
    }

    func configure(_ rule: AliasRule, model: OverlayController) {
        self.model = model
        let localization = AppLocalization.shared
        if bundleID != rule.id {
            bundleID = rule.id
            iconTask?.cancel()
            icon.image = RuleIcons.cached(rule.id)
            if icon.image == nil {
                icon.image = RuleIcons.fallback
                iconTask = Task { [weak self] in
                    let image = await RuleIcons.resolve(rule.id)
                    guard !Task.isCancelled, self?.bundleID == rule.id else { return }
                    self?.icon.image = image
                }
            }
        }
        name.stringValue = rule.applicationName
        name.toolTip = rule.applicationName
        identifierLabel.stringValue = rule.id
        identifierLabel.toolTip = rule.id
        if alias.stringValue != rule.alias { alias.stringValue = rule.alias }
        alias.placeholderString = localization.text(rule.isExcluded ? .excludedPlaceholder : .ruleAliasPlaceholder)
        alias.isEnabled = !rule.isExcluded
        alias.textColor = rule.isExcluded ? .disabledControlTextColor : .labelColor
        alias.setAccessibilityLabel(rule.applicationName)
        mode.setLabel(localization.text(.ruleActive), forSegment: 0)
        mode.setLabel(localization.text(.ruleExcluded), forSegment: 1)
        mode.selectedSegment = rule.isExcluded ? 1 : 0
        remove.toolTip = localization.text(.deleteRule)
        remove.setAccessibilityLabel(localization.text(.deleteRule) + " · " + rule.applicationName)
        needsLayout = true
    }

    func controlTextDidChange(_ obj: Notification) {
        commitAlias()
    }

    @objc private func commitAlias() {
        guard let model, let index = model.settings.ruleIndex(bundleID),
              model.settings.rules[index].alias != alias.stringValue else { return }
        model.settings.editRule(bundleID, alias: alias.stringValue)
    }

    @objc private func selectMaskMode() {
        model?.settings.editRule(bundleID, excluded: mode.selectedSegment == 1)
    }

    @objc private func deleteRule() {
        let id = bundleID
        model?.settings.rules.removeAll { $0.id == id }
    }
}
