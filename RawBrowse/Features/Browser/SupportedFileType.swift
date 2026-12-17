import Foundation

enum SupportedFileType: String, CaseIterable {
    case arw
    case nef
    case jpeg, jpg
    case png
    case tif, tiff
    case heic, heif

    nonisolated static let renderedImageExtensions: Set<String> = [
        SupportedFileType.jpeg.rawValue,
        SupportedFileType.jpg.rawValue,
        SupportedFileType.png.rawValue,
        SupportedFileType.tif.rawValue,
        SupportedFileType.tiff.rawValue,
        SupportedFileType.heic.rawValue,
        SupportedFileType.heif.rawValue,
    ]

    nonisolated static func isRenderedImage(_ url: URL) -> Bool {
        renderedImageExtensions.contains(url.pathExtension.lowercased())
    }
}
