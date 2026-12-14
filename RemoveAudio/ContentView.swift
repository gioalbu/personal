import AVFoundation
import SwiftUI

struct ContentView: View {
    @StateObject private var model = RemoveAudioModel()
    @State private var choosingSource = false
    @State private var choosingDestination = false

    private let gold = Color(red: 0.95, green: 0.66, blue: 0.0)
    private let background = Color(red: 0.08, green: 0.08, blue: 0.09)
    private let surface = Color(red: 0.15, green: 0.15, blue: 0.16)

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image("HeadcaseLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 74)
                    .padding(.top, 12)

                folderRow(
                    title: "Source folder",
                    folder: model.sourceFolder,
                    buttonTitle: "Browse...",
                    action: { choosingSource = true }
                )

                folderRow(
                    title: "Destination folder",
                    folder: model.destinationFolder,
                    buttonTitle: "Browse...",
                    action: { choosingDestination = true }
                )

                HStack(spacing: 14) {
                    Button {
                        model.startProcessing()
                    } label: {
                        Text("START")
                            .font(.headline.weight(.bold))
                            .frame(width: 120, height: 46)
                            .foregroundStyle(.black)
                            .background(gold, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .disabled(model.isProcessing || model.sourceFolder == nil || model.destinationFolder == nil)
                    .opacity(model.isProcessing || model.sourceFolder == nil || model.destinationFolder == nil ? 0.55 : 1)

                    if model.isProcessing {
                        ProgressView(value: model.progress)
                            .tint(gold)
                    } else {
                        Text(model.status)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.72))
                    }
                }

                if model.isProcessing {
                    Text("\(Int(model.progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Activity")
                        .font(.headline)
                        .foregroundStyle(.white)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 7) {
                            ForEach(Array(model.messages.enumerated()), id: \.offset) { _, message in
                                Text(message)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.white.opacity(0.8))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(surface, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(20)
            .background(background.ignoresSafeArea())
            .navigationTitle("Remove Audio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tint(gold)
        }
        .preferredColorScheme(.dark)
        .fileImporter(
            isPresented: $choosingSource,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            handleFolderResult(result, isSource: true)
        }
        .fileImporter(
            isPresented: $choosingDestination,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            handleFolderResult(result, isSource: false)
        }
        .alert(item: $model.alert) { alert in
            Alert(title: Text("Remove Audio"), message: Text(alert.message), dismissButton: .default(Text("OK")))
        }
    }

    @ViewBuilder
    private func folderRow(title: String, folder: URL?, buttonTitle: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
            HStack(spacing: 12) {
                Text(folder?.lastPathComponent ?? "No folder selected")
                    .font(.subheadline)
                    .foregroundStyle(folder == nil ? Color.white.opacity(0.48) : Color.white.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(buttonTitle, action: action)
                    .buttonStyle(.bordered)
                    .tint(gold)
            }
            .padding(12)
            .background(surface, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func handleFolderResult(_ result: Result<[URL], Error>, isSource: Bool) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            if isSource {
                model.sourceFolder = url
            } else {
                model.destinationFolder = url
            }
        case .failure(let error):
            model.alert = AppAlert(message: error.localizedDescription)
        }
    }
}

struct AppAlert: Identifiable {
    let id = UUID()
    let message: String
}

@MainActor
final class RemoveAudioModel: ObservableObject {
    @Published var sourceFolder: URL?
    @Published var destinationFolder: URL?
    @Published var isProcessing = false
    @Published var progress = 0.0
    @Published var status = "Choose folders to begin."
    @Published var messages: [String] = []
    @Published var alert: AppAlert?

    func startProcessing() {
        guard !isProcessing else { return }
        Task { await processVideos() }
    }

    private func processVideos() async {
        guard let sourceFolder, let destinationFolder else { return }
        isProcessing = true
        progress = 0
        messages.removeAll()
        status = "Scanning source folder..."
        defer { isProcessing = false }

        let hasSourceAccess = sourceFolder.startAccessingSecurityScopedResource()
        let hasDestinationAccess = destinationFolder.startAccessingSecurityScopedResource()
        defer {
            if hasSourceAccess { sourceFolder.stopAccessingSecurityScopedResource() }
            if hasDestinationAccess { destinationFolder.stopAccessingSecurityScopedResource() }
        }

        do {
            let sourcePath = sourceFolder.standardizedFileURL.path
            let destinationPath = destinationFolder.standardizedFileURL.path
            guard sourcePath != destinationPath else {
                throw RemoveAudioError.sameFolders
            }

            let videos = try findVideos(in: sourceFolder, excluding: destinationFolder)
            guard !videos.isEmpty else {
                status = "No MOV or MP4 videos found."
                append("No MOV or MP4 videos found in the selected source folder.")
                return
            }

            try FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: true, attributes: nil)
            var processed = 0
            var skipped = 0
            var failed = 0

            for (index, item) in videos.enumerated() {
                let outputURL = item.outputURL(in: destinationFolder)
                try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
                let relativeName = item.relativePath
                if FileManager.default.fileExists(atPath: outputURL.path) {
                    skipped += 1
                    append("Skipped (already exists): \(relativeName)")
                    progress = Double(index + 1) / Double(videos.count)
                    continue
                }

                status = "Processing: \(relativeName)"
                append(status)
                do {
                    try await VideoAudioRemover.exportWithoutAudio(from: item.sourceURL, to: outputURL) { value in
                        self.progress = (Double(index) + value) / Double(videos.count)
                    }
                    processed += 1
                    append("Complete: \(relativeName)")
                } catch {
                    failed += 1
                    try? FileManager.default.removeItem(at: outputURL)
                    append("Failed: \(relativeName) — \(error.localizedDescription)")
                }
                progress = Double(index + 1) / Double(videos.count)
            }

            status = "Complete: \(processed) processed, \(skipped) skipped, \(failed) failed."
            append(status)
        } catch {
            status = "Processing failed."
            alert = AppAlert(message: error.localizedDescription)
            append("ERROR: \(error.localizedDescription)")
        }
    }

    private func findVideos(in source: URL, excluding destination: URL) throws -> [VideoFile] {
        guard let enumerator = FileManager.default.enumerator(
            at: source,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            throw RemoveAudioError.cannotReadFolder(source.lastPathComponent)
        }

        let sourceComponents = source.standardizedFileURL.pathComponents
        let destinationPath = destination.standardizedFileURL.path
        let destinationPrefix = destinationPath.hasSuffix("/") ? destinationPath : destinationPath + "/"
        var results: [VideoFile] = []
        for case let fileURL as URL in enumerator {
            let standardized = fileURL.standardizedFileURL
            let path = standardized.path
            if path == destinationPath || path.hasPrefix(destinationPrefix) { continue }
            let values = try? standardized.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
            let ext = standardized.pathExtension.lowercased()
            guard ext == "mov" || ext == "mp4" else { continue }
            let components = standardized.pathComponents
            guard components.count > sourceComponents.count,
                  Array(components.prefix(sourceComponents.count)) == sourceComponents else { continue }
            let relativeParts = Array(components.dropFirst(sourceComponents.count))
            results.append(VideoFile(sourceURL: standardized, relativePath: relativeParts.joined(separator: "/"), relativeParts: relativeParts))
        }
        return results.sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
    }

    private func append(_ message: String) {
        messages.append(message)
        if messages.count > 500 { messages.removeFirst(messages.count - 500) }
    }
}

private struct VideoFile {
    let sourceURL: URL
    let relativePath: String
    let relativeParts: [String]

    func outputURL(in root: URL) -> URL {
        relativeParts.reduce(root) { partial, component in
            partial.appendingPathComponent(component)
        }
    }
}

private enum RemoveAudioError: LocalizedError {
    case sameFolders
    case cannotReadFolder(String)
    case noVideoTrack
    case unsupportedOutputType(String)
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .sameFolders:
            return "Choose different source and destination folders."
        case .cannotReadFolder(let name):
            return "Could not read the selected folder: \(name)"
        case .noVideoTrack:
            return "This file does not contain a video track."
        case .unsupportedOutputType(let type):
            return "The video cannot be exported as \(type)."
        case .exportFailed(let message):
            return message
        }
    }
}

