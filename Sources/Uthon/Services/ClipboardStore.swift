import AppKit
import ImageIO

/// Recently copied text and images. Text you pin is kept (even after restarting);
/// everything else lives in memory only. Items marked as passwords are skipped.
final class ClipboardStore: ObservableObject {
    static let shared = ClipboardStore()

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let text: String
        /// A small picture to show (at most 400 px); the full image is kept compressed below.
        let image: NSImage?
        let date: Date
        var pinned = false
        /// The copied image as the app gave it (PNG or TIFF bytes), for copying it back
        /// unchanged. Kept compressed: a decoded Retina screenshot takes tens of MB.
        var imageData: Data? = nil
        var imageType: NSPasteboard.PasteboardType? = nil

        var isImage: Bool { image != nil }

        static func == (a: Item, b: Item) -> Bool { a.id == b.id && a.pinned == b.pinned }
    }

    @Published private(set) var items: [Item] = []
    private var lastChange = NSPasteboard.general.changeCount
    private var timer: Timer?
    private static let skipTypes: Set<String> = [
        "org.nspasteboard.ConcealedType",
        "org.nspasteboard.TransientType",
        "com.agilebits.onepassword",
    ]

    func start() {
        guard timer == nil else { return }
        items = UserLibrary.shared.pinnedClips.map { Item(text: $0, image: nil, date: Date(), pinned: true) }
        let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.6 * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func poll() {
        if ScreenState.resting { return }   // displays asleep or user switched out
        let board = NSPasteboard.general
        guard board.changeCount != lastChange else { return }
        lastChange = board.changeCount
        guard AppSettings.shared.clipboardEnabled else { return }
        let types = Set((board.types ?? []).map(\.rawValue))
        guard types.isDisjoint(with: Self.skipTypes) else { return }

        if let text = board.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let wasPinned = items.contains { $0.text == text && $0.pinned }
            items.removeAll { $0.text == text && !$0.isImage }
            insert(Item(text: text, image: nil, date: Date(), pinned: wasPinned))
            SmartClip.didCopy(text)
        } else if UserLibrary.shared.clipboardImages,
                  case let (data, type)? = Self.imageData(on: board),
                  case let (thumb, size)? = Self.thumbnail(of: data) {
            insert(Item(text: "Image \(Int(size.width))×\(Int(size.height))", image: thumb, date: Date(),
                        imageData: data, imageType: type))
        }
    }

    /// The image on the clipboard as bytes, in the first format we can keep.
    private static func imageData(on board: NSPasteboard) -> (Data, NSPasteboard.PasteboardType)? {
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = board.data(forType: type), !data.isEmpty { return (data, type) }
        }
        return nil
    }

    /// A small picture for the list, without decoding the whole image, and its full size.
    static func thumbnail(of data: Data, maxPixels: Int = 400) -> (NSImage, CGSize)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
        let height = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary) else { return nil }
        let full = CGSize(width: width > 0 ? width : Double(cg.width), height: height > 0 ? height : Double(cg.height))
        return (NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2)), full)
    }

    private func insert(_ item: Item) {
        items.insert(item, at: 0)
        sortPinnedFirst()
        trim()
    }

    private func sortPinnedFirst() {
        let pinned = items.filter(\.pinned)
        let rest = items.filter { !$0.pinned }
        items = pinned + rest
    }

    private func trim() {
        let limit = max(5, UserLibrary.shared.clipboardLimit)
        var unpinned = 0
        items = items.filter { item in
            if item.pinned { return true }
            unpinned += 1
            return unpinned <= limit
        }
    }

    /// Used only by tests and the screenshot tour.
    func debugAdd(_ text: String) {
        insert(Item(text: text, image: nil, date: Date()))
    }

    func copy(_ item: Item) {
        let board = NSPasteboard.general
        board.clearContents()
        if let data = item.imageData, let type = item.imageType {
            board.setData(data, forType: type)
        } else if let image = item.image {
            board.writeObjects([image])
        } else {
            board.setString(item.text, forType: .string)
        }
        // Our own copy is not a new item: no duplicate, no reordering, no Smart Clip pop-up.
        lastChange = board.changeCount
    }

    func togglePin(_ item: Item) {
        guard !item.isImage, let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].pinned.toggle()
        sortPinnedFirst()
        UserLibrary.shared.pinnedClips = items.filter(\.pinned).map(\.text)
    }

    func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
        UserLibrary.shared.pinnedClips = items.filter(\.pinned).map(\.text)
    }

    /// Clears everything except pinned items.
    func clear() {
        items.removeAll { !$0.pinned }
    }
}

/// A single scratch note that is always one hover away.
final class NotesStore: ObservableObject {
    static let shared = NotesStore()
    private let key = "quickNote"

    @Published var text: String {
        didSet { UserDefaults.standard.set(text, forKey: key) }
    }

    private init() {
        text = UserDefaults.standard.string(forKey: key) ?? ""
    }
}
