import SwiftUI

struct MainView: View {
    @ObservedObject var model: PhoneModel
    @ObservedObject var transfers: TransferCenter
    @State private var text = ""

    init(model: PhoneModel) { self.model = model; transfers = model.transfers }

    private var ready: Bool { model.state == .ready }

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model).navigationSplitViewColumnWidth(min: 180, ideal: 215, max: 320)
        } detail: {
            VStack(spacing: 0) {
                if ready { browser } else { StatusView(model: model).frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity) }
                if !transfers.jobs.isEmpty { TransfersPanel(center: transfers).padding(.bottom, ready ? 0 : 10) }
                if ready { BottomBar(model: model) }
            }
            .background(WindowGlass().ignoresSafeArea())
            .toolbarBackground(.hidden, for: .windowToolbar)
            .navigationTitle(ready ? model.placeName : "Trasferimento file Android")
            .navigationSubtitle(ready && model.location?.path.isEmpty == false ? model.phoneName : "")
            .toolbar { toolbar }
        }
        .alert(item: $model.notice) { Alert(title: Text($0.title), message: Text($0.text), dismissButton: .default(Text("OK"))) }
        .alert("Nuova cartella", isPresented: $model.creatingFolder) {
            TextField("Nome", text: $text)
            Button("Crea") { model.createFolder(text) }
            Button("Annulla", role: .cancel) {}
        } message: { Text("Verrà creata in “\(model.placeName)” sul telefono.") }
        .onChange(of: model.creatingFolder) { _, on in if on { text = "Nuova cartella" } }
        .alert("Rinomina", isPresented: presence($model.renaming), presenting: model.renaming) { item in
            TextField("Nome", text: $text)
            Button("Rinomina") { model.rename(item, to: text) }
            Button("Annulla", role: .cancel) {}
        } message: { Text("Nuovo nome per “\($0.name)”.") }
        .onChange(of: model.renaming) { _, i in if let i { text = i.name } }
        .alert(deleteTitle, isPresented: Binding(get: { !model.deleting.isEmpty }, set: { if !$0 { model.deleting = [] } }),
               presenting: model.deleting) { list in
            Button("Elimina", role: .destructive) { model.delete(list) }
            Button("Annulla", role: .cancel) {}
        } message: { list in
            Text((list.contains(where: \.isFolder) ? "Verrà eliminato anche tutto il contenuto delle cartelle. " : "")
                 + "L'eliminazione avviene subito e non si può annullare.")
        }
        .sheet(item: $transfers.question) { ConflictView(question: $0).interactiveDismissDisabled() }
    }

    private func presence<T>(_ b: Binding<T?>) -> Binding<Bool> {
        Binding(get: { b.wrappedValue != nil }, set: { if !$0 { b.wrappedValue = nil } })
    }
    private var deleteTitle: String {
        model.deleting.count == 1 ? "Eliminare “\(model.deleting[0].name)” dal telefono?" : "Eliminare \(model.deleting.count) elementi dal telefono?"
    }

    private var browser: some View {
        ZStack {
            if model.viewMode == .list { FileTable(model: model) } else { FileIcons(model: model) }
            if model.visibleItems.isEmpty {
                if model.isLoading {
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(transfers.isActive ? "Il telefono sta copiando: l'elenco arriva appena possibile." : "Leggo la cartella…")
                            .foregroundStyle(.secondary)
                    }
                } else if !model.filter.isEmpty {
                    ContentUnavailableView.search(text: model.filter).allowsHitTesting(false)
                } else {
                    ContentUnavailableView("Cartella vuota", systemImage: "folder", description: Text("Trascina qui dei file dal Mac per copiarli sul telefono."))
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .searchable(text: $model.filter, prompt: "Filtra questa cartella")
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { model.goBack() } label: { Label("Indietro", systemImage: "chevron.left") }
                .disabled(!ready || !model.canGoBack).help("Indietro")
            Button { model.goForward() } label: { Label("Avanti", systemImage: "chevron.right") }
                .disabled(!ready || !model.canGoForward).help("Avanti")
        }
        if ready {
            ToolbarItem {
                Picker("Vista", selection: $model.viewMode) {
                    Label("Icone", systemImage: "square.grid.2x2").tag(ViewMode.icons)
                    Label("Elenco", systemImage: "list.bullet").tag(ViewMode.list)
                }
                .pickerStyle(.segmented).help("Mostra come icone o elenco")
            }
            ToolbarItemGroup {
                Button { model.chooseAndDownload(model.selectedItems) } label: { Label("Copia sul Mac", systemImage: "arrow.down.to.line") }
                    .disabled(model.selection.isEmpty).help("Copia sul Mac gli elementi selezionati")
                Button { model.chooseAndUpload() } label: { Label("Copia sul telefono", systemImage: "arrow.up.to.line") }
                    .disabled(!model.canEdit).help("Copia file dal Mac in questa cartella del telefono")
            }
            ToolbarItemGroup {
                Button { model.creatingFolder = true } label: { Label("Nuova cartella", systemImage: "folder.badge.plus") }
                    .disabled(!model.canEdit).help("Crea una cartella sul telefono")
                Button { model.deleting = model.selectedItems } label: { Label("Elimina", systemImage: "trash") }
                    .disabled(model.selection.isEmpty || !model.canEdit).help("Elimina dal telefono")
            }
        }
    }
}

