// Copyright © 2026 Session Stickers contributors. All rights reserved.

import UIKit
import AVKit
import UniformTypeIdentifiers
import SDWebImage
import SessionUIKit

/// The local picker only returns a saved item. Session's existing attachment approval owns sending.
@MainActor
final class LocalMediaGallery: UIViewController, UICollectionViewDataSource,
    UICollectionViewDelegateFlowLayout, UIDocumentPickerDelegate {
    private let library: LocalMediaLibrary
    private weak var whatsAppPicker: UIDocumentPickerViewController?
    private let onSearch: (LocalMediaGallery, LocalMediaKind) -> Void
    private let searchButton = UIButton(type: .system)
    private let onSelect: (LocalMediaItem) -> Void
    private var savedItems: [LocalMediaItem] = []
    private var isImporting: Bool = false
    private var intake: Task<Void, Never>?
    private let tabs: UISegmentedControl = UISegmentedControl(items: ["Stickers", "GIFs"])
    private let emptyLabel: UILabel = UILabel()
    private let emptyImportButton: UIButton = UIButton(type: .system)
    private let statusLabel: UILabel = UILabel()
    private let spinner: UIActivityIndicatorView = UIActivityIndicatorView(style: .medium)
    private lazy var grid: UICollectionView = {
        let layout: UICollectionViewFlowLayout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 12
        layout.minimumInteritemSpacing = 12
        layout.sectionInset = UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        let result: UICollectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        result.backgroundColor = .clear
        result.dataSource = self
        result.delegate = self
        result.register(LocalMediaCell.self, forCellWithReuseIdentifier: "LocalMediaCell")
        result.accessibilityIdentifier = "localMediaGrid"
        return result
    }()

    private var selectedKind: LocalMediaKind { tabs.selectedSegmentIndex == 0 ? .sticker : .gif }
    private var visibleItems: [LocalMediaItem] { savedItems.filter { $0.kind == selectedKind } }

    init(library: LocalMediaLibrary = .shared,
         onSearch: @escaping (LocalMediaGallery, LocalMediaKind) -> Void,
         onSelect: @escaping (LocalMediaItem) -> Void) {
        self.library = library
        self.onSearch = onSearch
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Stickers and GIFs"
        view.themeBackgroundColor = .backgroundPrimary
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close, target: self, action: #selector(close)
        )
        let whatsApp = UIAction(title: "WhatsApp", image: UIImage(systemName: "bubble.left.and.bubble.right")) { [weak self] _ in
            guard let self, !self.isImporting, self.presentedViewController == nil else { return }
            let guide = WhatsAppImportGuide { [weak self] in self?.pickFiles(forWhatsApp: true) }
            self.present(guide, animated: true)
        }
        let files = UIAction(title: "Files", image: UIImage(systemName: "folder")) { [weak self] _ in
            self?.pickFiles(forWhatsApp: false)
        }
        if #available(iOS 16.0, *) {
            whatsApp.subtitle = "Bring stickers and GIFs from a chat"
            files.subtitle = "Review and choose what to save"
        }
        let importMenu = UIMenu(children: [whatsApp, files])
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Import", image: nil, primaryAction: nil, menu: importMenu)
        navigationItem.rightBarButtonItem?.accessibilityIdentifier = "importLocalMedia"
        tabs.selectedSegmentIndex = 0
        tabs.accessibilityIdentifier = "localMediaTabs"
        tabs.addTarget(self, action: #selector(tabChanged), for: .valueChanged)
        var search = UIButton.Configuration.tinted()
        search.cornerStyle = .capsule
        search.image = UIImage(systemName: "magnifyingglass")
        search.imagePadding = 8
        searchButton.configuration = search
        searchButton.accessibilityIdentifier = "searchGiphy"
        searchButton.addTarget(self, action: #selector(openSearch), for: .touchUpInside)
        emptyLabel.font = .preferredFont(forTextStyle: .body)
        emptyLabel.adjustsFontForContentSizeCategory = true
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.themeTextColor = .textSecondary
        emptyImportButton.setTitle("Import", for: .normal)
        emptyImportButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        emptyImportButton.titleLabel?.adjustsFontForContentSizeCategory = true
        emptyImportButton.menu = importMenu
        emptyImportButton.showsMenuAsPrimaryAction = true
        emptyImportButton.accessibilityIdentifier = "emptyImportLocalMedia"
        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        statusLabel.themeTextColor = .textSecondary
        statusLabel.text = "Saved on this device. Tap an item to review before sending. Touch and hold to remove."

        let emptyStack: UIStackView = UIStackView(arrangedSubviews: [emptyLabel, emptyImportButton])
        emptyStack.axis = .vertical
        emptyStack.spacing = 12
        [tabs, searchButton, grid, emptyStack, statusLabel, spinner].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            tabs.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            tabs.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            tabs.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            searchButton.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 12),
            searchButton.leadingAnchor.constraint(equalTo: tabs.leadingAnchor),
            searchButton.trailingAnchor.constraint(equalTo: tabs.trailingAnchor),
            searchButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            grid.topAnchor.constraint(equalTo: searchButton.bottomAnchor, constant: 8),
            grid.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            grid.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -12),
            emptyStack.centerYAnchor.constraint(equalTo: grid.centerYAnchor),
            emptyStack.leadingAnchor.constraint(equalTo: tabs.leadingAnchor),
            emptyStack.trailingAnchor.constraint(equalTo: tabs.trailingAnchor),
            emptyImportButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            statusLabel.leadingAnchor.constraint(equalTo: tabs.leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: tabs.trailingAnchor),
            statusLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            spinner.centerXAnchor.constraint(equalTo: grid.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: grid.centerYAnchor)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(reloadItems),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        refresh()
        reloadItems()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        grid.collectionViewLayout.invalidateLayout()
    }

    @objc private func close() {
        intake?.cancel()
        dismiss(animated: true)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if navigationController?.isBeingDismissed == true { intake?.cancel() }
    }
    @objc private func openSearch() {
        guard !isImporting, presentedViewController == nil else { return }
        onSearch(self, selectedKind)
    }

    @objc private func tabChanged() { refresh() }

    @objc private func reloadItems() {
        Task { [weak self, library] in
            do {
                let items: [LocalMediaItem] = try await library.items()
                self?.savedItems = items
                self?.refresh()
            } catch { self?.showError("Your saved media could not be loaded.") }
        }
    }

    private func refresh() {
        searchButton.configuration?.title = selectedKind == .sticker ? "Search stickers on GIPHY" : "Search GIFs on GIPHY"
        searchButton.isEnabled = !isImporting
        grid.reloadData()
        let empty: Bool = visibleItems.isEmpty && !isImporting
        emptyLabel.isHidden = !empty
        emptyImportButton.isHidden = !empty
        emptyLabel.text = selectedKind == .sticker
            ? "Import a WebP, PNG or WhatsApp export."
            : "Import a GIF, short silent MP4 or WhatsApp export."
        navigationItem.rightBarButtonItem?.isEnabled = !isImporting
        emptyImportButton.isEnabled = !isImporting
        if isImporting { spinner.startAnimating() } else { spinner.stopAnimating() }
    }

    func documentPicker(forWhatsApp: Bool) -> UIDocumentPickerViewController {
        let types: [UTType] = forWhatsApp ? [.zip, .folder] : [.webP, .png, .gif, .mpeg4Movie, .zip]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.delegate = self
        picker.allowsMultipleSelection = true
        if forWhatsApp {
            picker.title = "Choose WhatsApp exports"
            whatsAppPicker = picker
        }
        return picker
    }

    private func pickFiles(forWhatsApp: Bool) {
        guard !isImporting, presentedViewController == nil else { return }
        present(documentPicker(forWhatsApp: forWhatsApp), animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard !urls.isEmpty, !isImporting else { return }
        let automatic = controller === whatsAppPicker
        // A small local image can finish decoding before Files has dismissed.
        // Present the review only after UIKit returns the gallery to the screen.
        if controller.isBeingDismissed, let transition = controller.transitionCoordinator,
           transition.animate(alongsideTransition: nil, completion: { [weak self] context in
               if !context.isCancelled { self?.beginImport(urls, automatic: automatic) }
           }) { return }
        if controller.presentingViewController != nil, !controller.isBeingDismissed {
            controller.dismiss(animated: true) { [weak self] in self?.beginImport(urls, automatic: automatic) }
        } else {
            beginImport(urls, automatic: automatic)
        }
    }

    private func beginImport(_ urls: [URL], automatic: Bool) {
        guard !isImporting else { return }
        isImporting = true
        refresh()
        intake = Task { [weak self] in
            do {
                let batch = try await LocalMediaImporter.load(urls, whatsApp: automatic)
                guard let self, !Task.isCancelled else { return }
                self.isImporting = false
                self.refresh()
                guard self.viewIfLoaded?.window != nil else { return }
                if automatic && batch.candidates.isEmpty {
                    let reasons = batch.skipped.keys.sorted().map { "\($0) (\(batch.skipped[$0] ?? 0))" }.joined(separator: ", ")
                    self.showError("No supported stickers or GIFs found.\n" + reasons, title: "Import summary")
                    return
                }
                if !automatic, batch.candidates.count == 1, let item = batch.candidates.first, !item.isClip,
                   batch.skipped.isEmpty, urls.count == 1, urls[0].pathExtension.lowercased() != "zip" {
                    let preview = LocalMediaImportPreview(data: item.data, kind: item.kind) { [weak self] in
                        self?.saveConfirmedMedia(item.data, kind: item.kind)
                    }
                    self.present(UINavigationController(rootViewController: preview), animated: true)
                } else {
                    let review = LocalMediaBatchReview(batch: batch, library: self.library, automatic: automatic) { [weak self] kind, summary in
                        guard let self else { return }
                        if let kind { self.tabs.selectedSegmentIndex = kind == .gif ? 1 : 0 }
                        self.reloadItems()
                        self.showError(summary, title: "Import summary")
                    }
                    let nav = UINavigationController(rootViewController: review)
                    nav.isModalInPresentation = true
                    self.present(nav, animated: true)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.isImporting = false
                self?.refresh()
                self?.showError((error as? LocalMediaImporter.ImportError)?.errorDescription ?? "The selected media could not be opened.")
            }
        }
    }

    private func saveConfirmedMedia(_ data: Data, kind: LocalMediaKind) {
        isImporting = true
        refresh()
        Task { [weak self, library] in
            do {
                let added: LocalMediaItem? = try await library.save(data)
                guard let self: LocalMediaGallery = self else { return }
                self.isImporting = false
                self.tabs.selectedSegmentIndex = kind == .sticker ? 0 : 1
                self.reloadItems()
                if added == nil { self.showError("This item is already in your local library.", title: "Already imported") }
            } catch {
                self?.isImporting = false
                self?.refresh()
                self?.showError("The media could not be saved. Your existing items have been kept.")
            }
        }
    }

    private func showError(_ message: String, title: String = "Import unavailable") {
        let alert: UIAlertController = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    private func remove(_ item: LocalMediaItem) {
        let alert: UIAlertController = UIAlertController(
            title: "Remove saved media?",
            message: "This removes the local copy. Sent messages and your original file are kept.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Remove", style: .destructive) { [weak self] _ in
            Task { @MainActor [weak self] in
                do {
                    try await self?.library.remove(item)
                    self?.reloadItems()
                } catch { self?.showError("The saved item could not be removed.", title: "Remove unavailable") }
            }
        })
        present(alert, animated: true)
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { visibleItems.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell: LocalMediaCell = collectionView.dequeueReusableCell(withReuseIdentifier: "LocalMediaCell", for: indexPath) as! LocalMediaCell
        let item: LocalMediaItem = visibleItems[indexPath.item]
        cell.configure(item, index: indexPath.item + 1, remove: { [weak self] in self?.remove(item) })
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let item: LocalMediaItem = visibleItems[indexPath.item]
        let callback: (LocalMediaItem) -> Void = onSelect
        dismiss(animated: true) { callback(item) }
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let columns: CGFloat = collectionView.bounds.width >= 600 ? 5 : 3
        let side: CGFloat = floor((collectionView.bounds.width - 32 - (columns - 1) * 12) / columns)
        return CGSize(width: max(44, side), height: max(44, side))
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemAt indexPath: IndexPath,
                        point: CGPoint) -> UIContextMenuConfiguration? {
        let item: LocalMediaItem = visibleItems[indexPath.item]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [UIAction(title: "Remove", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                self?.remove(item)
            }])
        }
    }
}

