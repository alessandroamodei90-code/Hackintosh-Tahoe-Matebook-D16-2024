import AppKit
import SwiftUI

/// Comportamento comune a elenco e icone: trascinamento, tastiera, menu contestuale.
class BrowserController: NSObject, NSFilePromiseProviderDelegate {
    let model: PhoneModel
    var rows: [RemoteItem] = []
    var syncing = false
    private var batch: DragBatch?
    private let promises: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 1; return q }()

    init(_ model: PhoneModel) { self.model = model }

    // Verso Finder: i file si promettono e si copiano solo quando Finder ha scelto dove metterli.
    func promise(_ item: RemoteItem) -> NSPasteboardWriting {
        let p = NSFilePromiseProvider(fileType: Format.type(item).identifier, delegate: self)
        p.userInfo = item
        return p
    }
    func dragBegan(_ items: [RemoteItem]) {
        batch = items.isEmpty ? nil : DragBatch(expected: items.count, firstName: items[0].name)
    }
    func filePromiseProvider(_ p: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        Names.forMac((p.userInfo as? RemoteItem)?.name ?? "")
    }
    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue { promises }
    func filePromiseProvider(_ p: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping (Error?) -> Void) {
        guard let item = p.userInfo as? RemoteItem else { completionHandler(PhoneError.cancelled); return }
        DispatchQueue.main.async {
            guard let s = self.model.session else { completionHandler(PhoneError.disconnected); return }
            let entry = DragBatch.Entry(item: item, url: url, done: completionHandler)
            let first = self.batch?.add(entry)
            if let batch = self.batch, let first {
                if first { self.model.transfers.dragged(s, batch) }
            } else {
                let late = DragBatch(expected: 1, firstName: item.name)
                _ = late.add(entry)
                self.model.transfers.dragged(s, late)
            }
        }
    }

    // Da Finder
    func urls(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    func accepts(_ info: NSDraggingInfo) -> Bool { model.canEdit && !urls(info).isEmpty }

    func activate(_ item: RemoteItem) { item.isFolder ? model.open(item) : model.chooseAndDownload([item]) }

    func handleKey(_ e: NSEvent) -> Bool {
        let cmd = e.modifierFlags.contains(.command)
        let sel = model.selectedItems
        switch e.keyCode {
        case 36, 76: if sel.count == 1, model.canEdit { model.renaming = sel[0] }; return true     // Invio
        case 51, 117: if cmd, !sel.isEmpty, model.canEdit { model.deleting = sel; return true }; return false
        case 125: if cmd { if sel.count == 1 { activate(sel[0]) }; return true }; return false       // ⌘↓
        case 126: if cmd { model.goUp(); return true }; return false                                 // ⌘↑
        default: return false
        }
    }

    func menu(for clicked: RemoteItem?) -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        func add(_ title: String, _ icon: String, _ enabled: Bool = true, _ run: @escaping () -> Void) {
            let i = ActionItem(title, run)
            i.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            i.isEnabled = enabled
            m.addItem(i)
        }
        let model = model
        if let clicked {
            let sel = model.selection.contains(clicked.handle) ? model.selectedItems : [clicked]
            if sel.count == 1, clicked.isFolder { add("Apri", "folder") { model.open(clicked) } }
            add("Copia sul Mac…", "arrow.down.to.line") { model.chooseAndDownload(sel) }
            m.addItem(.separator())
            if sel.count == 1 { add("Rinomina…", "pencil", model.canEdit) { model.renaming = clicked } }
            add("Elimina dal telefono…", "trash", model.canEdit) { model.deleting = sel }
        } else {
            add("Nuova cartella…", "folder.badge.plus", model.canEdit) { model.creatingFolder = true }
            add("Copia qui dal Mac…", "arrow.up.to.line", model.canEdit) { model.chooseAndUpload() }
            m.addItem(.separator())
            add("Aggiorna", "arrow.clockwise") { model.reload() }
        }
        return m
    }
}

final class ActionItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}

// MARK: Vista come elenco

struct FileTable: NSViewRepresentable {
    @ObservedObject var model: PhoneModel

    func makeCoordinator() -> Controller { Controller(model) }

