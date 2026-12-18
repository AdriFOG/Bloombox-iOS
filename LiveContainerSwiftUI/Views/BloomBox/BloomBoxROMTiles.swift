import ImageIO
import SwiftUI
import UIKit

struct BloomBoxROMTiles {
    typealias Game = BloomBoxRPGGameLibrary.Game
    var games: [Game] = []
    var icons: [String: UIImage] = [:]
    var open: (Game) -> Void = { _ in }
    var requestRemoval: (Game) -> Void = { _ in }

    func game(for key: String) -> Game? {
        games.first { Self.key($0) == key }
    }

    static func key(_ game: Game) -> String {
        (game.platform == .easyRPG ? "rom-easyrpg/" : "rom-retroarch/") + game.id
    }

    func matching(_ query: String) -> [Game] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? games : games.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }
}

struct BloomBoxROMRemovalAction: View {
    let game: BloomBoxROMGameLibrary.Game
    @Environment(\.bloomBoxROMTiles) private var romTiles

    var body: some View {
        Button(role: .destructive) { romTiles.requestRemoval(game) } label: {
            Label(communityText("Mover a papelera", "Move to Trash"), systemImage: "trash")
        }
    }
}

private struct BloomBoxROMTilesKey: EnvironmentKey {
    static let defaultValue = BloomBoxROMTiles()
}

extension EnvironmentValues {
    var bloomBoxROMTiles: BloomBoxROMTiles {
        get { self[BloomBoxROMTilesKey.self] }
        set { self[BloomBoxROMTilesKey.self] = newValue }
    }
}

struct BloomBoxROMIcon: View {
    let image: UIImage?
    let size: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().interpolation(.none).scaledToFit().padding(size * 0.10)
                    .background(Color.indigo.opacity(0.18))
            } else {
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.indigo.gradient)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24))
        .accessibilityHidden(true)
    }
}

/// Prepared off the UI thread. The index supplies only names from local ROM projects.
enum BloomBoxROMIconReader {
    static func thumbnails(documents: URL, games: [BloomBoxRPGGameLibrary.Game]) -> [String: Data] {
        var icons: [String: Data] = [:]
        let root = documents.resolvingSymlinksInPath().standardizedFileURL
            .appendingPathComponent("ROMs", isDirectory: true)
        for game in games where !game.iconNames.isEmpty {
            if Task.isCancelled || icons.count >= 192 { break }
            let parts = game.relativePath.components(separatedBy: "/").dropLast()
            let folder = parts.reduce(root) { $0.appendingPathComponent($1, isDirectory: true) }
            for name in game.iconNames {
                let file = folder.appendingPathComponent(name)
                guard file.resolvingSymlinksInPath().standardizedFileURL.path == file.standardizedFileURL.path,
                      file.path.hasPrefix(root.path + "/"),
                      let info = try? file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey]),
                      info.isSymbolicLink != true, info.isRegularFile == true,
                      let size = info.fileSize, (6...1_048_576).contains(size),
                      let input = try? FileHandle(forReadingFrom: file) else { continue }
                defer { try? input.close() }
                guard let data = try? input.read(upToCount: size + 1),
                      data.count == size, let icon = thumbnail(data) else { continue }
                icons[game.id] = icon
                break
            }
        }
        return icons
    }

    private static func thumbnail(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count >= 6, bytes.prefix(4).elementsEqual([0, 0, 1, 0]) else { return nil }
        let count = Int(bytes[4]) | Int(bytes[5]) << 8
        guard (1...64).contains(count), 6 + count * 16 <= bytes.count else { return nil }
        func u32(_ i: Int) -> Int {
            Int(bytes[i]) | Int(bytes[i + 1]) << 8 | Int(bytes[i + 2]) << 16 | Int(bytes[i + 3]) << 24
        }
        // ICOs may embed PNGs. Prefer the largest eligible frame.
        let entries = (0..<count).map { 6 + $0 * 16 }.sorted {
            let a = Int(bytes[$0] == 0 ? 256 : UInt16(bytes[$0])) * Int(bytes[$0 + 1] == 0 ? 256 : UInt16(bytes[$0 + 1]))
            let b = Int(bytes[$1] == 0 ? 256 : UInt16(bytes[$1])) * Int(bytes[$1 + 1] == 0 ? 256 : UInt16(bytes[$1 + 1]))
            return a > b
        }
        if let source = CGImageSourceCreateWithData(data as CFData, nil) {
            for entry in entries where (entry - 6) / 16 < CGImageSourceGetCount(source) {
                if let result = image(source, index: (entry - 6) / 16) { return result }
            }
        }
        for entry in entries {
            let offset = u32(entry + 12), length = u32(entry + 8)
            guard offset >= 6 + count * 16, offset <= bytes.count, length >= 8, length <= bytes.count - offset,
                  bytes[offset..<(offset + 8)].elementsEqual([137, 80, 78, 71, 13, 10, 26, 10]),
                  let source = CGImageSourceCreateWithData(data.subdata(in: offset..<(offset + length)) as CFData, nil),
                  let result = image(source, index: 0) else { continue }
            return result
        }
        return nil
    }

    private static func image(_ source: CGImageSource, index: Int) -> Data? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              (1...256).contains(width), (1...256).contains(height),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, index, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 96
              ] as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(output as CFMutableData, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(writer, thumbnail, nil)
        return CGImageDestinationFinalize(writer) ? output as Data : nil
    }
}