@MainActor
private final class LocalMediaCell: UICollectionViewCell {
    private let imageView: SDAnimatedImageView = SDAnimatedImageView()
    private var removeItem: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .secondarySystemBackground
        contentView.layer.cornerRadius = 12
        contentView.clipsToBounds = true
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8)
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ item: LocalMediaItem, index: Int, remove: @escaping () -> Void) {
        // The protected library owns retention. Do not create additional SDWebImage cache copies.
        imageView.maxBufferSize = 2 * 1_024 * 1_024
        imageView.sd_setImage(
            with: item.url,
            placeholderImage: nil,
            options: [],
            context: [.imageThumbnailPixelSize: NSValue(cgSize: CGSize(width: 320, height: 320)), .queryCacheType: SDImageCacheType.none.rawValue, .storeCacheType: SDImageCacheType.none.rawValue]
        )
        accessibilityLabel = "\(item.kind == .sticker ? "Sticker" : "GIF") \(index)"
        accessibilityHint = "Review before sending."
        accessibilityIdentifier = "localMediaItem\(index)"
        removeItem = remove
        accessibilityCustomActions = [UIAccessibilityCustomAction(name: "Remove", target: self, selector: #selector(removeSavedItem))]
    }

    @objc private func removeSavedItem() -> Bool { removeItem?(); return true }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageView.sd_cancelCurrentImageLoad()
        imageView.image = nil
        removeItem = nil
    }
}