private enum VideoAudioRemover {
    static func exportWithoutAudio(
        from sourceURL: URL,
        to outputURL: URL,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws {
        let asset = AVURLAsset(url: sourceURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard !videoTracks.isEmpty else { throw RemoveAudioError.noVideoTrack }
        let composition = AVMutableComposition()

        for sourceTrack in videoTracks {
            guard let destinationTrack = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) else {
                throw RemoveAudioError.exportFailed("Could not create an output video track.")
            }
            let trackTimeRange = try await sourceTrack.load(.timeRange)
            try destinationTrack.insertTimeRange(trackTimeRange, of: sourceTrack, at: .zero)
            destinationTrack.preferredTransform = try await sourceTrack.load(.preferredTransform)
        }

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw RemoveAudioError.exportFailed("Could not create a video export session.")
        }
        let fileType: AVFileType = outputURL.pathExtension.lowercased() == "mov" ? .mov : .mp4
        guard session.supportedFileTypes.contains(fileType) else {
            throw RemoveAudioError.unsupportedOutputType(fileType.rawValue)
        }
        session.outputURL = outputURL
        session.outputFileType = fileType
        session.shouldOptimizeForNetworkUse = true

        let exportTask = Task<Void, Error> {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                session.exportAsynchronously {
                    if session.status == .completed {
                        continuation.resume()
                    } else {
                        continuation.resume(throwing: session.error ?? RemoveAudioError.exportFailed("Video export failed."))
                    }
                }
            }
        }

        while session.status == .waiting || session.status == .exporting {
            await progress(Double(session.progress))
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        try await exportTask.value
        await progress(1)
    }
}


