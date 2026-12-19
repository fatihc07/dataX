import SwiftUI
import AppKit

/// Ultra-fast virtualized AppKit NSTableView styled in Obsidian Dark + Neon Emerald.
public struct DataGridView: NSViewRepresentable {
    public let columns: [String]
    public let rows: [[CellValue]]
    public var sortColumn: String?
    public var sortAscending: Bool = true
    public var selectedRowIndex: Binding<Int?>?
    public var onColumnHeaderClick: ((String) -> Void)?
    public var onRowDoubleClick: ((Int) -> Void)?

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = DataXTheme.nsBgSurface

        let tableView = NSTableView()
        tableView.style = .plain
        tableView.backgroundColor = DataXTheme.nsBgSurface
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.allowsColumnReordering = true
        tableView.allowsColumnResizing = true
        tableView.allowsMultipleSelection = false
        tableView.allowsEmptySelection = true
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.gridStyleMask = [.solidVerticalGridLineMask, .solidHorizontalGridLineMask]
        tableView.gridColor = DataXTheme.nsBorder.withAlphaComponent(0.75)
        tableView.rowHeight = 29
        tableView.intercellSpacing = NSSize(width: 8, height: 0)
        tableView.headerView = NSTableHeaderView()
        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.target = context.coordinator
        tableView.doubleAction = #selector(Coordinator.handleDoubleClick(_:))

        let menu = NSMenu()
        let copyCell = NSMenuItem(title: "Hücreyi Kopyala", action: #selector(Coordinator.copyClickedCell(_:)), keyEquivalent: "")
        copyCell.target = context.coordinator
        let copyRow = NSMenuItem(title: "Satırı Kopyala (TSV)", action: #selector(Coordinator.copyClickedRow(_:)), keyEquivalent: "")
        copyRow.target = context.coordinator
        menu.addItem(copyCell)
        menu.addItem(copyRow)
        tableView.menu = menu

        scrollView.documentView = tableView
        context.coordinator.tableView = tableView
        context.coordinator.syncColumns(columns: columns, sortColumn: sortColumn, sortAscending: sortAscending)
        return scrollView
    }

    public func updateNSView(_ nsView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let tableView = coordinator.tableView else { return }

        let columnsChanged = coordinator.currentColumns != columns
        coordinator.rows = rows

        if columnsChanged {
            coordinator.syncColumns(columns: columns, sortColumn: sortColumn, sortAscending: sortAscending)
        } else {
            coordinator.updateSortIndicators(sortColumn: sortColumn, sortAscending: sortAscending)
        }

        tableView.reloadData()

        if let desired = selectedRowIndex?.wrappedValue, desired >= 0, desired < rows.count {
            if tableView.selectedRow != desired {
                tableView.selectRowIndexes(IndexSet(integer: desired), byExtendingSelection: false)
            }
        } else if selectedRowIndex?.wrappedValue == nil && tableView.selectedRow != -1 {
            tableView.deselectAll(nil)
        }
    }

    public final class ObsidianRowView: NSTableRowView {
        public var isOddRow: Bool = false

        public override func drawBackground(in dirtyRect: NSRect) {
            (isOddRow ? DataXTheme.nsBgAltRow : DataXTheme.nsBgSurface).setFill()
            dirtyRect.fill()
        }

        public override func drawSelection(in dirtyRect: NSRect) {
            if selectionHighlightStyle != .none {
                DataXTheme.nsEmerald.withAlphaComponent(0.16).setFill()
                dirtyRect.fill()
            }
        }
    }

    public final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var parent: DataGridView
        weak var tableView: NSTableView?
        var currentColumns: [String] = []
        var rows: [[CellValue]] = []

        private let monoFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        private let regularFont = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        private let nullFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)

        init(parent: DataGridView) {
            self.parent = parent
            self.rows = parent.rows
        }

        func syncColumns(columns: [String], sortColumn: String?, sortAscending: Bool) {
            guard let tableView else { return }
            for col in tableView.tableColumns.reversed() {
                tableView.removeTableColumn(col)
            }
            currentColumns = columns

            let rowNumCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("__rownum__"))
            rowNumCol.title = "#"
            rowNumCol.width = 48
            rowNumCol.minWidth = 36
            rowNumCol.maxWidth = 80
            rowNumCol.isEditable = false
            tableView.addTableColumn(rowNumCol)

