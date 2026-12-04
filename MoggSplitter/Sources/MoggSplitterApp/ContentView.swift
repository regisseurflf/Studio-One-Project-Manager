import MoggKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var model = SplitViewModel()
    @State private var isTargeted = false
    @State private var showImporter = false

    private static let moggType = UTType(filenameExtension: "mogg") ?? .data

    var body: some View {
        VStack(spacing: 16) {
            dropZone
            if !model.items.isEmpty { fileList }
            optionsPanel
            footer
        }
        .padding(20)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [Self.moggType], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.add(urls) }
        }
    }

    // MARK: Zone de dépôt

    private var dropZone: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform.badge.plus").font(.system(size: 34))
            Text("Glissez un ou plusieurs fichiers .mogg ici").font(.headline)
            Button("Choisir des fichiers…") { showImporter = true }
                .disabled(model.isRunning)
        }
        .frame(maxWidth: .infinity, minHeight: model.items.isEmpty ? 190 : 110)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8]))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.5))
                .background(RoundedRectangle(cornerRadius: 12).fill(isTargeted ? Color.accentColor.opacity(0.08) : .clear))
        )
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            guard !model.isRunning else { return false }
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { model.add([url]) } }
                }
            }
            return true
        }
    }

    // MARK: Liste

    private var fileList: some View {
        List {
            ForEach(model.items) { item in row(item) }
        }
        .listStyle(.inset)
        .frame(minHeight: 120)
    }

    private func row(_ item: SplitViewModel.Item) -> some View {
        HStack(spacing: 10) {
            statusIcon(item.state)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                statusDetail(item.state)
            }
            Spacer()
            if case .running(let p) = item.state {
                ProgressView(value: p).frame(width: 110)
            }
            if case .done(let r) = item.state {
                Button("Afficher") { model.reveal(r) }.buttonStyle(.link)
            }
            if !model.isRunning {
                Button { model.remove(item.id) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Retirer de la liste")
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private func statusIcon(_ state: SplitViewModel.State) -> some View {
        switch state {
        case .waiting: Image(systemName: "clock").foregroundStyle(.secondary)
        case .running: Image(systemName: "gearshape.2").foregroundStyle(Color.accentColor)
        case .done(let r):
            if r.truncated { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            else { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }

    @ViewBuilder private func statusDetail(_ state: SplitViewModel.State) -> some View {
        switch state {
        case .waiting:
            Text("En attente").font(.caption).foregroundStyle(.secondary)
        case .running(let p):
            Text("Décodage… \(Int(p * 100)) %").font(.caption).foregroundStyle(.secondary)
        case .done(let r):
            let tracks = "\(r.files.count) fichier\(r.files.count > 1 ? "s" : "") WAV · \(r.sourceChannels) canaux · \(Self.format(r.duration))"
            Text(r.truncated ? tracks + " · ⚠︎ flux tronqué, résultat partiel" : tracks)
                .font(.caption).foregroundStyle(r.truncated ? .orange : .secondary)
        case .failed(let message):
            Text(message).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Options

    private var optionsPanel: some View {
        Form {
            Picker("Séparation", selection: $model.layout) {
                Text("Mono (un WAV par canal)").tag(ChannelLayout.mono)
                Text("Paires stéréo (1+2, 3+4…)").tag(ChannelLayout.stereoPairs)
            }
            .pickerStyle(.segmented)

            Picker("Profondeur", selection: $model.bitDepth) {
                Text("16 bits").tag(BitDepth.sixteen)
                Text("24 bits").tag(BitDepth.twentyFour)
            }
            .pickerStyle(.segmented)

            LabeledContent("Dossier de sortie") {
                HStack {
                    Text(model.outputDirectory.path).lineLimit(1).truncationMode(.head)
                        .foregroundStyle(.secondary).help(model.outputDirectory.path)
                    Button("Choisir…") { model.chooseOutputDirectory() }
                }
            }
        }
        .disabled(model.isRunning)
    }

    // MARK: Pied : progression + actions

    private var footer: some View {
        VStack(spacing: 10) {
            if model.isRunning || model.overallProgress > 0 {
                ProgressView(value: model.overallProgress)
            }
            HStack {
                Text("Chaque fichier crée un dossier « nom » contenant piste_01.wav, piste_02.wav…")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if model.items.contains(where: { if case .done = $0.state { return true }; return false }) && !model.isRunning {
                    Button("Vider les terminés") { model.clearFinished() }
                }
                if model.isRunning {
                    Button("Annuler", role: .cancel) { model.cancel() }
                } else {
                    Button("Extraire") { model.start() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!model.hasPending)
                }
            }
        }
    }

    static func format(_ seconds: Double) -> String {
        let m = Int(seconds) / 60
        return String(format: "%d:%04.1f", m, seconds - Double(m * 60))
    }
}
