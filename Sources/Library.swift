import SwiftUI
import UniformTypeIdentifiers

struct Game: Identifiable {
    let name: String
    let root: URL          // folder containing index.html
    var id: String { name }
}

final class Library: ObservableObject {
    static let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let gamesDir = docs.appendingPathComponent("Games", isDirectory: true)
    static let addonsDir = docs.appendingPathComponent("Addons", isDirectory: true)

    @Published var games: [Game] = []
    @Published var addons: [String] = []
    @Published var enabled = Set(UserDefaults.standard.stringArray(forKey: "addons") ?? []) {
        didSet { UserDefaults.standard.set(Array(enabled), forKey: "addons") }
    }
    @Published var error: String?

    init() {
        for dir in [Self.gamesDir, Self.addonsDir] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        refresh()
    }

    func refresh() {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(atPath: Self.gamesDir.path)) ?? []
        games = folders.sorted().compactMap { name in
            let base = Self.gamesDir.appendingPathComponent(name, isDirectory: true)
            for root in [base, base.appendingPathComponent("www", isDirectory: true)]
            where fm.fileExists(atPath: root.appendingPathComponent("index.html").path) {
                return Game(name: name, root: root)
            }
            return nil
        }
        addons = ((try? fm.contentsOfDirectory(atPath: Self.addonsDir.path)) ?? [])
            .filter { $0.hasSuffix(".js") }.sorted()
    }

    /// A folder is imported as a game, a .js file as an add-on.
    func importItem(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let dest = (isDir ? Self.gamesDir : Self.addonsDir).appendingPathComponent(url.lastPathComponent)
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                error = "\(url.lastPathComponent) already exists. Delete it in the Files app first."
                return
            }
            try FileManager.default.copyItem(at: url, to: dest)
        } catch {
            self.error = error.localizedDescription
        }
        refresh()
    }
}

struct LibraryView: View {
    @StateObject private var library = Library()
    @State private var importing = false
    @State private var playing: Game?

    var body: some View {
        NavigationStack {
            List {
                Section("Games") {
                    ForEach(library.games) { game in
                        Button(game.name) { playing = game }
                    }
                }
                Section("Add-ons") {
                    ForEach(library.addons, id: \.self) { file in
                        Toggle(file, isOn: Binding(
                            get: { library.enabled.contains(file) },
                            set: { on in
                                if on { library.enabled.insert(file) } else { library.enabled.remove(file) }
                            }))
                    }
                }
            }
            .navigationTitle("RPGM Player")
            .toolbar {
                Button("Import") { importing = true }
                Button("Refresh") { library.refresh() }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.folder, .javaScript]) { result in
                if case .success(let url) = result { library.importItem(url) }
            }
            .alert("Import failed", isPresented: Binding(
                get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(library.error ?? "") }
            .fullScreenCover(item: $playing) { game in
                PlayerView(game: game, addons: library.addons.filter { library.enabled.contains($0) })
            }
        }
    }
}
