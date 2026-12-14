// Copyright © 2026 Session Stickers contributors. GPL-3.0.

import UIKit
import UniformTypeIdentifiers

/// ZIPs take a separate local-only path. Do not use Session's message attachment builder here.
enum SharedExport {
    enum Routing: Error { case ordinaryFile, missingMedia }

    private static func isTranscript(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower == "_chat.txt" || (lower.hasPrefix("whatsapp chat") && lower.hasSuffix(".txt"))
    }

    private static func namedExport(_ provider: NSItemProvider) -> Bool {
        guard let name = provider.suggestedName else { return false }
        return (name as NSString).pathExtension.lowercased() == "zip" || isTranscript(name)
    }

    static func provider(in providers: [NSItemProvider]) -> NSItemProvider? {
        providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.zip.identifier) })
            ?? providers.first(where: namedExport)
            ?? providers.first { provider in
                let types = Set(provider.registeredTypeIdentifiers)
                return types == [UTType.data.identifier] ||
                    (types.contains(UTType.fileURL.identifier) &&
                     types.isSubset(of: [UTType.fileURL.identifier, UTType.url.identifier, UTType.data.identifier]))
            }
    }

    static func load(_ provider: NSItemProvider) async throws -> LocalMediaBatch {
        let zipType = provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .zip) == true }
        let generic = zipType == nil && !namedExport(provider)
        if isTranscript(provider.suggestedName ?? "") { throw Routing.missingMedia }
        let identifier = zipType ?? (provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
            ? UTType.fileURL.identifier : UTType.data.identifier)
        return try await withCheckedThrowingContinuation { continuation in
            let read: @Sendable (URL?, Error?) -> Void = { url, error in
                guard let url, error == nil, url.isFileURL else {
                    continuation.resume(throwing: LocalMediaImporter.ImportError.invalidArchive)
                    return
                }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                // Consume the provider representation before iOS removes it. Never stage a chat ZIP.
                continuation.resume(with: Result {
                    if isTranscript(url.lastPathComponent) { throw Routing.missingMedia }
                    if generic && url.pathExtension.lowercased() != "zip" {
                        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                        guard values.isRegularFile == true, values.isSymbolicLink != true else {
                            throw LocalMediaImporter.ImportError.invalidArchive
                        }
                        let handle = try FileHandle(forReadingFrom: url)
                        defer { try? handle.close() }
                        let signature = try handle.read(upToCount: 2)
                        guard signature == Data([0x50, 0x4b]) else { throw Routing.ordinaryFile }
                    }
                    return try LocalMediaImporter.readSharedArchive(url)
                })
            }
            if identifier == UTType.fileURL.identifier {
                provider.loadItem(forTypeIdentifier: identifier, options: nil) { item, error in
                    read(item as? URL, error)
                }
            } else {
                provider.loadFileRepresentation(forTypeIdentifier: identifier, completionHandler: read)
            }
        }
    }
}

@MainActor
final class SharedExportController: UIViewController {
    private static let exportHelp = "In WhatsApp, tap the chat name → Export chat → With selected media… Leave Stickers on, then tap Export."
    private let provider: NSItemProvider
    private let library: LocalMediaLibrary?
    private let finish: () -> Void
    private let ordinaryFile: (() -> Void)?
    private let heading = UILabel()
    private let detail = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    let addButton = UIButton(type: .system)
    let closeButton = UIButton(type: .system)
    private var pending: [LocalMediaCandidate] = []
    private var work: Task<Void, Never>?
    private var saving = false
    private var closed = false