struct Sidebar: View {
    @ObservedObject var model: PhoneModel

    private enum Pick: Hashable { case storage(UInt32), folder(UInt32) }
    private var pick: Binding<Pick?> {
        Binding(get: {
            guard let l = model.location else { return nil }
            if l.path.count == 1, let s = model.shortcuts.first(where: { $0.item.handle == l.path[0].handle }) { return .folder(s.id) }
            return l.path.isEmpty ? .storage(l.storage) : nil
        }, set: { p in
            switch p {
            case .storage(let id): model.open(Location(storage: id, path: []))
            case .folder(let h):
                if let i = model.shortcuts.first(where: { $0.id == h })?.item {
                    model.open(Location(storage: i.storage, path: [Place(name: i.name, handle: i.handle)]))
                }
            case nil: break
            }
        })
    }

    var body: some View {
        if model.state == .ready { places } else { waiting }
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Telefono").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Label(model.phoneName.isEmpty ? "Nessun telefono" : model.phoneName,
                  systemImage: model.phoneName.isEmpty ? "cable.connector" : "smartphone")
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16).padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var places: some View {
        List(selection: pick) {
            Section(model.phoneName) {
                ForEach(model.storages) { s in
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.title)
                            ProgressView(value: s.capacity > 0 ? 1 - Double(min(s.free, s.capacity)) / Double(s.capacity) : 0)
                                .controlSize(.small).tint(.secondary)
                            Text("\(Format.size(s.free)) liberi").font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: s.isRemovable ? "sdcard" : "internaldrive") }
                    .padding(.vertical, 3)
                    .tag(Pick.storage(s.id))
                }
            }
            if !model.shortcuts.isEmpty {
                Section("Cartelle") {
                    ForEach(model.shortcuts) { s in Label(s.title, systemImage: s.icon).tag(Pick.folder(s.id)) }
                }
            }
        }
        .listStyle(.sidebar)
    }
}

struct StatusView: View {
    @ObservedObject var model: PhoneModel

