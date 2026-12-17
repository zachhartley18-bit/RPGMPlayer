import SwiftUI
import UniformTypeIdentifiers
import ZIPFoundation

struct Game: Identifiable {
    let name: String
    let root: URL          // folder containing index.html
    var id: String { name }
}

struct Problem: Identifiable {
    let name: String
    let reason: String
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
    @Published var problems: [Problem] = []
    @Published var busy = false

    init() {
        for dir in [Self.gamesDir, Self.addonsDir] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        refresh()
    }

    func refresh() {
        let fm = FileManager.default
        let items = ((try? fm.contentsOfDirectory(atPath: Self.gamesDir.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }.sorted()
        var found: [Game] = []
        var bad: [Problem] = []

        if let root = Self.gameRoot(in: Self.gamesDir, depth: 0) {
            // The game's files were pasted straight into Games.
            found.append(Game(name: "Games", root: root))
        } else {
            for name in items {
                let url = Self.gamesDir.appendingPathComponent(name)
                if url.pathExtension.lowercased() == "zip" {
                    bad.append(Problem(name: name, reason: "Zip file. Tap to unzip."))
                } else if let root = Self.gameRoot(in: url, depth: 4) {
                    found.append(Game(name: name, root: root))
                } else {
                    bad.append(Problem(name: name, reason: Self.reason(for: url)))
                }
            }
        }
        games = found
        problems = bad
        addons = ((try? fm.contentsOfDirectory(atPath: Self.addonsDir.path)) ?? [])
            .filter { $0.lowercased().hasSuffix(".js") }.sorted()
    }

    /// Shallowest folder that holds both index.html and js/.
    static func gameRoot(in folder: URL, depth: Int) -> URL? {
        var level = [folder]
        for _ in 0...depth {
            var next: [URL] = []
            for dir in level {
                let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
                let lower = Set(names.map { $0.lowercased() })
                if lower.contains("index.html") && lower.contains("js") { return dir }
                next += names.filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
                    .map { dir.appendingPathComponent($0) }
                    .filter { $0.hasDirectoryPath || (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            }
            level = next
        }
        return nil
    }

    static func reason(for url: URL) -> String {
        let files = (FileManager.default.enumerator(atPath: url.path)?.allObjects as? [String] ?? [])
            .map { $0.lowercased() }
        if files.contains(where: { $0.contains(".rgss") || $0.hasSuffix(".rvdata2") || $0.hasSuffix(".rxdata") }) {
            return "XP/VX/VX Ace game. Not supported."
        }
        if files.contains(where: { $0.hasSuffix("rpg_rt.exe") }) { return "RPG Maker 2000/2003 game. Not supported." }
        if files.contains(where: { $0.hasSuffix(".exe") }) {
            return "No index.html. The game files may be packed inside the .exe."
        }
        return "No index.html with a js folder found (\(files.count) items inside)."
    }

    /// Folders and zips are games, .js files are add-ons.
    func importItem(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        let ext = url.pathExtension.lowercased()
        let name = url.lastPathComponent
        let dest: URL
        if ext == "js" {
            dest = Self.addonsDir.appendingPathComponent(name)
        } else if ext == "zip" {
            dest = Self.gamesDir.appendingPathComponent(url.deletingPathExtension().lastPathComponent)
        } else {
            dest = Self.gamesDir.appendingPathComponent(name)
        }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            var failure: String?
            if fm.fileExists(atPath: dest.path) {
                failure = "\(dest.lastPathComponent) already exists. Delete it in the Files app first."
            } else {
                do {
                    if ext == "zip" {
                        try fm.unzipItem(at: url, to: dest)
                    } else {
                        try fm.copyItem(at: url, to: dest)
                    }
                } catch {
                    try? fm.removeItem(at: dest)
                    failure = error.localizedDescription
                }
            }
            if scoped { url.stopAccessingSecurityScopedResource() }
            DispatchQueue.main.async {
                self.busy = false
                self.error = failure
                self.refresh()
            }
        }
    }
}

struct LibraryView: View {
    @StateObject private var library = Library()
    @State private var importing = false
    @State private var types: [UTType] = [.zip]
    @Environment(\.scenePhase) private var phase
    @State private var playing: Game?

    var body: some View {
        NavigationStack {
            List {
                Section("Games") {
                    ForEach(library.games) { game in
                        Button(game.name) { playing = game }
                    }
                }
                if !library.problems.isEmpty {
                    Section("Not recognized") {
                        ForEach(library.problems) { item in
                            Button {
                                if item.name.lowercased().hasSuffix(".zip") {
                                    library.importItem(Library.gamesDir.appendingPathComponent(item.name))
                                }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(item.name)
                                    Text(item.reason).font(.caption).foregroundColor(.secondary)
                                }
                            }
                        }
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
                Menu("Import") {
                    Button("Game zip") { types = [.zip]; importing = true }
                    Button("Game folder") { types = [.folder]; importing = true }
                    Button("Add-on (.js)") { types = [.javaScript]; importing = true }
                }
                Button("Refresh") { library.refresh() }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: types) { result in
                if case .success(let url) = result { library.importItem(url) }
            }
            .onChange(of: phase) { new in if new == .active { library.refresh() } }
            .refreshable { library.refresh() }
            .overlay { if library.busy { ProgressView("Importing…").padding().background(.regularMaterial) } }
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