@MainActor
private final class LocalMediaImportPreview: UIViewController {
    private let data: Data
    private let kind: LocalMediaKind
    private let onConfirm: () -> Void
    private let imageView: SDAnimatedImageView = SDAnimatedImageView()
    private var usesDarkPreview: Bool = false

    init(data: Data, kind: LocalMediaKind, onConfirm: @escaping () -> Void) {
        self.data = data
        self.kind = kind
        self.onConfirm = onConfirm
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = kind == .sticker ? "Import sticker?" : "Import GIF?"
        view.themeBackgroundColor = .backgroundPrimary
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Import", style: .done, target: self, action: #selector(confirm))
        navigationItem.rightBarButtonItem?.accessibilityIdentifier = "confirmLocalMediaImport"
        imageView.image = SDAnimatedImage(data: data)
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = .white
        imageView.layer.cornerRadius = 12
        imageView.clipsToBounds = true
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = "Selected \(kind == .sticker ? "sticker" : "GIF") preview"
        let toggle: UIButton = UIButton(type: .system)
        toggle.setTitle("Switch preview background", for: .normal)
        toggle.addTarget(self, action: #selector(toggleBackground), for: .touchUpInside)
        let label: UILabel = UILabel()
        label.text = "Only this media is saved on this device. Importing does not send a message."
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.textAlignment = .center
        label.themeTextColor = .textSecondary
        let stack: UIStackView = UIStackView(arrangedSubviews: [imageView, toggle, label])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
            imageView.heightAnchor.constraint(equalTo: view.heightAnchor, multiplier: 0.45),
            toggle.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
    }

    @objc private func cancel() { dismiss(animated: true) }
    @objc private func confirm() {
        let callback: () -> Void = onConfirm
        dismiss(animated: true, completion: callback)
    }
    @objc private func toggleBackground() {
        usesDarkPreview.toggle()
        imageView.backgroundColor = usesDarkPreview ? .black : .white
    }
}

/// The user controls the export in WhatsApp. No chat, phone number or account is passed to it.
@MainActor
final class WhatsAppImportGuide: UIViewController {
    let watchButton = UIButton(type: .system)
    let openButton = UIButton(type: .system)
    let savedButton = UIButton(type: .system)
    var launch: (URL, @escaping @MainActor @Sendable (Bool) -> Void) -> Void = { url, completion in
        UIApplication.shared.open(url, options: [:], completionHandler: completion)
    }
    private let savedExport: () -> Void
    private let fallback = UILabel()

