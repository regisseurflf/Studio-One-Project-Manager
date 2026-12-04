import AppKit
import Foundation
import MoggKit

/// Drapeau d'annulation partagé avec le thread de travail.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}

@MainActor
final class SplitViewModel: ObservableObject {
    enum State {
        case waiting
        case running(Double)
        case done(SplitResult)
        case failed(String)
    }

    struct Item: Identifiable {
        let id = UUID()
        let url: URL
        var state: State = .waiting
    }

    private enum Key { static let layout = "layout", depth = "bitDepth", output = "outputDirectory" }

    @Published var items: [Item] = []
    @Published var layout: ChannelLayout { didSet { UserDefaults.standard.set(layout.rawValue, forKey: Key.layout) } }
    @Published var bitDepth: BitDepth { didSet { UserDefaults.standard.set(bitDepth.rawValue, forKey: Key.depth) } }
    @Published var outputDirectory: URL { didSet { UserDefaults.standard.set(outputDirectory.path, forKey: Key.output) } }
    @Published private(set) var isRunning = false
    @Published private(set) var overallProgress = 0.0

    private var cancelFlag = CancelFlag()

    init() {
        let d = UserDefaults.standard
        layout = d.string(forKey: Key.layout).flatMap(ChannelLayout.init(rawValue:)) ?? .mono
        bitDepth = BitDepth(rawValue: d.integer(forKey: Key.depth)) ?? .twentyFour
        outputDirectory = d.string(forKey: Key.output).map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0].appendingPathComponent("MoggSplitter", isDirectory: true)
    }

    var hasPending: Bool {
        items.contains { if case .waiting = $0.state { return true }; if case .failed = $0.state { return true }; return false }
    }

    // MARK: Liste

    func add(_ urls: [URL]) {
        for url in urls where url.pathExtension.lowercased() == "mogg" && !items.contains(where: { $0.url == url }) {
            items.append(Item(url: url))
        }
    }

    func remove(_ id: UUID) {
        guard !isRunning else { return }
        items.removeAll { $0.id == id }
    }

    func clearFinished() {
        guard !isRunning else { return }
        items.removeAll { if case .done = $0.state { return true }; return false }
    }

    func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choisir"
        panel.directoryURL = outputDirectory
        if panel.runModal() == .OK, let url = panel.url { outputDirectory = url }
    }

    func reveal(_ result: SplitResult) {
        NSWorkspace.shared.activateFileViewerSelecting([result.outputDirectory])
    }

    // MARK: Traitement

    func start() {
        guard !isRunning else { return }
        let ids = items.filter { if case .waiting = $0.state { return true }; if case .failed = $0.state { return true }; return false }.map(\.id)
        guard !ids.isEmpty else { return }

        let flag = CancelFlag()
        cancelFlag = flag
        isRunning = true
        overallProgress = 0
        for id in ids { setState(id, .waiting) }

        let options = SplitOptions(layout: layout, bitDepth: bitDepth)
        let output = outputDirectory
        let jobs = ids.compactMap { id in items.first { $0.id == id }.map { (id, $0.url) } }

        Task {
            for (index, job) in jobs.enumerated() {
                let (id, url) = job
                if flag.isSet { break }
                setState(id, .running(0))

                let result: Result<SplitResult, Error> = await Task.detached(priority: .userInitiated) {
                    Result {
                        try MoggSplitter.split(input: url, outputRoot: output, options: options,
                                               progress: { p in
                                                   Task { @MainActor in self.report(id: id, fileProgress: p, index: index, count: jobs.count) }
                                               },
                                               isCancelled: { flag.isSet })
                    }
                }.value

                switch result {
                case .success(let r): setState(id, .done(r))
                case .failure(let e as MoggError) where e == .cancelled: setState(id, .waiting)
                case .failure(let e): setState(id, .failed(e.localizedDescription))
                }
                overallProgress = Double(index + 1) / Double(jobs.count)
            }
            isRunning = false
        }
    }

    func cancel() { cancelFlag.set() }

    private func report(id: UUID, fileProgress: Double, index: Int, count: Int) {
        // Un callback tardif ne doit pas écraser l'état final d'un fichier déjà terminé.
        guard let i = items.firstIndex(where: { $0.id == id }), case .running = items[i].state else { return }
        items[i].state = .running(fileProgress)
        overallProgress = (Double(index) + fileProgress) / Double(count)
    }

    private func setState(_ id: UUID, _ state: State) {
        if let i = items.firstIndex(where: { $0.id == id }) { items[i].state = state }
    }
}