    init(provider: NSItemProvider, library: LocalMediaLibrary?, ordinaryFile: (() -> Void)? = nil, finish: @escaping () -> Void) {
        self.provider = provider
        self.library = library
        self.finish = finish
        self.ordinaryFile = ordinaryFile
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "Session Stickers"
        let icon = UIImageView(image: UIImage(systemName: "face.smiling", withConfiguration: UIImage.SymbolConfiguration(pointSize: 46)))
        icon.tintColor = .systemGreen
        icon.contentMode = .center
        heading.font = .preferredFont(forTextStyle: .title2)
        detail.font = .preferredFont(forTextStyle: .body)
        detail.textColor = .secondaryLabel
        for label in [heading, detail] {
            label.numberOfLines = 0
            label.textAlignment = .center
            label.adjustsFontForContentSizeCategory = true
        }
        var config = UIButton.Configuration.filled()
        config.baseBackgroundColor = UIColor(red: 0.05, green: 0.91, blue: 0.53, alpha: 1)
        config.baseForegroundColor = .black
        config.cornerStyle = .capsule
        config.buttonSize = .large
        addButton.configuration = config
        addButton.isEnabled = false
        addButton.isHidden = true
        addButton.accessibilityIdentifier = "addSharedReactions"
        addButton.addTarget(self, action: #selector(addAll), for: .touchUpInside)
        closeButton.setTitle("Cancel", for: .normal)
        closeButton.addTarget(self, action: #selector(close), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [icon, heading, spinner, detail, addButton, closeButton])
        stack.axis = .vertical
        stack.spacing = 16
        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.addSubview(stack)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        let safe = view.safeAreaLayoutGuide
        let content = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 32),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24),
            closeButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        guard let library else {
            showResult("Import unavailable", "Open Session Stickers and finish setup. Then try sharing your export again.")
            return
        }
        heading.text = "Finding stickers and GIFs…"
        detail.text = "Checking this export on your iPhone. Nothing will be sent."
        spinner.startAnimating()
        work = Task { [weak self, provider] in
            do {
                let batch = try await SharedExport.load(provider)
                let known = try await library.items()
                guard let self, !Task.isCancelled else { return }
                var seen = Set(known.map(\.id))
                self.pending = batch.candidates.filter {
                    seen.insert(LocalMediaLibrary.identifier($0.data)).inserted
                }
                self.spinner.stopAnimating()
                let duplicates = batch.candidates.count - self.pending.count
                let skipped = batch.skipped.values.reduce(0, +)
                var note = "Duplicates · \(duplicates)    Skipped · \(skipped)"
                if batch.skipped["Read limit"] != nil || batch.skipped["Candidate limit"] != nil {
                    note += "\nFor larger exports, save the ZIP to Files and use the guide’s saved export option."
                }
                guard !self.pending.isEmpty else {
                    self.showResult(duplicates > 0 ? "Already in your library" : "No stickers or GIFs found",
                                    duplicates > 0 ? note : note + "\n" + Self.exportHelp)
                    return
                }
                let stickers = self.pending.filter { $0.kind == .sticker }.count
                let gifs = self.pending.count - stickers
                self.heading.text = "Stickers · \(stickers)    GIFs · \(gifs)"
                self.detail.text = note + "\n\nOnly supported reactions are saved. Short silent GIF clips are converted when you add them. The chat stays out of your library. Nothing is sent."
                self.addButton.setTitle("Add \(self.pending.count) to my library", for: .normal)
                self.addButton.isHidden = false
                self.addButton.isEnabled = true
            } catch SharedExport.Routing.ordinaryFile {
                guard !Task.isCancelled, let self else { return }
                if let ordinaryFile = self.ordinaryFile { ordinaryFile() }
                else { self.showResult("No ZIP found", "Select a WhatsApp export with media.") }
            } catch SharedExport.Routing.missingMedia {
                guard !Task.isCancelled else { return }
                self?.showResult("This export has no media", Self.exportHelp + " Nothing was sent.")
            } catch {
                guard !Task.isCancelled else { return }
                self?.showResult("Couldn’t read this export", ((error as? LocalMediaImporter.ImportError)?.errorDescription ?? "Choose a WhatsApp chat ZIP.") + "\nSave it to Files and try the saved export option.")
            }
        }
    }

    @objc private func addAll() {
        guard let library, !pending.isEmpty, !saving, !closed else { return }
        saving = true
        addButton.isEnabled = false
        addButton.isHidden = true
        closeButton.setTitle("Stop", for: .normal)
        spinner.startAnimating()
        detail.text = "Stop keeps reactions already saved."
        let candidates = pending
        pending.removeAll()
        work = Task { [weak self] in
            var added = 0, duplicates = 0, failed = 0
            for (i, item) in candidates.enumerated() {
                if Task.isCancelled { break }
                self?.heading.text = "Adding \(i + 1) of \(candidates.count)…"
                do {
                    let bytes = item.isClip ? try await LocalMediaClip.convert(item.data) : item.data
                    try Task.checkCancellation()
                    if try await library.save(bytes) != nil { added += 1 }
                    else { duplicates += 1 }
                } catch is CancellationError { break }
                catch { failed += 1 }
            }
            let result = Task.isCancelled ? "Import stopped" : "Import complete"
            self?.showResult(result, "Added · \(added)    Duplicates · \(duplicates)    Failed · \(failed)\n\nReturn to Session Stickers and tap the smile button. Nothing was sent.")
        }
    }

    private func showResult(_ title: String, _ message: String) {
        saving = false
        spinner.stopAnimating()
        heading.text = title
        detail.text = message
        closeButton.isEnabled = true
        closeButton.setTitle("Done", for: .normal)
    }

    @objc private func close() {
        guard !closed else { return }
        work?.cancel()
        if saving { closeButton.isEnabled = false; return }
        closed = true
        pending.removeAll()
        finish()
    }

    deinit { work?.cancel() }
}
