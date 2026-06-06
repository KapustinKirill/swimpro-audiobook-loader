import AppKit
import SwiftUI

private let supportedAudioExtensions: Set<String> = [
    "mp3", "m4a", "m4b", "aac", "wav", "flac"
]

private enum SortMode: String, CaseIterable, Identifiable {
    case naturalPath = "Папка + имя"
    case naturalName = "Имя файла"
    case created = "Дата создания"
    case modified = "Дата изменения"

    var id: String { rawValue }
}

private struct AudioTrack: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let relativePath: String
    let size: Int64
    let created: Date
    let modified: Date

    var displayName: String { relativePath }
}

private struct CopyPlanItem: Identifiable {
    let id = UUID()
    let source: URL
    let destinationName: String
    let relativePath: String
    let size: Int64
}

private enum LoaderError: LocalizedError {
    case missingSource
    case missingDestination
    case sameSourceAndDestination
    case noTracks
    case destinationCreateFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingSource:
            return "Выберите папку с аудиокнигой."
        case .missingDestination:
            return "Выберите папку на плеере."
        case .sameSourceAndDestination:
            return "Папка источника и папка назначения не должны совпадать."
        case .noTracks:
            return "В выбранной папке нет поддерживаемых аудиофайлов."
        case .destinationCreateFailed(let path):
            return "Не удалось создать папку назначения: \(path)"
        }
    }
}

@MainActor
private final class AppModel: ObservableObject {
    @Published var sourceFolder: URL?
    @Published var destinationFolder: URL?
    @Published var targetSubfolder = "Audiobooks"
    @Published var sortMode: SortMode = .naturalPath
    @Published var recursive = true
    @Published var renameWithOrder = true
    @Published var overwriteExisting = false
    @Published var tracks: [AudioTrack] = []
    @Published var plan: [CopyPlanItem] = []
    @Published var isWorking = false
    @Published var progress = 0.0
    @Published var status = "Выберите папку с книгой и папку на плеере."
    @Published var logLines: [String] = []

    func chooseSource() {
        if let folder = chooseFolder(title: "Папка с аудиокнигой") {
            sourceFolder = folder
            scan()
        }
    }

    func chooseDestination() {
        if let folder = chooseFolder(title: "Папка на Shokz SwimPro") {
            destinationFolder = folder
            rebuildPlan()
        }
    }

    func scan() {
        guard let sourceFolder else {
            status = LoaderError.missingSource.localizedDescription
            return
        }

        do {
            let found = try scanAudioFiles(in: sourceFolder, recursive: recursive)
            tracks = sortTracks(found, mode: sortMode)
            rebuildPlan()
            status = tracks.isEmpty
                ? LoaderError.noTracks.localizedDescription
                : "Найдено файлов: \(tracks.count). Проверьте порядок и нажмите «Загрузить»."
        } catch {
            status = error.localizedDescription
        }
    }

    func rebuildPlan() {
        plan = makeCopyPlan(from: tracks, renameWithOrder: renameWithOrder)
    }

    func copyToPlayer() {
        guard !isWorking else { return }

        do {
            guard let sourceFolder else { throw LoaderError.missingSource }
            guard let destinationFolder else { throw LoaderError.missingDestination }
            guard !tracks.isEmpty else { throw LoaderError.noTracks }
            if sourceFolder.standardizedFileURL == destinationFolder.standardizedFileURL {
                throw LoaderError.sameSourceAndDestination
            }

            let subfolder = targetSubfolder.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalDestination = subfolder.isEmpty
                ? destinationFolder
                : destinationFolder.appendingPathComponent(sanitizePathComponent(subfolder), isDirectory: true)
            let items = plan
            let shouldOverwrite = overwriteExisting

            isWorking = true
            progress = 0
            logLines = []
            status = "Копирование..."

            Task.detached(priority: .userInitiated) {
                do {
                    try FileManager.default.createDirectory(at: finalDestination, withIntermediateDirectories: true)
                } catch {
                    await self.finishWithError(LoaderError.destinationCreateFailed(finalDestination.path))
                    return
                }

                for (index, item) in items.enumerated() {
                    let destination = finalDestination.appendingPathComponent(item.destinationName)
                    do {
                        if FileManager.default.fileExists(atPath: destination.path) {
                            if shouldOverwrite {
                                try FileManager.default.removeItem(at: destination)
                            } else {
                                throw CocoaError(.fileWriteFileExists)
                            }
                        }
                        try FileManager.default.copyItem(at: item.source, to: destination)
                        try? FileManager.default.setAttributes([
                            .modificationDate: Date(timeIntervalSince1970: TimeInterval(index + 1))
                        ], ofItemAtPath: destination.path)
                        await self.noteCopied(index: index, total: items.count, name: item.destinationName)
                    } catch {
                        await self.finishWithError("Ошибка на файле \(item.relativePath): \(error.localizedDescription)")
                        return
                    }
                }

                await self.finishSuccessfully(destination: finalDestination.path, count: items.count)
            }
        } catch {
            status = error.localizedDescription
        }
    }