            for (idx, name) in columns.enumerated() {
                let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("col_\(idx)"))
                col.title = name
                let estimatedWidth = max(115, min(260, CGFloat(name.count * 9 + 48)))
                col.width = estimatedWidth
                col.minWidth = 65
                col.maxWidth = 600
                col.isEditable = false
                tableView.addTableColumn(col)
            }
            updateSortIndicators(sortColumn: sortColumn, sortAscending: sortAscending)
        }

        func updateSortIndicators(sortColumn: String?, sortAscending: Bool) {
            guard let tableView else { return }
            for (idx, name) in currentColumns.enumerated() {
                let tableColIdx = idx + 1
                guard tableColIdx < tableView.tableColumns.count else { continue }
                let col = tableView.tableColumns[tableColIdx]
                if sortColumn == name {
                    col.title = "\(name) \(sortAscending ? "▲" : "▼")"
                } else {
                    col.title = name
                }
            }
        }

        public func numberOfRows(in tableView: NSTableView) -> Int {
            rows.count
        }

        public func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let rv = ObsidianRowView()
            rv.isOddRow = (row % 2 == 1)
            return rv
        }

        public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn, row < rows.count else { return nil }
            let id = tableColumn.identifier

            let cellId = NSUserInterfaceItemIdentifier("ObsidianDataCell")
            let cell: NSTableCellView
            if let reused = tableView.makeView(withIdentifier: cellId, owner: self) as? NSTableCellView {
                cell = reused
            } else {
                cell = NSTableCellView()
                cell.identifier = cellId
                let tf = NSTextField(labelWithString: "")
                tf.lineBreakMode = .byTruncatingTail
                tf.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(tf)
                cell.textField = tf
                NSLayoutConstraint.activate([
                    tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                    tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
                    tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            }

            guard let tf = cell.textField else { return cell }

            if id.rawValue == "__rownum__" {
                tf.stringValue = "\(row + 1)"
                tf.font = monoFont
                tf.textColor = DataXTheme.nsTextMuted
                tf.alignment = .right
                return cell
            }

            if id.rawValue.hasPrefix("col_"),
               let colIdx = Int(id.rawValue.dropFirst(4)),
               colIdx < rows[row].count {
                let value = rows[row][colIdx]
                if value.isNull {
                    tf.stringValue = "NULL"
                    tf.font = nullFont
                    tf.textColor = DataXTheme.nsTextMuted
                    tf.alignment = .left
                } else if value.isNumeric {
                    tf.stringValue = value.displayString
                    tf.font = monoFont
                    tf.textColor = DataXTheme.nsEmerald
                    tf.alignment = .right
                } else {
                    tf.stringValue = value.displayString
                    tf.font = regularFont
                    tf.textColor = DataXTheme.nsTextPrimary
                    tf.alignment = .left
                }
            }
            return cell
        }

        public func tableView(_ tableView: NSTableView, didClick tableColumn: NSTableColumn) {
            let raw = tableColumn.identifier.rawValue
            guard raw.hasPrefix("col_"),
                  let idx = Int(raw.dropFirst(4)),
                  idx < currentColumns.count else { return }
            parent.onColumnHeaderClick?(currentColumns[idx])
        }

        public func tableViewSelectionDidChange(_ notification: Notification) {
            guard let tableView else { return }
            let idx = tableView.selectedRow
            DispatchQueue.main.async {
                self.parent.selectedRowIndex?.wrappedValue = idx >= 0 ? idx : nil
            }
        }

        @objc func handleDoubleClick(_ sender: Any?) {
            guard let tableView else { return }
            let row = tableView.clickedRow
            guard row >= 0, row < rows.count else { return }
            parent.onRowDoubleClick?(row)
        }

        @objc func copyClickedCell(_ sender: Any?) {
            guard let tableView else { return }
            let r = tableView.clickedRow
            let c = tableView.clickedColumn - 1
            guard r >= 0, r < rows.count, c >= 0, c < rows[r].count else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(rows[r][c].displayString, forType: .string)
        }

        @objc func copyClickedRow(_ sender: Any?) {
            guard let tableView else { return }
            let r = tableView.clickedRow
            guard r >= 0, r < rows.count else { return }
            let line = rows[r].map { $0.displayString }.joined(separator: "\t")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(line, forType: .string)
        }
    }
}
