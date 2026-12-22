import AppKit
import SwiftUI

@main
struct TrasferimentoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Trasferimento file Android", id: "principale") {
            MainView(model: AppDelegate.model).frame(minWidth: 720, minHeight: 440)
        }
        .defaultSize(width: 980, height: 620)
        .commands { Menus(model: AppDelegate.model) }
    }
}

struct Menus: Commands {
    @ObservedObject var model: PhoneModel
    private var ready: Bool { model.state == .ready }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Nuova cartella…") { model.creatingFolder = true }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(!model.canEdit)
            Divider()
            Button("Copia sul Mac…") { model.chooseAndDownload(model.selectedItems) }.keyboardShortcut("s").disabled(!ready || model.selection.isEmpty)
            Button("Copia sul telefono…") { model.chooseAndUpload() }.keyboardShortcut("o").disabled(!model.canEdit)
            Divider()
            Button("Rinomina…") { model.renaming = model.selectedItems.first }.disabled(!model.canEdit || model.selection.count != 1)
            Button("Elimina dal telefono…") { model.deleting = model.selectedItems }.disabled(!model.canEdit || model.selection.isEmpty)
        }
        CommandGroup(before: .sidebar) {
            Button("Come icone") { model.viewMode = .icons }.keyboardShortcut("1")
            Button("Come elenco") { model.viewMode = .list }.keyboardShortcut("2")
            Divider()
            Toggle("Mostra file nascosti", isOn: $model.showHidden).keyboardShortcut(".", modifiers: [.command, .shift])
            Button("Aggiorna") { model.reload() }.keyboardShortcut("r").disabled(!ready)
            Divider()
        }
        CommandMenu("Vai") {
            Button("Indietro") { model.goBack() }.keyboardShortcut("[").disabled(!model.canGoBack)
            Button("Avanti") { model.goForward() }.keyboardShortcut("]").disabled(!model.canGoForward)
            Button("Cartella superiore") { model.goUp() }.disabled(model.location?.path.isEmpty ?? true)
        }
        CommandGroup(replacing: .help) {}
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let model = PhoneModel()

    func applicationDidFinishLaunching(_ n: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        #if DEMO
        Demo.start(Self.model)
        #else
        Self.model.start()
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { !Self.model.transfers.isActive }

    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        guard Self.model.transfers.isActive else { return .terminateNow }
        let q = NSAlert()
        q.messageText = "C'è una copia in corso"
        q.informativeText = "Se esci adesso la copia si interrompe. I file già copiati restano al loro posto."
        q.addButton(withTitle: "Continua a copiare")
        q.addButton(withTitle: "Esci")
        return q.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ n: Notification) { Self.model.shutdown() }
}