    func makeNSView(context: Context) -> NSScrollView {
        let c = context.coordinator
        let t = Table()
        t.controller = c
        t.style = .inset
        t.backgroundColor = .clear          // si vede il vetro della finestra
        t.allowsMultipleSelection = true
        t.rowHeight = 24
        t.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        t.autosaveName = "elenco2"
        t.autosaveTableColumns = true
        for (id, title, width, min) in [("name", "Nome", 260.0, 160.0), ("date", "Data di modifica", 160, 110),
                                        ("size", "Dimensione", 90, 70), ("kind", "Tipo", 130, 80)] {
            let col = NSTableColumn(identifier: .init(id))
            col.title = title; col.width = width; col.minWidth = min
            col.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: id == "name" || id == "kind")
            if id == "size" { col.headerCell.alignment = .right }
            t.addTableColumn(col)
        }
        t.sortDescriptors = [NSSortDescriptor(key: model.sortKey.rawValue, ascending: model.ascending)]
        t.dataSource = c; t.delegate = c
        t.target = c; t.doubleAction = #selector(Controller.doubleClick(_:))
        t.registerForDraggedTypes([.fileURL])
        t.setDraggingSourceOperationMask(.copy, forLocal: false)
        t.setDraggingSourceOperationMask([], forLocal: true)
        let s = NSScrollView()
        s.documentView = t
        s.drawsBackground = false
        s.hasVerticalScroller = true; s.hasHorizontalScroller = true; s.autohidesScrollers = true
        return s
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        let c = context.coordinator, t = view.documentView as! NSTableView
        let new = model.visibleItems
        c.syncing = true
        if c.rows != new { c.rows = new; t.reloadData() }
        let want = IndexSet(new.indices.filter { model.selection.contains(new[$0].handle) })
        if t.selectedRowIndexes != want { t.selectRowIndexes(want, byExtendingSelection: false) }
        c.syncing = false
    }

    final class Table: NSTableView {
        weak var controller: Controller?
        override func keyDown(with e: NSEvent) { if controller?.handleKey(e) != true { super.keyDown(with: e) } }
        override func menu(for event: NSEvent) -> NSMenu? {
            let r = row(at: convert(event.locationInWindow, from: nil))
            return controller.map { $0.menu(for: $0.rows.indices.contains(r) ? $0.rows[r] : nil) }
        }
    }

    final class Controller: BrowserController, NSTableViewDataSource, NSTableViewDelegate {
        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ t: NSTableView, viewFor col: NSTableColumn?, row: Int) -> NSView? {
            guard let id = col?.identifier, rows.indices.contains(row) else { return nil }
            let item = rows[row]
            let cell = t.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? Self.makeCell(id)
            switch id.rawValue {
            case "name": cell.textField?.stringValue = item.name; cell.imageView?.image = Format.icon(item)
            case "date": cell.textField?.stringValue = Format.date(item.date)
            case "size": cell.textField?.stringValue = item.isFolder ? "--" : Format.size(item.size)
            default: cell.textField?.stringValue = Format.kind(item)
            }
            return cell
        }

        private static func makeCell(_ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
            let cell = NSTableCellView(); cell.identifier = id
            let text = NSTextField(labelWithString: "")
            text.translatesAutoresizingMaskIntoConstraints = false
            text.lineBreakMode = id.rawValue == "name" ? .byTruncatingMiddle : .byTruncatingTail
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            cell.addSubview(text); cell.textField = text
            var lead = cell.leadingAnchor, gap = 2.0
            if id.rawValue == "name" {
                let img = NSImageView(); img.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(img); cell.imageView = img
                NSLayoutConstraint.activate([img.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                                             img.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                                             img.widthAnchor.constraint(equalToConstant: 18), img.heightAnchor.constraint(equalToConstant: 18)])
                lead = img.trailingAnchor; gap = 6
            } else {
                text.textColor = .secondaryLabelColor
                if id.rawValue == "size" {
                    text.alignment = .right
                    text.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
                }
            }
            NSLayoutConstraint.activate([text.leadingAnchor.constraint(equalTo: lead, constant: gap),
                                         text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                                         text.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
            return cell
        }

        func tableViewSelectionDidChange(_ n: Notification) {
            guard !syncing, let t = n.object as? NSTableView else { return }
            model.selection = Set(t.selectedRowIndexes.compactMap { rows.indices.contains($0) ? rows[$0].handle : nil })
        }
        func tableView(_ t: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
            guard !syncing, let d = t.sortDescriptors.first, let k = d.key.flatMap(SortKey.init) else { return }
            model.sortKey = k; model.ascending = d.ascending
        }
        func tableView(_ t: NSTableView, typeSelectStringFor col: NSTableColumn?, row: Int) -> String? {
            col?.identifier.rawValue == "name" ? rows[row].name : nil
        }
        @objc func doubleClick(_ t: NSTableView) { if rows.indices.contains(t.clickedRow) { activate(rows[t.clickedRow]) } }

        func tableView(_ t: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? { promise(rows[row]) }
        func tableView(_ t: NSTableView, draggingSession s: NSDraggingSession, willBeginAt p: NSPoint, forRowIndexes r: IndexSet) {
            dragBegan(r.map { rows[$0] })
        }
        func tableView(_ t: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
            guard accepts(info) else { return [] }
            let onFolder = op == .on && rows.indices.contains(row) && rows[row].isFolder
            if !onFolder { t.setDropRow(-1, dropOperation: .on) }
            return .copy
        }
        func tableView(_ t: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
            model.upload(urls(info), to: rows.indices.contains(row) ? rows[row] : nil)
            return true
        }
    }
}

// MARK: Vista come icone

struct FileIcons: NSViewRepresentable {
    @ObservedObject var model: PhoneModel

    func makeCoordinator() -> Controller { Controller(model) }

    func makeNSView(context: Context) -> NSScrollView {
        let c = context.coordinator
        let v = Grid()
        v.controller = c
        let l = NSCollectionViewFlowLayout()
        l.itemSize = NSSize(width: 112, height: 116)
        l.sectionInset = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        l.minimumInteritemSpacing = 8; l.minimumLineSpacing = 8
        v.collectionViewLayout = l
        v.isSelectable = true; v.allowsMultipleSelection = true; v.allowsEmptySelection = true
        v.backgroundColors = [.clear]
        v.register(Tile.self, forItemWithIdentifier: Tile.id)
        v.dataSource = c; v.delegate = c
        v.registerForDraggedTypes([.fileURL])
        v.setDraggingSourceOperationMask(.copy, forLocal: false)
        v.setDraggingSourceOperationMask([], forLocal: true)
        let s = NSScrollView()
        s.documentView = v
        s.drawsBackground = false
        s.hasVerticalScroller = true; s.autohidesScrollers = true
        return s
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        let c = context.coordinator, v = view.documentView as! NSCollectionView
        let new = model.visibleItems
        c.syncing = true
        if c.rows != new { c.rows = new; v.reloadData() }
        let want = Set(new.indices.filter { model.selection.contains(new[$0].handle) }.map { IndexPath(item: $0, section: 0) })
        if v.selectionIndexPaths != want { v.selectionIndexPaths = want }
        c.syncing = false
    }

    final class Grid: NSCollectionView {
        weak var controller: Controller?
        override func keyDown(with e: NSEvent) { if controller?.handleKey(e) != true { super.keyDown(with: e) } }
        private func item(_ e: NSEvent) -> RemoteItem? {
            guard let c = controller, let i = indexPathForItem(at: convert(e.locationInWindow, from: nil))?.item,
                  c.rows.indices.contains(i) else { return nil }
            return c.rows[i]
        }
        override func menu(for event: NSEvent) -> NSMenu? { controller?.menu(for: item(event)) }
        override func mouseDown(with e: NSEvent) {
            if e.clickCount == 2, let i = item(e) { controller?.activate(i) } else { super.mouseDown(with: e) }
        }
    }

    final class Tile: NSCollectionViewItem {
        static let id = NSUserInterfaceItemIdentifier("tile")
        private let plate = NSBox(), pill = NSBox()
        private let icon = NSImageView(), label = NSTextField(wrappingLabelWithString: "")

        override func loadView() {
            view = NSView()
            for b in [plate, pill] { b.boxType = .custom; b.borderWidth = 0; b.cornerRadius = b === plate ? 8 : 5; b.titlePosition = .noTitle }
            label.alignment = .center; label.maximumNumberOfLines = 2
            label.font = .systemFont(ofSize: 12); label.isSelectable = false
            label.cell?.truncatesLastVisibleLine = true
            label.lineBreakMode = .byWordWrapping
            icon.imageScaling = .scaleProportionallyUpOrDown
            for v in [plate, pill, icon, label] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
            NSLayoutConstraint.activate([
                plate.topAnchor.constraint(equalTo: view.topAnchor), plate.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                plate.widthAnchor.constraint(equalToConstant: 76), plate.heightAnchor.constraint(equalToConstant: 76),
                icon.centerXAnchor.constraint(equalTo: plate.centerXAnchor), icon.centerYAnchor.constraint(equalTo: plate.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 64), icon.heightAnchor.constraint(equalToConstant: 64),
                label.topAnchor.constraint(equalTo: plate.bottomAnchor, constant: 4), label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                label.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -10),
                pill.leadingAnchor.constraint(equalTo: label.leadingAnchor, constant: -2), pill.trailingAnchor.constraint(equalTo: label.trailingAnchor, constant: 2),
                pill.topAnchor.constraint(equalTo: label.topAnchor, constant: -1), pill.bottomAnchor.constraint(equalTo: label.bottomAnchor, constant: 1),
            ])
        }
        func show(_ i: RemoteItem) { icon.image = Format.icon(i); label.stringValue = i.name; view.toolTip = i.name; paint() }
        override var isSelected: Bool { didSet { paint() } }
        override var highlightState: NSCollectionViewItem.HighlightState { didSet { paint() } }
        private func paint() {
            let on = isSelected || highlightState == .forSelection || highlightState == .asDropTarget
            plate.fillColor = on ? .unemphasizedSelectedContentBackgroundColor : .clear
            pill.fillColor = on ? .selectedContentBackgroundColor : .clear
            label.textColor = on ? .alternateSelectedControlTextColor : .labelColor
        }
    }

    final class Controller: BrowserController, NSCollectionViewDataSource, NSCollectionViewDelegate {
        func collectionView(_ v: NSCollectionView, numberOfItemsInSection s: Int) -> Int { rows.count }
        func collectionView(_ v: NSCollectionView, itemForRepresentedObjectAt p: IndexPath) -> NSCollectionViewItem {
            let t = v.makeItem(withIdentifier: Tile.id, for: p) as! Tile
            t.show(rows[p.item])
            return t
        }
        private func sync(_ v: NSCollectionView) {
            if !syncing { model.selection = Set(v.selectionIndexPaths.compactMap { rows.indices.contains($0.item) ? rows[$0.item].handle : nil }) }
        }
        func collectionView(_ v: NSCollectionView, didSelectItemsAt p: Set<IndexPath>) { sync(v) }
        func collectionView(_ v: NSCollectionView, didDeselectItemsAt p: Set<IndexPath>) { sync(v) }

        func collectionView(_ v: NSCollectionView, canDragItemsAt p: Set<IndexPath>, with e: NSEvent) -> Bool { true }
        func collectionView(_ v: NSCollectionView, pasteboardWriterForItemAt p: IndexPath) -> NSPasteboardWriting? { promise(rows[p.item]) }
        func collectionView(_ v: NSCollectionView, draggingSession s: NSDraggingSession, willBeginAt p: NSPoint, forItemsAt i: Set<IndexPath>) {
            dragBegan(i.sorted().map { rows[$0.item] })
        }
        func collectionView(_ v: NSCollectionView, validateDrop info: NSDraggingInfo, proposedIndexPath p: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
                            dropOperation op: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
            guard accepts(info) else { return [] }
            let i = p.pointee.item
            if op.pointee == .on, rows.indices.contains(i), rows[i].isFolder { return .copy }
            op.pointee = .before
            p.pointee = NSIndexPath(forItem: rows.count, inSection: 0)
            return .copy
        }
        func collectionView(_ v: NSCollectionView, acceptDrop info: NSDraggingInfo, indexPath p: IndexPath, dropOperation op: NSCollectionView.DropOperation) -> Bool {
            model.upload(urls(info), to: op == .on && rows.indices.contains(p.item) ? rows[p.item] : nil)
            return true
        }
    }
}