    init(savedExport: @escaping () -> Void) {
        self.savedExport = savedExport
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        if let sheet = sheetPresentationController { sheet.prefersGrabberVisible = true }
        let scroll = UIScrollView()
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        view.addSubview(openButton)
        openButton.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        let content = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: openButton.topAnchor, constant: -10),
            openButton.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 22),
            openButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -22),
            openButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
            openButton.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -44)
        ])
        func label(_ text: String, _ style: UIFont.TextStyle, color: UIColor = .label) -> UILabel {
            let result = UILabel()
            result.text = text
            result.font = .preferredFont(forTextStyle: style)
            result.adjustsFontForContentSizeCategory = true
            result.numberOfLines = 0
            result.textColor = color
            return result
        }
        let close = UIButton(type: .close)
        close.addTarget(self, action: #selector(cancel), for: .touchUpInside)
        let header = UIStackView(arrangedSubviews: [label("Import from WhatsApp", .title2), close])
        header.spacing = 10
        header.alignment = .center
        stack.addArrangedSubview(header)
        var watch = UIButton.Configuration.tinted()
        watch.title = "Watch walkthrough · 0:30"
        watch.image = UIImage(systemName: "play.circle.fill")
        watch.imagePadding = 9
        watch.baseForegroundColor = Self.guideGreen
        watch.cornerStyle = .capsule
        watchButton.configuration = watch
        watchButton.accessibilityIdentifier = "watchWhatsAppGuide"
        watchButton.accessibilityLabel = "Watch the 30-second WhatsApp walkthrough"
        watchButton.addTarget(self, action: #selector(playGuide), for: .touchUpInside)
        watchButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        stack.addArrangedSubview(watchButton)
        let steps = [
            ("Find Export chat", "Tap the chat name at the top. Scroll past Groups in common."),
            ("Choose With selected media…", "Leave only Stickers on, then tap Export."),
            ("Tap More in the Share menu", "Swipe left on the app row below the contacts. Tap More, then scroll to the bottom and choose Session Stickers."),
            ("Tap Add, then Done", "Check the count first. Cancel if asked to choose a recipient.")
        ]
        for (offset, step) in steps.enumerated() {
            let number = UIImageView(image: UIImage(systemName: "\(offset + 1).circle.fill",
                                                       withConfiguration: UIImage.SymbolConfiguration(pointSize: 24)))
            number.tintColor = Self.guideGreen
            number.setContentHuggingPriority(.required, for: .horizontal)
            number.setContentCompressionResistancePriority(.required, for: .horizontal)
            let words = UIStackView(arrangedSubviews: [label(step.0, .headline), label(step.1, .subheadline, color: .secondaryLabel)])
            words.axis = .vertical
            words.spacing = 3
            if offset < 2 {
                words.setCustomSpacing(7, after: words.arrangedSubviews[1])
                words.addArrangedSubview(example(media: offset == 1))
            }
            let row = UIStackView(arrangedSubviews: [number, words])
            row.alignment = .top
            row.spacing = 12
            stack.addArrangedSubview(row)
        }
        stack.addArrangedSubview(label("For GIFs, try including Videos. This can add private clips. Even a stickers-only ZIP can contain chat text.", .footnote, color: .secondaryLabel))
        var config = UIButton.Configuration.filled()
        config.baseBackgroundColor = UIColor(red: 0.05, green: 0.91, blue: 0.53, alpha: 1)
        config.baseForegroundColor = .black
        config.buttonSize = .large
        config.cornerStyle = .capsule
        config.image = UIImage(systemName: "arrow.up.right")
        config.imagePlacement = .trailing
        config.imagePadding = 8
        openButton.configuration = config
        openButton.setTitle("Open WhatsApp", for: .normal)
        openButton.accessibilityIdentifier = "openWhatsAppForExport"
        openButton.addTarget(self, action: #selector(openWhatsApp), for: .touchUpInside)
        fallback.numberOfLines = 0
        fallback.font = .preferredFont(forTextStyle: .footnote)
        fallback.isHidden = true
        stack.insertArrangedSubview(fallback, at: 1)
        savedButton.setTitle("Use a saved ZIP or folder", for: .normal)
        savedButton.accessibilityIdentifier = "chooseSavedWhatsAppExport"
        savedButton.addTarget(self, action: #selector(useSaved), for: .touchUpInside)
        savedButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        stack.addArrangedSubview(savedButton)
        stack.setCustomSpacing(2, after: savedButton)
        let note = label("Automatically saves matching reactions from your selection.", .footnote, color: .secondaryLabel)
        note.textAlignment = .center
        stack.addArrangedSubview(note)
        stack.addArrangedSubview(label("For next time, tap More → Edit. Add Session Stickers to Favorites and drag it near the top.", .footnote, color: .secondaryLabel))

    }

    private static let guideGreen = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.24, green: 0.88, blue: 0.56, alpha: 1)
            : UIColor(red: 0.0, green: 0.43, blue: 0.25, alpha: 1)
    }

    /// Illustrations only. VoiceOver announces the example once, with no pretend controls.
    private func example(media: Bool) -> UIView {
        let card = UIStackView()
        card.axis = .vertical
        card.spacing = 5
        card.isLayoutMarginsRelativeArrangement = true
        card.directionalLayoutMargins = .init(top: 9, leading: 13, bottom: 9, trailing: 13)
        card.backgroundColor = .secondarySystemBackground
        card.layer.cornerRadius = 14
        card.layer.cornerCurve = .continuous
        card.isUserInteractionEnabled = false
        card.isAccessibilityElement = true
        card.accessibilityTraits = .image
        card.accessibilityIdentifier = media ? "mediaTypesExample" : "exportChatExample"
        card.accessibilityLabel = media
            ? "Example. Photos, Videos, Audio and Documents off. Stickers on. Export at the top right."
            : "Example. Choose the green Export chat row directly above Clear chat."
        let rows = media ? ["Choose media types", "Photos", "Videos", "Audio", "Documents", "Stickers"] : ["Export chat", "Clear chat"]
        for (index, text) in rows.enumerated() {
            if index == 1 {
                let divider = UIView()
                divider.backgroundColor = .separator
                divider.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
                card.addArrangedSubview(divider)
            }
            let caption = UILabel()
            caption.numberOfLines = 0
            caption.font = .preferredFont(forTextStyle: index == 0 || index == 5 ? .subheadline : .footnote)
            caption.adjustsFontForContentSizeCategory = true
            caption.text = text
            let line = UIStackView(arrangedSubviews: [caption])
            line.spacing = 8
            line.alignment = .center
            if !media {
                caption.textColor = index == 0 ? Self.guideGreen : .systemRed
                if index == 0 {
                    let pointer = UIImageView(image: UIImage(systemName: "hand.tap.fill"))
                    pointer.tintColor = Self.guideGreen
                    pointer.setContentHuggingPriority(.required, for: .horizontal)
                    line.addArrangedSubview(pointer)
                }
            } else if index == 0 {
                let export = UILabel()
                export.text = "Export"
                export.font = .preferredFont(forTextStyle: .footnote)
                export.adjustsFontForContentSizeCategory = true
                export.textColor = Self.guideGreen
                export.setContentHuggingPriority(.required, for: .horizontal)
                export.setContentCompressionResistancePriority(.required, for: .horizontal)
                line.addArrangedSubview(export)
            } else {
                let on = index == rows.count - 1
                let track = UIView()
                track.backgroundColor = on ? .systemGreen : .systemGray3
                track.layer.cornerRadius = 8
                let knob = UIView()
                knob.backgroundColor = .white
                knob.layer.cornerRadius = 6
                knob.translatesAutoresizingMaskIntoConstraints = false
                track.addSubview(knob)
                NSLayoutConstraint.activate([
                    track.widthAnchor.constraint(equalToConstant: 28),
                    track.heightAnchor.constraint(equalToConstant: 16),
                    knob.widthAnchor.constraint(equalToConstant: 12),
                    knob.heightAnchor.constraint(equalToConstant: 12),
                    knob.centerYAnchor.constraint(equalTo: track.centerYAnchor),
                    knob.centerXAnchor.constraint(equalTo: track.centerXAnchor, constant: on ? 6 : -6)
                ])
                line.addArrangedSubview(track)
            }
            card.addArrangedSubview(line)
        }
        return card
    }

    @objc private func playGuide() {
        guard presentedViewController == nil,
              let url = Bundle.main.url(forResource: "WhatsAppGuide", withExtension: "mp4") else { return }
        let controller = AVPlayerViewController()
        controller.player = AVPlayer(url: url)
        controller.modalPresentationStyle = .fullScreen
        controller.allowsPictureInPicturePlayback = false
        present(controller, animated: true) { [weak controller] in
            controller?.player?.play()
        }
    }

    @objc private func openWhatsApp() {
        guard let url = URL(string: "whatsapp://") else { return }
        openButton.isEnabled = false
        launch(url) { [weak self] opened in
            guard let self else { return }
            self.openButton.isEnabled = true
            if opened { self.dismiss(animated: false) }
            else {
                self.fallback.text = "Couldn’t open WhatsApp. Open it manually or use a saved export below."
                self.fallback.isHidden = false
                self.view.subviews.compactMap { $0 as? UIScrollView }.first?.setContentOffset(.zero, animated: true)
                UIAccessibility.post(notification: .announcement, argument: self.fallback.text)
            }
        }
    }

    @objc private func cancel() { dismiss(animated: true) }
    @objc private func useSaved() { dismiss(animated: true, completion: savedExport) }
}
