// Copyright © 2026 Session Stickers contributors. All rights reserved.

import UIKit
import SDWebImage
import SessionUIKit

/// Review individual files or show progress while saving the chosen WhatsApp exports.
@MainActor
final class LocalMediaBatchReview: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let library: LocalMediaLibrary
    private let automatic: Bool
    private let batch: LocalMediaBatch
    private let onComplete: (LocalMediaKind?, String) -> Void
    private let table: UITableView = UITableView(frame: .zero, style: .plain)
    private let explanation: UILabel = UILabel()
    private let status: UILabel = UILabel()
    private let importButton: UIButton = UIButton(type: .system)
    private var selected: Set<Int> = []
    private var previewTasks: [Int: Task<Void, Never>] = [:]
    private let previews: NSCache<NSNumber, UIImage> = NSCache<NSNumber, UIImage>()
    private var failedPreviews: Set<Int> = []
    private var readyPreviews: Set<Int> = []
    private var importTask: Task<Void, Never>?
    private var importing: Bool = false
    private var stopRequested: Bool = false
    private var completed: Bool = false

    init(batch: LocalMediaBatch, library: LocalMediaLibrary, automatic: Bool, onComplete: @escaping (LocalMediaKind?, String) -> Void) {
        self.library = library
        self.automatic = automatic
        self.batch = batch
        self.onComplete = onComplete
        super.init(nibName: nil, bundle: nil)
        previews.countLimit = 10
        previews.totalCostLimit = 10 * 1_024 * 1_024
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = automatic ? "Importing from WhatsApp" : "Review import"
        view.themeBackgroundColor = .backgroundPrimary
        isModalInPresentation = true
        navigationController?.isModalInPresentation = true
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Cancel", style: .plain, target: self, action: #selector(cancel)
        )
        explanation.text = "Select each item you want to keep. Nothing is selected yet. Clips convert to looping GIFs only after you import. Quality may change. The original ZIP stays in Files and may contain chat data."
        explanation.font = .preferredFont(forTextStyle: .footnote)
        explanation.adjustsFontForContentSizeCategory = true
        explanation.numberOfLines = 0
        explanation.themeTextColor = .textSecondary
        table.register(LocalMediaReviewCell.self, forCellReuseIdentifier: "LocalMediaReviewCell")
        if !automatic { table.dataSource = self }
        table.delegate = self
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 128
        table.backgroundColor = .clear
        table.accessibilityIdentifier = "localMediaBatchCandidates"
        status.font = .preferredFont(forTextStyle: .footnote)
        status.adjustsFontForContentSizeCategory = true
        status.numberOfLines = 0
        status.themeTextColor = .textSecondary
        status.text = intakeSummary()
        status.accessibilityIdentifier = "localMediaBatchSummary"
        importButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        importButton.titleLabel?.adjustsFontForContentSizeCategory = true
        importButton.addTarget(self, action: #selector(importSelected), for: .touchUpInside)
        importButton.accessibilityIdentifier = "importSelectedLocalMedia"
        let stack = UIStackView(arrangedSubviews: automatic
            ? [explanation, status, UIView()]
            : [explanation, table, status, importButton])
        if automatic {
            explanation.text = "Saving stickers and GIFs on this device. Your original files stay in Files."
        }
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            importButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        updateSelection()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard automatic, !importing, !completed else { return }
        startImport(indices: Array(batch.candidates.indices))
    }

    private func intakeSummary() -> String {
        let skipped: Int = batch.skipped.values.reduce(0, +)
        var text: String = "\(batch.candidates.count) candidates. \(skipped) skipped."
        if !batch.skipped.isEmpty {
            text += "\n" + batch.skipped.keys.sorted().map { "\($0): \(batch.skipped[$0] ?? 0)" }.joined(separator: "; ")
        }
        if batch.candidates.isEmpty { text += "\nNo supported media is available to import." }
        return text
    }

    private func updateSelection() {
        importButton.setTitle("Import selected (\(selected.count))", for: .normal)
        importButton.isEnabled = !selected.isEmpty && !importing
        table.allowsSelection = !importing
    }

    @objc private func cancel() {
        guard !completed else { return }
        if importing {
            // Wait for the current operation before acknowledging cancellation and dismissing.
            stopRequested = true
            navigationItem.leftBarButtonItem?.isEnabled = false
            status.text = "Stopping after the current operation…"
            importTask?.cancel()
        } else {
            finish(kind: nil, message: "Import cancelled. Nothing was saved.\n" + intakeSummary())
        }
    }

    @objc private func importSelected() {
        guard !importing, !selected.isEmpty, selected.isSubset(of: readyPreviews) else { return }
        startImport(indices: selected.sorted())
    }

    private func startImport(indices: [Int]) {
        importing = true
        updateSelection()
        navigationItem.leftBarButtonItem?.title = "Stop"
        explanation.text = "Saving on this device. Stop keeps items already added. Original files stay in Files."
        importTask = Task { [weak self] in
            guard let self: LocalMediaBatchReview = self else { return }
            var added: Int = 0
            var duplicates: Int = 0
            var failures: [String: Int] = [:]
            var lastKind: LocalMediaKind?
            var processed: Int = 0
            for index in indices {
                if Task.isCancelled || self.stopRequested { break }
                let candidate: LocalMediaCandidate = self.batch.candidates[index]
                self.status.text = "Importing \(processed + 1) of \(indices.count)…"
                do {
                    let data: Data = candidate.isClip
                        ? try await LocalMediaClip.convert(candidate.data)
                        : candidate.data
                    try Task.checkCancellation()
                    guard !self.stopRequested else { break }
                    let item: LocalMediaItem? = try await self.library.save(data)
                    if let item: LocalMediaItem = item {
                        added += 1
                        lastKind = item.kind
                    } else {
                        duplicates += 1
                    }
                } catch is CancellationError {
                    break
                } catch {
                    if Task.isCancelled || self.stopRequested { break }
                    let reason: String = Self.failureReason(error, isClip: candidate.isClip)
                    failures[reason, default: 0] += 1
                }
                processed += 1
            }
            let failed: Int = failures.values.reduce(0, +)
            let skipped: Int = self.batch.skipped.values.reduce(0, +)
            var message: String = "Imported \(added) · Duplicates \(duplicates) · Failed \(failed) · Skipped \(skipped)"
            if self.stopRequested || Task.isCancelled {
                message = "Import stopped. " + message
                message += " \(indices.count - processed) selected items were not processed."
            }
            let reasons: [String: Int] = self.batch.skipped.merging(failures, uniquingKeysWith: +)
            if !reasons.isEmpty {
                message += "\n" + reasons.keys.sorted().map { "\($0): \(reasons[$0] ?? 0)" }.joined(separator: "; ")
            }
            self.finish(kind: lastKind, message: message)
        }
    }

    private func finish(kind: LocalMediaKind?, message: String) {
        guard !completed else { return }
        completed = true
        previewTasks.values.forEach { $0.cancel() }
        previewTasks.removeAll()
        previews.removeAllObjects()
        let callback: (LocalMediaKind?, String) -> Void = onComplete
        dismiss(animated: true) { callback(kind, message) }
    }

    private nonisolated static func failureReason(_ error: Error, isClip: Bool) -> String {
        if let error: LocalMediaLibrary.ValidationError = error as? LocalMediaLibrary.ValidationError {
            return error.localizedDescription
        }
        // The converter maps AVFoundation/provider errors to fixed messages without private paths.
        if let error: LocalGIFConverter.ConversionError = error as? LocalGIFConverter.ConversionError {
            return error.errorDescription ?? "Clip conversion failed"
        }
        return isClip ? "Clip conversion or media validation failed" : "Media could not be saved"
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { batch.candidates.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell: LocalMediaReviewCell = tableView.dequeueReusableCell(withIdentifier: "LocalMediaReviewCell", for: indexPath) as! LocalMediaReviewCell
        let index: Int = indexPath.row
        let candidate: LocalMediaCandidate = batch.candidates[index]
        let label: String = candidate.isClip ? "Clip → GIF" : (candidate.kind == .sticker ? "Sticker" : "GIF")
        cell.configure(index: index, label: label, selected: selected.contains(index), failed: failedPreviews.contains(index))
        if let image: UIImage = previews.object(forKey: NSNumber(value: index)) {
            cell.setPreview(image, index: index)
        } else if !failedPreviews.contains(index), previewTasks[index] == nil {
            previewTasks[index] = Task { [weak self] in
                do {
                    let image: UIImage = try await Self.loadPreview(candidate)
                    guard !Task.isCancelled, let self: LocalMediaBatchReview = self, !self.completed else { return }
                    self.readyPreviews.insert(index)
                    self.previews.setObject(image, forKey: NSNumber(value: index), cost: 240 * 240 * 4)
                    if let current: LocalMediaReviewCell = self.table.cellForRow(at: IndexPath(row: index, section: 0)) as? LocalMediaReviewCell {
                        current.setPreview(image, index: index)
                    }
                } catch {
                    guard !Task.isCancelled, let self: LocalMediaBatchReview = self, !self.completed else { return }
                    self.failedPreviews.insert(index)
                    self.selected.remove(index)
                    self.updateSelection()
                    if let current: LocalMediaReviewCell = self.table.cellForRow(at: IndexPath(row: index, section: 0)) as? LocalMediaReviewCell {
                        current.configure(index: index, label: label, selected: false, failed: true)
                    }
                }
                self?.previewTasks[index] = nil
            }
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard !importing, readyPreviews.contains(indexPath.row),
              let cell: LocalMediaReviewCell = tableView.cellForRow(at: indexPath) as? LocalMediaReviewCell,
              cell.hasPreview else { return }
        if selected.contains(indexPath.row) { selected.remove(indexPath.row) }
        else { selected.insert(indexPath.row) }
        updateSelection()
        tableView.reloadRows(at: [indexPath], with: .none)
    }

    func tableView(_ tableView: UITableView, didEndDisplaying cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        // A row reload can replace a visible cell; keep the replacement's request alive.
        guard tableView.cellForRow(at: indexPath) == nil else { return }
        previewTasks[indexPath.row]?.cancel()
        previewTasks[indexPath.row] = nil
    }

    private nonisolated static func loadPreview(_ candidate: LocalMediaCandidate) async throws -> UIImage {
        await LocalMediaPreviewGate.shared.acquire()
        do {
            try Task.checkCancellation()
            let image: UIImage
            if candidate.isClip {
                image = try await LocalMediaClip.thumbnail(candidate.data)
            } else {
                image = try await Task.detached(priority: .utility) {
                    guard let image: SDAnimatedImage = SDAnimatedImage(
                        data: candidate.data, scale: 1,
                        options: [
                            .decodeThumbnailPixelSize: NSValue(cgSize: CGSize(width: 240, height: 240)),
                            .decodePreserveAspectRatio: true
                        ]
                    ) else { throw PreviewError.unreadable }
                    return image
                }.value
            }
            try Task.checkCancellation()
            await LocalMediaPreviewGate.shared.release()
            return image
        } catch {
            await LocalMediaPreviewGate.shared.release()
            throw error
        }
    }

    private enum PreviewError: Error { case unreadable }
}

@MainActor
private final class LocalMediaReviewCell: UITableViewCell {
    private let preview: SDAnimatedImageView = SDAnimatedImageView()
    private let title: UILabel = UILabel()
    private let detail: UILabel = UILabel()
    private var representedIndex: Int?
    private var currentLabel: String = ""
    private var currentSelected: Bool = false
    var hasPreview: Bool { preview.image != nil }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        preview.contentMode = .scaleAspectFit
        preview.maxBufferSize = 2 * 1_024 * 1_024
        preview.translatesAutoresizingMaskIntoConstraints = false
        let checkerboard: LocalMediaAlphaBackground = LocalMediaAlphaBackground()
        checkerboard.translatesAutoresizingMaskIntoConstraints = false
        checkerboard.addSubview(preview)
        title.font = .preferredFont(forTextStyle: .body)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        title.themeTextColor = .textPrimary
        detail.font = .preferredFont(forTextStyle: .caption1)
        detail.adjustsFontForContentSizeCategory = true
        detail.numberOfLines = 0
        detail.themeTextColor = .textSecondary
        let labels: UIStackView = UIStackView(arrangedSubviews: [title, detail])
        labels.axis = .vertical
        labels.spacing = 6
        let row: UIStackView = UIStackView(arrangedSubviews: [checkerboard, labels])
        row.alignment = .center
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 4),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -4),
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            checkerboard.widthAnchor.constraint(equalToConstant: 96),
            checkerboard.heightAnchor.constraint(equalToConstant: 112),
            preview.leadingAnchor.constraint(equalTo: checkerboard.leadingAnchor),
            preview.trailingAnchor.constraint(equalTo: checkerboard.trailingAnchor),
            preview.topAnchor.constraint(equalTo: checkerboard.topAnchor),
            preview.bottomAnchor.constraint(equalTo: checkerboard.bottomAnchor)
        ])
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(index: Int, label: String, selected: Bool, failed: Bool) {
        if representedIndex != index { preview.image = nil }
        representedIndex = index
        currentLabel = label
        currentSelected = selected
        title.text = "\(label) \(index + 1)"
        detail.text = failed ? "Preview unavailable. This item cannot be selected."
            : (!hasPreview ? "Loading preview. Selection will be available when ready."
               : (label == "Clip → GIF" ? "Still preview. Converts only if selected; short, silent clips only." : "Animated media plays here. Checkerboard shows transparency."))
        accessoryType = selected ? .checkmark : .none
        accessibilityLabel = "\(label) \(index + 1), \(selected ? "selected" : "not selected")"
        accessibilityValue = detail.text
        accessibilityHint = failed || !hasPreview ? "Unavailable" : "Double tap to change selection."
        accessibilityTraits = failed || !hasPreview ? [.button, .notEnabled] : (selected ? [.button, .selected] : .button)
        accessibilityIdentifier = "localMediaCandidate\(index + 1)"
    }

    func setPreview(_ image: UIImage, index: Int) {
        guard representedIndex == index else { return }
        preview.image = image
        configure(index: index, label: currentLabel, selected: currentSelected, failed: false)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        representedIndex = nil
        preview.image = nil
    }
}

/// At most two decoders run at a time, including clip still-frame extraction.
private actor LocalMediaPreviewGate {
    static let shared: LocalMediaPreviewGate = LocalMediaPreviewGate()
    private var active: Int = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if active < 2 { active += 1; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        if waiting.isEmpty { active -= 1 }
        else { waiting.removeFirst().resume() }
    }
}

/// Fixed contrasting tiles make transparent edges visible in either app appearance.
private final class LocalMediaAlphaBackground: UIView {
    override func draw(_ rect: CGRect) {
        UIColor.white.setFill()
        UIRectFill(rect)
        UIColor(white: 0.72, alpha: 1).setFill()
        let tile: CGFloat = 12
        for row in 0..<Int(ceil(bounds.height / tile)) {
            for column in 0..<Int(ceil(bounds.width / tile)) where (row + column).isMultiple(of: 2) {
                UIRectFill(CGRect(x: CGFloat(column) * tile, y: CGFloat(row) * tile, width: tile, height: tile))
            }
        }
    }
}