    var body: some View {
        switch model.state {
        case .none:
            Guide(icon: "cable.connector", title: "Collega il telefono",
                  text: "Usa un cavo USB adatto ai dati: alcuni cavi servono solo per la ricarica.",
                  steps: ["Collega il telefono Android al Mac.", "Sblocca lo schermo del telefono.",
                          "Se compare una richiesta, scegli “Trasferimento file”."])
        case .needsMode:
            Guide(icon: "smartphone", title: "\(model.phoneName) è collegato, ma sta solo caricando", text: "Devi permettere l'accesso ai file dal telefono.",
                  steps: ["Sblocca lo schermo del telefono.", "Abbassa la tendina delle notifiche e tocca quella sulla ricarica USB.",
                          "Scegli “Trasferimento file” (o “File / Android Auto”)."])
        case .locked:
            Guide(icon: "lock", title: "\(model.phoneName) non mostra ancora i file",
                  text: "Appena dai il permesso, i file compaiono qui da soli.",
                  steps: ["Sblocca lo schermo del telefono.", "Se il telefono chiede di consentire l'accesso ai dati, tocca “Consenti”.",
                          "Altrimenti apri la notifica USB e scegli “Trasferimento file”."])
        case .connecting:
            VStack(spacing: 12) {
                ProgressView()
                Text("Mi collego a \(model.phoneName.isEmpty ? "telefono" : model.phoneName)…").foregroundStyle(.secondary)
            }
        case .busy(let owner):
            let who = PhoneModel.friendlyOwner(owner)
            let known = owner.isEmpty || owner.contains("Android File Transfer") || owner.contains("ptpcamera")
            ContentUnavailableView {
                Label("Il telefono è usato da un altro programma", systemImage: "lock.trianglebadge.exclamationmark")
            } description: {
                Text(known ? "Lo sta usando \(who). Può usarlo un programma alla volta." : "Lo sta usando \(who). Chiudilo e riprova.")
            } actions: {
                Button(known ? "Libera il telefono" : "Riprova") { model.freePhone(owner: owner) }.glassProminentButton()
            }
        case .failed(let why):
            ContentUnavailableView {
                Label("Non riesco a collegarmi", systemImage: "exclamationmark.triangle")
            } description: {
                Text(why + "\nProva a sbloccare il telefono, oppure a staccare e riattaccare il cavo.")
            } actions: { Button("Riprova") { model.tryAgain() }.glassProminentButton() }
        case .ready: EmptyView()
        }
    }
}

struct Guide: View {
    var icon: String, title: String, text: String, steps: [String]
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 46, weight: .light)).foregroundStyle(.secondary)
            Text(title).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(steps.enumerated()), id: \.offset) { n, s in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(n + 1)").font(.callout.weight(.semibold)).monospacedDigit().foregroundStyle(.tint).frame(width: 14)
                        Text(s)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 400, alignment: .leading)
            .glassCard()
        }
        .frame(maxWidth: 440).padding(24)
    }
}

struct BottomBar: View {
    @ObservedObject var model: PhoneModel

    private var summary: String {
        let list = model.visibleItems, sel = model.selectedItems
        if !sel.isEmpty {
            let bytes = sel.reduce(UInt64(0)) { $0 + $1.size }
            return (sel.count == 1 ? "1 selezionato" : "\(sel.count) selezionati") + " di \(list.count)" + (bytes > 0 && !sel.contains(where: \.isFolder) ? ", \(Format.size(bytes))" : "")
        }
        return list.count == 1 ? "1 elemento" : "\(list.count) elementi"
    }

    var body: some View {
        HStack(spacing: 4) {
            if let l = model.location, let s = model.currentStorage {
                crumb(s.title, s.isRemovable ? "sdcard" : "internaldrive", last: l.path.isEmpty) { model.open(Location(storage: l.storage, path: [])) }
                ForEach(Array(l.path.enumerated()), id: \.offset) { n, p in
                    Image(systemName: "chevron.compact.right").foregroundStyle(.tertiary)
                    crumb(p.name, "folder", last: n == l.path.count - 1) {
                        model.open(Location(storage: l.storage, path: Array(l.path.prefix(n + 1))))
                    }
                }
            }
            Spacer(minLength: 12)
            if model.isLoading { ProgressView().controlSize(.mini) }
            Text(summary).foregroundStyle(.secondary).monospacedDigit().layoutPriority(1).lineLimit(1)
        }
        .font(.callout).padding(.horizontal, 14).frame(height: 30)
        .glass(in: Capsule())
        .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 10)
    }

    private func crumb(_ name: String, _ icon: String, last: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Label(name, systemImage: icon).labelStyle(.titleAndIcon).lineLimit(1).truncationMode(.middle) }
            .buttonStyle(.plain).foregroundStyle(last ? .primary : .secondary)
    }
}