    private func chooseFolder(title: String) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func finishWithError(_ error: Error) {
        finishWithError(error.localizedDescription)
    }

    private func finishWithError(_ message: String) {
        isWorking = false
        status = message
        logLines.append("Остановлено: \(message)")
    }

    private func noteCopied(index: Int, total: Int, name: String) {
        progress = Double(index + 1) / Double(max(total, 1))
        status = "Скопировано \(index + 1) из \(total): \(name)"
        logLines.append(status)
    }

    private func finishSuccessfully(destination: String, count: Int) {
        isWorking = false
        progress = 1
        status = "Готово: \(count) файлов загружено в \(destination)"
        logLines.append(status)
    }
}

private struct ContentView: View {
    @StateObject private var model = AppModel()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            controls
            Divider()
            preview
            Divider()
            footer
        }
        .frame(minWidth: 820, minHeight: 620)
        .onChange(of: model.sortMode) { _ in
            model.scan()
        }
        .onChange(of: model.recursive) { _ in
            model.scan()
        }
        .onChange(of: model.renameWithOrder) { _ in
            model.rebuildPlan()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SwimPro Audiobook Loader")
                .font(.title2.weight(.semibold))
            Text("Копирует аудиофайлы на плеер строго в выбранном порядке.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Button("Папка с книгой", action: model.chooseSource)
                pathLabel(model.sourceFolder)
            }

            HStack(spacing: 10) {
                Button("Папка на плеере", action: model.chooseDestination)
                pathLabel(model.destinationFolder)
            }

            HStack(spacing: 16) {
                Picker("Сортировка", selection: $model.sortMode) {
                    ForEach(SortMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 440)

                Toggle("Вложенные папки", isOn: $model.recursive)
                Toggle("Переименовать по порядку", isOn: $model.renameWithOrder)
            }

            HStack(spacing: 12) {
                Text("Папка назначения")
                TextField("Audiobooks", text: $model.targetSubfolder)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
                Toggle("Заменять совпадающие файлы", isOn: $model.overwriteExisting)
                Spacer()
                Button("Обновить список", action: model.scan)
            }
        }
        .padding(18)
    }

    private var preview: some View {
        Table(model.plan) {
            TableColumn("#") { item in
                if let index = model.plan.firstIndex(where: { $0.id == item.id }) {
                    Text("\(index + 1)")
                        .foregroundStyle(.secondary)
                }
            }
            .width(44)

            TableColumn("Источник") { item in
                Text(item.relativePath)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            TableColumn("Будет записан как") { item in
                Text(item.destinationName)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .width(min: 240, ideal: 300)

            TableColumn("Размер") { item in
                Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                    .foregroundStyle(.secondary)
            }
            .width(100)
        }
        .overlay {
            if model.plan.isEmpty {
                Text("Список файлов появится после выбора папки.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ProgressView(value: model.progress)
                    .frame(maxWidth: 360)
                Text(model.status)
                    .lineLimit(2)
                    .foregroundStyle(model.isWorking ? .primary : .secondary)
                Spacer()
                Button("Загрузить") {
                    model.copyToPlayer()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.isWorking || model.plan.isEmpty || model.destinationFolder == nil)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(model.logLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(height: 82)
        }
        .padding(18)
    }

    private func pathLabel(_ url: URL?) -> some View {
        Text(url?.path ?? "Не выбрано")
            .lineLimit(1)
            .truncationMode(.middle)
            .foregroundStyle(url == nil ? .secondary : .primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

private func scanAudioFiles(in root: URL, recursive: Bool) throws -> [AudioTrack] {
    let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey]
    let options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]
    let urls: [URL]

    if recursive {
        urls = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: options
        )?.compactMap { $0 as? URL } ?? []
    } else {
        urls = try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: options
        )
    }

    return try urls.compactMap { url in
        guard supportedAudioExtensions.contains(url.pathExtension.lowercased()) else { return nil }
        let values = try url.resourceValues(forKeys: keys)
        guard values.isRegularFile == true else { return nil }
        return AudioTrack(
            url: url,
            relativePath: relativePath(from: root, to: url),
            size: Int64(values.fileSize ?? 0),
            created: values.creationDate ?? .distantPast,
            modified: values.contentModificationDate ?? .distantPast
        )
    }
}

private func sortTracks(_ tracks: [AudioTrack], mode: SortMode) -> [AudioTrack] {
    tracks.sorted { left, right in
        switch mode {
        case .naturalPath:
            return localizedNaturalCompare(left.relativePath, right.relativePath)
        case .naturalName:
            let nameOrder = left.url.lastPathComponent.localizedStandardCompare(right.url.lastPathComponent)
            if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
            return localizedNaturalCompare(left.relativePath, right.relativePath)
        case .created:
            if left.created != right.created { return left.created < right.created }
            return localizedNaturalCompare(left.relativePath, right.relativePath)
        case .modified:
            if left.modified != right.modified { return left.modified < right.modified }
            return localizedNaturalCompare(left.relativePath, right.relativePath)
        }
    }
}

private func makeCopyPlan(from tracks: [AudioTrack], renameWithOrder: Bool) -> [CopyPlanItem] {
    let width = max(3, String(tracks.count).count)
    return tracks.enumerated().map { index, track in
        let destinationName: String
        if renameWithOrder {
            let prefix = String(format: "%0\(width)d", index + 1)
            let base = sanitizeFileName(track.url.deletingPathExtension().lastPathComponent)
            let ext = track.url.pathExtension.lowercased()
            destinationName = "\(prefix) - \(base).\(ext)"
        } else {
            destinationName = uniqueFlatName(for: track, index: index)
        }
        return CopyPlanItem(
            source: track.url,
            destinationName: destinationName,
            relativePath: track.relativePath,
            size: track.size
        )
    }
}

private func uniqueFlatName(for track: AudioTrack, index: Int) -> String {
    let folder = URL(fileURLWithPath: track.relativePath).deletingLastPathComponent().path
    let base = track.url.deletingPathExtension().lastPathComponent
    let ext = track.url.pathExtension
    if folder == "." || folder == "/" || folder.isEmpty {
        return sanitizeFileName(track.url.lastPathComponent)
    }
    let folderToken = sanitizeFileName(folder.replacingOccurrences(of: "/", with: " - "))
    return sanitizeFileName("\(folderToken) - \(base).\(ext)")
}

private func relativePath(from root: URL, to file: URL) -> String {
    let rootPath = root.standardizedFileURL.path
    let filePath = file.standardizedFileURL.path
    guard filePath.hasPrefix(rootPath) else { return file.lastPathComponent }
    let start = filePath.index(filePath.startIndex, offsetBy: rootPath.count)
    return String(filePath[start...]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
}

private func sanitizePathComponent(_ value: String) -> String {
    sanitizeFileName(value).trimmingCharacters(in: .whitespacesAndNewlines)
}

private func sanitizeFileName(_ value: String) -> String {
    let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
    let cleaned = value.unicodeScalars.map { scalar in
        forbidden.contains(scalar) ? "_" : Character(scalar)
    }
    return String(cleaned).trimmingCharacters(in: .whitespacesAndNewlines)
}

private func localizedNaturalCompare(_ left: String, _ right: String) -> Bool {
    left.localizedStandardCompare(right) == .orderedAscending
}

@main
private struct SwimProUploaderApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowStyle(.titleBar)
    }
}