struct TransfersPanel: View {
    @ObservedObject var center: TransferCenter
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(center.jobs) { j in
                        if j.id != center.jobs.first?.id { Divider().padding(.leading, 48) }
                        TransferRow(job: j, center: center)
                    }
                }
            }
            .frame(maxHeight: center.jobs.count > 2 ? 170 : nil)
            .fixedSize(horizontal: false, vertical: center.jobs.count <= 2)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .glass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 10).padding(.top, 6)
    }
}

struct TransferRow: View {
    @ObservedObject var job: TransferJob
    var center: TransferCenter
    @State private var showFailures = false

    private var icon: (String, Color) {
        switch job.state {
        case .done: return job.failures.isEmpty ? ("checkmark.circle.fill", .green) : ("exclamationmark.circle.fill", .orange)
        case .failed: return ("xmark.octagon.fill", .red)
        case .cancelled: return ("minus.circle.fill", .secondary)
        default: return (job.direction == .toMac ? "arrow.down.circle" : "arrow.up.circle", .accentColor)
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon.0).font(.title2).foregroundStyle(icon.1).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(job.title).lineLimit(1).truncationMode(.middle)
                if job.state == .running {
                    if let f = job.fraction { ProgressView(value: f) } else { ProgressView().progressViewStyle(.linear) }
                }
                Text(job.detail).font(.callout).foregroundStyle(.secondary).monospacedDigit().lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !job.failures.isEmpty {
                Button("Dettagli") { showFailures = true }.glassButton()
                    .popover(isPresented: $showFailures) {
                        List(job.failures) { f in
                            VStack(alignment: .leading) { Text(f.name); Text(f.reason).font(.callout).foregroundStyle(.secondary) }
                        }.frame(width: 340, height: 200)
                    }
            }
            if !job.isActive, !job.results.isEmpty {
                Button("Mostra nel Finder") { NSWorkspace.shared.activateFileViewerSelecting(job.results) }.glassButton()
            }
            Button { job.isActive ? center.cancel(job) : center.dismiss(job) } label: { Image(systemName: "xmark.circle.fill").font(.title3) }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help(job.isActive ? "Annulla la copia" : "Togli dall'elenco")
                .accessibilityLabel(job.isActive ? "Annulla la copia" : "Togli dall'elenco")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}

struct ConflictView: View {
    var question: TransferCenter.Question
    @State private var all = false

    var body: some View {
        let c = question.conflict
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: c.isFolder ? "folder.badge.questionmark" : "doc.badge.ellipsis").font(.system(size: 32)).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 6) {
                    Text("“\(c.name)” esiste già \(c.onPhone ? "sul telefono" : "sul Mac")").font(.headline)
                    Text(c.isFolder ? "Puoi unire le due cartelle, tenerle entrambe o saltare questa."
                         : c.canReplace ? "Se lo sostituisci, il file che c'è già andrà perso."
                         : "Uno è un file e l'altro una cartella: puoi tenerli entrambi o saltare questo.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Toggle(c.isFolder ? "Fai lo stesso con le altre cartelle" : "Fai lo stesso con gli altri file", isOn: $all)
            HStack {
                Button("Annulla copia", role: .cancel) { question.answer(nil, false) }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Salta") { question.answer(.skip, all) }
                if c.canReplace { Button(c.isFolder ? "Unisci" : "Sostituisci") { question.answer(.replace, all) } }
                Button("Mantieni entrambi") { question.answer(.keepBoth, all) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 480)
    }
}
