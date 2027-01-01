import CoreImage
import Foundation
import ImageIO
import OSLog
import RawParserKit

/// Checks the installed decoder's capabilities without rendering sensor data.
nonisolated enum RAW9Support {
    /// Query the installed decoder so camera support follows macOS updates.
    @concurrent
    static func supportedSonyCameraModels() async -> [String] {
        Array(Set(CIRAWFilter.supportedCameraModels(with: .version9)
                .filter { $0.lowercased().hasPrefix("sony ") }))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func preferredVersion(in versions: [CIRAWDecoderVersion]) -> CIRAWDecoderVersion? {
        if versions.contains(.version9) {
            return .version9
        }
        if versions.contains(.version9DNG) {
            return .version9DNG
        }
        return nil
    }

    /// Map a displayed top-left point into the RAW filter's unrotated coordinates.
    static func neutralLocation(normalizedPoint: CGPoint, extent: CGRect, orientation: CGImagePropertyOrientation) -> CGPoint {
        let image = CIImage.empty().cropped(to: extent)
        let transform = image.orientationTransform(forExifOrientation: Int32(orientation.rawValue))
        let displayedExtent = extent.applying(transform)
        let displayedPoint = CGPoint(
            x: displayedExtent.minX + normalizedPoint.x * max(0, displayedExtent.width - 1),
            y: displayedExtent.minY + (1 - normalizedPoint.y) * max(0, displayedExtent.height - 1),
        )
        let point = displayedPoint.applying(transform.inverted())
        return CGPoint(x: min(extent.maxX - 1, max(extent.minX, point.x)),
                       y: min(extent.maxY - 1, max(extent.minY, point.y)))
    }

    @concurrent
    static func isSupported(for url: URL) async -> Bool {
        supportsDecoder(for: url)
    }

    /// Synchronous capability probe for callers already performing background discovery.
    static func supportsDecoder(for url: URL) -> Bool {
        guard !Task.isCancelled, !SupportedFileType.isRenderedImage(url) else { return false }
        return autoreleasepool {
            guard let filter = CIRAWFilter(imageURL: url) else { return false }
            return preferredVersion(in: filter.supportedDecoderVersions) != nil
        }
    }
}

/// Shared preview and export adjustments; zero offsets and nil white balance preserve camera defaults.
nonisolated struct RAW9Adjustments: Equatable, Sendable, Codable {
    var exposure: Double = 0
    var noiseReduction: Double = 0
    var sharpness: Double = 0
    var contrast: Double = 0
    var temperature: Double?
    var tint: Double?
    var crop: RAW9Crop?
    /// Degrees; nil preserves legacy sidecars and the original geometry.
    var straightenAngle: Double?
    var shadowBoost: Double?
    var globalToneMap: Double?
    /// The earlier contrast, a multiplier in linear light that crushes shadows. Still rendered,
    /// so photos edited with it keep their look; the slider now sets `toneContrast`.
    var overallContrast: Double?
    var saturation: Double?
    var vibrance: Double?
    // Native decoder controls; nil keeps the decoder's default for the photo.
    var localToneMap: Double?
    var highlightRecovery: Bool?
    var colorNoiseReduction: Double?
    var detail: Double?
    var moireReduction: Double?
    var despeckle: Double?
    var lensCorrection: Bool?
    var gamutMapping: Bool?
    /// Contrast as a curve around middle gray, -1...1; nil is neutral.
    var toneContrast: Double?
}

/// Shared Core Image geometry for the crop draft, developed previews, and exports.
nonisolated enum RAW9Straightening {
    private static let context = CIContext()

    static func apply(to image: CIImage, degrees: Double) -> CIImage {
        guard degrees != 0 else { return image }
        return image.applyingFilter("CIStraightenFilter", parameters: [
            kCIInputAngleKey: degrees * .pi / 180
        ])
    }

    @concurrent
    static func preview(image: CGImage, degrees: Double) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        guard degrees != 0 else { return image }
        let output = apply(to: CIImage(cgImage: image), degrees: degrees)
        return context.createCGImage(output, from: output.extent)
    }

    static func displayedPoint(_ point: CGPoint, imageSize: CGSize, degrees: Double) -> CGPoint {
        guard degrees != 0, imageSize.width > 0, imageSize.height > 0 else { return point }
        let angle = degrees * .pi / 180
        let c = cos(angle)
        let s = sin(angle)
        let width = Double(imageSize.width)
        let height = Double(imageSize.height)
        let scale = max(abs(c) + abs(s) * height / width, abs(c) + abs(s) * width / height)
        let x = (Double(point.x) - 0.5) * width
        let y = (0.5 - Double(point.y)) * height
        return CGPoint(x: scale * (c * x - s * y) / width + 0.5,
                       y: 0.5 - scale * (s * x + c * y) / height)
    }

    /// Undo the filter's centered rotation and fill scale for the white balance picker.
    static func sourcePoint(_ point: CGPoint, imageSize: CGSize, degrees: Double) -> CGPoint {
        guard degrees != 0, imageSize.width > 0, imageSize.height > 0 else { return point }
        let angle = degrees * .pi / 180
        let c = cos(angle)
        let s = sin(angle)
        let width = Double(imageSize.width)
        let height = Double(imageSize.height)
        let scale = max(abs(c) + abs(s) * height / width, abs(c) + abs(s) * width / height)
        let x = (Double(point.x) - 0.5) * width / scale
        let y = (0.5 - Double(point.y)) * height / scale
        return CGPoint(x: (c * x + s * y) / width + 0.5,
                       y: 0.5 - (-s * x + c * y) / height)
    }
}

/// Normalized coordinates in the oriented image, measured from the top left.
nonisolated struct RAW9Crop: Codable, Equatable, Sendable {
    var x: Double = 0
    var y: Double = 0
    var width: Double = 1
    var height: Double = 1
    var aspectRatio: Double?

    var isValid: Bool {
        [x, y, width, height].allSatisfy(\.isFinite)
            && x >= 0 && y >= 0 && width > 0 && height > 0
            && x + width <= 1.000001 && y + height <= 1.000001
            && (aspectRatio.map { $0.isFinite && $0 > 0 } ?? true)
    }

    func rect(in extent: CGRect) -> CGRect {
        CGRect(x: extent.minX + x * extent.width,
               y: extent.minY + (1 - y - height) * extent.height,
               width: width * extent.width, height: height * extent.height)
            .integral.intersection(extent)
    }
}

nonisolated struct RAW9ToneDefaults: Sendable {
    var shadowBoost: Double = 1
    var globalToneMap: Double = 1
    var noiseReduction: Double = 0
    var sharpness: Double = 0
    var detailContrast: Double = 0
    var localToneMap: Double = 0
    var highlightRecovery = false
    var colorNoiseReduction: Double = 0
    var detail: Double = 0
    var moireReduction: Double = 0
    var despeckle: Double = 0
    var lensCorrection = false
    var gamutMapping = true
    /// False until read from a decoder, so the panel does not report missing support early.
    var isLoaded = false
    var isLocalToneMapSupported = false
    var isHighlightRecoverySupported = false
    var isColorNoiseReductionSupported = false
    var isDetailSupported = false
    var isMoireReductionSupported = false
    var isDespeckleSupported = false
    var isLensCorrectionSupported = false
}

/// Contrast on gamma-encoded sRGB values, where equal steps look equal. Black, middle gray
/// and white stay put, and the curve never falls, so no tone is pushed to black.
nonisolated enum RAW9ContrastCurve {
    private static let sampleCount = 256

    static func value(_ x: Double, amount: Double) -> Double {
        let smooth = x * x * (3 - 2 * x)
        return x + min(1, max(-1, amount)) * (smooth - x)
    }

    /// Runs last: it works within the sRGB range that previews and exports use.
    static func apply(to image: CIImage, amount: Double) -> CIImage {
        let samples = (0 ..< sampleCount).flatMap { index in
            let y = Float(value(Double(index) / Double(sampleCount - 1), amount: amount))
            return [y, y, y]
        }
        return image.applyingFilter("CIColorCurves", parameters: [
            "inputCurvesData": samples.withUnsafeBufferPointer { Data(buffer: $0) },
            "inputCurvesDomain": CIVector(x: 0, y: 1),
            "inputColorSpace": CGColorSpace(name: CGColorSpace.sRGB)!
        ])
    }
}

/// Keeps the filter and its intermediate render cache off the main actor.
actor RAW9PreviewRenderer {
    static let zoom = RAW9PreviewRenderer(cacheByteLimit: 512 * 1024 * 1024)

    /// Retain completed pixels, rather than relying on a single filter's intermediate cache.
    private var previews: RAW9RenderedPreviewCache

    init(cacheByteLimit: Int = 0) {
        previews = RAW9RenderedPreviewCache(byteLimit: cacheByteLimit)
    }

    func clearPreviewCache() {
        previews.removeAll()
        filter = nil
        sourceURL = nil
        context.clearCaches()
    }

    private var sourceURL: URL?
    private var sourceRevision: RAW9RenderedPreviewCache.Key?
    private var filter: CIRAWFilter?
    private var nativeSize: CGSize = .zero
    private lazy var context = CIContext(options: [.cacheIntermediates: true])
    private var defaultTemperature: Float = 6500
    private var defaultTint: Float = 0
    private var toneDefaults = RAW9ToneDefaults()
    private var defaults: (noise: Float, sharpness: Float, contrast: Float) = (0, 0, 0)

    /// Uses a separate filter so sampling cannot change the preview's cached defaults.
    func whiteBalance(url: URL, normalizedPoint: CGPoint? = nil) throws -> (temperature: Double, tint: Double) {
        try Task.checkCancellation()
        guard let sample = CIRAWFilter(imageURL: url),
              let version = RAW9Support.preferredVersion(in: sample.supportedDecoderVersions)
        else { throw CocoaError(.fileReadUnsupportedScheme) }
        sample.decoderVersion = version
        if let point = normalizedPoint {
            let orientation = sample.orientation
            sample.orientation = .up
            guard let extent = sample.outputImage?.extent else { throw CocoaError(.fileReadUnknown) }
            sample.neutralLocation = RAW9Support.neutralLocation(
                normalizedPoint: point, extent: extent, orientation: orientation,
            )
        }
        let temperature = Double(sample.neutralTemperature)
        let tint = Double(sample.neutralTint)
        guard temperature.isFinite, tint.isFinite else { throw CocoaError(.fileReadCorruptFile) }
        return (min(50000, max(2000, temperature)), min(150, max(-150, tint)))
    }

    func toneSettings(url: URL) throws -> RAW9ToneDefaults {
        guard let sample = CIRAWFilter(imageURL: url),
              let version = RAW9Support.preferredVersion(in: sample.supportedDecoderVersions)
        else { throw CocoaError(.fileReadUnsupportedScheme) }
        sample.decoderVersion = version
        return Self.toneSettings(filter: sample)
    }

    private static func toneSettings(filter: CIRAWFilter) -> RAW9ToneDefaults {
        RAW9ToneDefaults(shadowBoost: Double(filter.boostShadowAmount),
                         globalToneMap: Double(filter.boostAmount),
                         noiseReduction: Double(filter.luminanceNoiseReductionAmount),
                         sharpness: Double(filter.sharpnessAmount),
                         detailContrast: Double(filter.contrastAmount),
                         localToneMap: Double(filter.localToneMapAmount),
                         highlightRecovery: filter.isHighlightRecoveryEnabled,
                         colorNoiseReduction: Double(filter.colorNoiseReductionAmount),
                         detail: Double(filter.detailAmount),
                         moireReduction: Double(filter.moireReductionAmount),
                         despeckle: Double(filter.despeckleAmount),
                         lensCorrection: filter.isLensCorrectionEnabled,
                         gamutMapping: filter.isGamutMappingEnabled,
                         isLoaded: true,
                         isLocalToneMapSupported: filter.isLocalToneMapSupported,
                         isHighlightRecoverySupported: filter.isHighlightRecoverySupported,
                         isColorNoiseReductionSupported: filter.isColorNoiseReductionSupported,
                         isDetailSupported: filter.isDetailSupported,
                         isMoireReductionSupported: filter.isMoireReductionSupported,
                         isDespeckleSupported: filter.isDespeckleSupported,
                         isLensCorrectionSupported: filter.isLensCorrectionSupported)
    }

    nonisolated static func previewScale(nativeSize: CGSize, maximumDimension: CGFloat?) -> Float {
        guard let maximumDimension, maximumDimension > 0 else { return 1 }
        return Float(min(1, maximumDimension / max(1, nativeSize.width, nativeSize.height)))
    }

    private var lastPreviewIsReduced = false

    func renderWithDecodeStatus(url: URL, adjustments: RAW9Adjustments, bitDepth: RAWPreviewBitDepth,
                                maximumDimension: CGFloat?) throws -> (image: CGImage, isReduced: Bool) {
        let image = try render(url: url, adjustments: adjustments, bitDepth: bitDepth, maximumDimension: maximumDimension)
        return (image, lastPreviewIsReduced)
    }

    func render(url: URL, adjustments: RAW9Adjustments, bitDepth: RAWPreviewBitDepth = .eightBit,
                maximumDimension: CGFloat? = nil) throws -> CGImage {
        // Core Image creates autoreleased render resources on the actor's worker thread.
        try autoreleasepool {
            try renderPreview(url: url, adjustments: adjustments, bitDepth: bitDepth, maximumDimension: maximumDimension)
        }
    }

    private func renderPreview(url: URL, adjustments: RAW9Adjustments, bitDepth: RAWPreviewBitDepth,
                               maximumDimension: CGFloat?) throws -> CGImage {
        let diagnostic = BrowserPerformance.begin("preview.raw9Render", url,
                                                  details: ["maximum_dimension": maximumDimension.map { String(Int($0)) } ?? "native"])
        defer { diagnostic?.end(Task.isCancelled ? "cancelled" : "finished") }
        try Task.checkCancellation()
        let key = try RAW9RenderedPreviewCache.Key(url: url, adjustments: adjustments,
                                                   bitDepth: bitDepth, maximumDimension: maximumDimension)
        if let image = previews.image(for: key) {
            Logger.process.debugMessageOnly("RAW 9 preview cache hit: \(url.lastPathComponent)")
            lastPreviewIsReduced = previews.isReduced(for: key)
            return image
        }
        Logger.process.debugMessageOnly("RAW 9 preview cache miss; rendering: \(url.lastPathComponent)")
        let started = ContinuousClock.now
        if sourceURL != url || sourceRevision?.fileSize != key.fileSize
            || sourceRevision?.modificationDate != key.modificationDate {
            filter = nil
            sourceURL = nil
            // Intermediates accelerate edits to one photo; discard the previous source's graph.
            context.clearCaches()
            guard let loaded = CIRAWFilter(imageURL: url),
                  let version = RAW9Support.preferredVersion(in: loaded.supportedDecoderVersions)
            else { throw CocoaError(.fileReadUnsupportedScheme) }
            loaded.decoderVersion = version
            nativeSize = loaded.nativeSize
            BrowserPerformance.event("preview.raw9Source", fields: ["path": url.path,
                                                                    "native_width": nativeSize.width, "native_height": nativeSize.height])
            defaults = (loaded.luminanceNoiseReductionAmount, loaded.sharpnessAmount, loaded.contrastAmount)
            defaultTemperature = loaded.neutralTemperature
            defaultTint = loaded.neutralTint
            toneDefaults = Self.toneSettings(filter: loaded)
            filter = loaded
            sourceURL = url
            sourceRevision = key
        }
        guard let filter else { throw CocoaError(.fileReadUnknown) }
        filter.neutralTemperature = adjustments.temperature.map(Float.init) ?? defaultTemperature
        filter.neutralTint = adjustments.tint.map(Float.init) ?? defaultTint
        filter.exposure = Float(adjustments.exposure)
        filter.boostAmount = Float(adjustments.globalToneMap ?? toneDefaults.globalToneMap)
        filter.boostShadowAmount = Float(adjustments.shadowBoost ?? toneDefaults.shadowBoost)
        // Preserve enough source pixels for a cropped fit preview. Native zoom and export use scale 1.
        let cropFraction = adjustments.crop.map { min($0.width, $0.height) } ?? 1
        let sourceDimension = maximumDimension.map { $0 / CGFloat(max(0.001, cropFraction)) }
        let decodeScale = Self.previewScale(nativeSize: nativeSize, maximumDimension: sourceDimension)
        filter.scaleFactor = decodeScale
        filter.luminanceNoiseReductionAmount = min(1, max(0, defaults.noise + Float(adjustments.noiseReduction)))
        filter.sharpnessAmount = min(1, max(0, defaults.sharpness + Float(adjustments.sharpness)))
        filter.contrastAmount = min(1, max(0, defaults.contrast + Float(adjustments.contrast)))
        Self.applyDecoderOptions(to: filter, adjustments: adjustments, defaults: toneDefaults)
        // Finish the expensive RAW render on this actor. A deferred CGImage can
        // perform that work when SwiftUI draws it, blocking the main thread.
        guard var output = filter.outputImage else { throw CocoaError(.fileReadUnknown) }
        output = Self.applyColorAdjustments(to: output, adjustments: adjustments)
        output = RAW9Straightening.apply(to: output, degrees: adjustments.straightenAngle ?? 0)
        if let crop = adjustments.crop {
            guard crop.isValid else { throw CocoaError(.fileReadCorruptFile) }
            output = output.cropped(to: crop.rect(in: output.extent))
        }
        guard let image = context.createCGImage(
            output, from: output.extent, format: bitDepth == .eightBit ? .RGBA8 : .RGBAh,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            deferred: false,
        )
        else { throw CocoaError(.fileReadUnknown) }
        try Task.checkCancellation()
        lastPreviewIsReduced = decodeScale < 1
        previews.insert(image, for: key, isReduced: lastPreviewIsReduced)
        Logger.process.debugMessageOnly("RAW 9 render completed: \(url.lastPathComponent), \(started.duration(to: .now)), cached bytes: \(previews.byteCount)")
        return image
    }

    /// The filter is reused across renders, so a nil adjustment restores the photo's default.
    /// Unsupported properties are left untouched rather than set to values the decoder ignores.
    private static func applyDecoderOptions(to filter: CIRAWFilter, adjustments: RAW9Adjustments, defaults: RAW9ToneDefaults) {
        func amount(_ value: Double?, _ fallback: Double) -> Float {
            Float(min(1, max(0, value ?? fallback)))
        }
        if defaults.isLocalToneMapSupported {
            filter.localToneMapAmount = amount(adjustments.localToneMap, defaults.localToneMap)
        }
        if defaults.isHighlightRecoverySupported {
            filter.isHighlightRecoveryEnabled = adjustments.highlightRecovery ?? defaults.highlightRecovery
        }
        if defaults.isColorNoiseReductionSupported {
            filter.colorNoiseReductionAmount = amount(adjustments.colorNoiseReduction, defaults.colorNoiseReduction)
        }
        if defaults.isDetailSupported {
            filter.detailAmount = amount(adjustments.detail, defaults.detail)
        }
        if defaults.isMoireReductionSupported {
            filter.moireReductionAmount = amount(adjustments.moireReduction, defaults.moireReduction)
        }
        if defaults.isDespeckleSupported {
            filter.despeckleAmount = amount(adjustments.despeckle, defaults.despeckle)
        }
        if defaults.isLensCorrectionSupported {
            filter.isLensCorrectionEnabled = adjustments.lensCorrection ?? defaults.lensCorrection
        }
        filter.isGamutMappingEnabled = adjustments.gamutMapping ?? defaults.gamutMapping
    }

    nonisolated static func applyColorAdjustments(to image: CIImage, adjustments: RAW9Adjustments) -> CIImage {
        var output = image
        if (adjustments.overallContrast ?? 1) != 1 || (adjustments.saturation ?? 1) != 1 {
            output = output.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: adjustments.overallContrast ?? 1,
                kCIInputSaturationKey: adjustments.saturation ?? 1
            ])
        }
        if let vibrance = adjustments.vibrance, vibrance != 0 {
            output = output.applyingFilter("CIVibrance", parameters: ["inputAmount": vibrance])
        }
        if let contrast = adjustments.toneContrast, contrast != 0 {
            output = RAW9ContrastCurve.apply(to: output, amount: contrast)
        }
        return output
    }

    /// Copy capture metadata, replacing geometry that no longer describes the rendered pixels.
    nonisolated static func exportProperties(sourceURL: URL?, image: CGImage) -> [String: Any] {
        var properties: [String: Any] = [:]
        if let sourceURL, let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
           let original = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] {
            for key in [kCGImagePropertyExifDictionary, kCGImagePropertyExifAuxDictionary,
                        kCGImagePropertyTIFFDictionary, kCGImagePropertyGPSDictionary,
                        kCGImagePropertyIPTCDictionary] {
                properties[key as String] = original[key as String]
            }
        }
        var exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        exif[kCGImagePropertyExifColorSpace as String] = 1 // Export pixels are sRGB.
        exif[kCGImagePropertyExifPixelXDimension as String] = image.width
        exif[kCGImagePropertyExifPixelYDimension as String] = image.height
        // A source MakerNote can contain offsets and RAW-specific geometry.
        exif.removeValue(forKey: kCGImagePropertyExifMakerNote as String)
        properties[kCGImagePropertyExifDictionary as String] = exif
        var tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        let retainedTIFFKeys = [kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel,
                                kCGImagePropertyTIFFSoftware, kCGImagePropertyTIFFDateTime,
                                kCGImagePropertyTIFFArtist, kCGImagePropertyTIFFCopyright,
                                kCGImagePropertyTIFFImageDescription].map { $0 as String }
        tiff = tiff.filter { retainedTIFFKeys.contains($0.key) }
        tiff[kCGImagePropertyTIFFOrientation as String] = 1
        properties[kCGImagePropertyTIFFDictionary as String] = tiff
        properties[kCGImagePropertyOrientation as String] = 1
        properties[kCGImagePropertyPixelWidth as String] = image.width
        properties[kCGImagePropertyPixelHeight as String] = image.height
        return properties
    }

    /// ImageIO supplies the writable formats installed on this Mac.
    nonisolated static var exportTypes: [String] {
        (CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []).sorted()
    }

    func export(url: URL, adjustments: RAW9Adjustments, destination: URL, type: String, heif10: Bool = false) throws {
        let image = try render(url: url, adjustments: adjustments, bitDepth: .sixteenBit)
        try writeExport(image: image, destination: destination, type: type, heif10: heif10, sourceURL: url)
    }

    func writeExport(image: CGImage, destination: URL, type: String, heif10: Bool = false, sourceURL: URL? = nil) throws {
        try Task.checkCancellation()
        var properties = Self.exportProperties(sourceURL: sourceURL, image: image)
        let ciImage = CIImage(cgImage: image).settingProperties(properties)
        let highDepth = type == "public.png" || type == "public.tiff"
        guard let encodedImage = context.createCGImage(ciImage, from: ciImage.extent,
                                                       format: highDepth ? .RGBA16 : .RGBA8,
                                                       colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        else { throw CocoaError(.fileWriteUnknown) }
        // A save-panel grant covers the destination, not arbitrary siblings.
        // Foundation chooses a writable staging directory on the same volume.
        let stagingDirectory = try FileManager.default.url(
            for: .itemReplacementDirectory, in: .userDomainMask,
            appropriateFor: destination, create: true,
        )
        let temporary = stagingDirectory.appendingPathComponent(destination.lastPathComponent)
        defer { try? FileManager.default.removeItem(at: stagingDirectory) }
        if type == "com.ilm.openexr-image" {
            try context.writeOpenEXRRepresentation(of: ciImage, to: temporary, options: [:])
        } else if heif10 {
            try context.writeHEIF10Representation(of: ciImage, to: temporary,
                                                  colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                  options: [:])
        } else {
            guard let writer = CGImageDestinationCreateWithURL(temporary as CFURL, type as CFString, 1, nil)
            else { throw CocoaError(.fileWriteUnknown) }
            properties[kCGImageDestinationLossyCompressionQuality as String] = 1.0
            CGImageDestinationAddImage(writer, encodedImage, properties as CFDictionary)
            guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
        }
        // Cancelled encodes discard staging and leave an existing destination intact.
        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: destination)
        }
    }
}

/// An app-specific sidecar, separate from XMP used by other photo editors.
actor RAW9SidecarStore {
    private struct Document: Codable {
        var version: Int = 1
        var adjustments: RAW9Adjustments
    }

    nonisolated static func sidecarURL(for rawURL: URL) -> URL {
        rawURL.appendingPathExtension("rawcull-raw9.json")
    }

    func load(for rawURL: URL) throws -> RAW9Adjustments? {
        let url = Self.sidecarURL(for: rawURL)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        let document = try JSONDecoder().decode(Document.self, from: data)
        guard document.version == 1, Self.isValid(document.adjustments) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return document.adjustments
    }

    func save(_ adjustments: RAW9Adjustments, for rawURL: URL) throws {
        guard Self.isValid(adjustments) else { throw CocoaError(.fileWriteInvalidFileName) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(Document(adjustments: adjustments))
        try data.write(to: Self.sidecarURL(for: rawURL), options: .atomic)
    }

    private nonisolated static func isValid(_ value: RAW9Adjustments) -> Bool {
        (value.overallContrast.map { $0.isFinite && (0 ... 2).contains($0) } ?? true)
            && (value.toneContrast.map { $0.isFinite && (-1 ... 1).contains($0) } ?? true)
            && (value.saturation.map { $0.isFinite && (0 ... 2).contains($0) } ?? true)
            && (value.vibrance.map { $0.isFinite && (-1 ... 1).contains($0) } ?? true)
            && (value.straightenAngle.map { $0.isFinite && (-15 ... 15).contains($0) } ?? true)
            && (value.crop.map(\.isValid) ?? true)
            && (value.temperature.map { $0.isFinite && (2000 ... 50000).contains($0) } ?? true)
            && (value.tint.map { $0.isFinite && (-150 ... 150).contains($0) } ?? true)
            && (value.shadowBoost.map { $0.isFinite && (0 ... 2).contains($0) } ?? true)
            && (value.globalToneMap.map { $0.isFinite && (0 ... 1).contains($0) } ?? true)
            && [value.localToneMap, value.colorNoiseReduction, value.detail, value.moireReduction, value.despeckle]
            .allSatisfy { $0.map { $0.isFinite && (0 ... 1).contains($0) } ?? true }
            && value.exposure.isFinite && (-5 ... 5).contains(value.exposure)
            && value.noiseReduction.isFinite && (-1 ... 1).contains(value.noiseReduction)
            && value.sharpness.isFinite && (-1 ... 1).contains(value.sharpness)
            && value.contrast.isFinite && (-1 ... 1).contains(value.contrast)
    }
}

/// Lossless, byte-bounded LRU cache. Owned exclusively by the preview renderer actor.
nonisolated struct RAW9RenderedPreviewCache {
    struct Key: Equatable {
        let url: URL
        let fileSize: Int
        let modificationDate: Date
        // Used by synthesized Equatable to distinguish rendered preview cache keys.
        // periphery:ignore
        let adjustments: RAW9Adjustments
        // Used by synthesized Equatable to distinguish rendered preview cache keys.
        // periphery:ignore
        let bitDepth: RAWPreviewBitDepth
        // Used by synthesized Equatable to distinguish rendered preview cache keys.
        // periphery:ignore
        let maximumDimension: CGFloat?

        init(url: URL, adjustments: RAW9Adjustments, bitDepth: RAWPreviewBitDepth,
             maximumDimension: CGFloat? = nil) throws {
            self.url = url.standardizedFileURL
            let values = try self.url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            guard let fileSize = values.fileSize, let modificationDate = values.contentModificationDate else {
                throw CocoaError(.fileReadUnknown)
            }
            self.fileSize = fileSize
            self.modificationDate = modificationDate
            self.adjustments = adjustments
            self.bitDepth = bitDepth
            self.maximumDimension = maximumDimension
        }
    }

    private struct Entry {
        let key: Key
        let image: CGImage
        let isReduced: Bool
        var cost: Int {
            image.bytesPerRow * image.height
        }
    }

    let byteLimit: Int
    private var entries: [Entry] = []
    private(set) var byteCount = 0

    mutating func image(for key: Key) -> CGImage? {
        guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
        let entry = entries.remove(at: index)
        entries.append(entry)
        return entry.image
    }

    func isReduced(for key: Key) -> Bool {
        entries.first(where: { $0.key == key })?.isReduced ?? false
    }

    mutating func insert(_ image: CGImage, for key: Key, isReduced: Bool = false) {
        let entry = Entry(key: key, image: image, isReduced: isReduced)
        guard entry.cost <= byteLimit else { return }
        // Retain one adjustment version per source to avoid filling the cache while dragging a slider.
        for index in entries.indices.reversed() where entries[index].key.url == key.url {
            byteCount -= entries.remove(at: index).cost
        }
        while byteCount + entry.cost > byteLimit, !entries.isEmpty {
            byteCount -= entries.removeFirst().cost
        }
        entries.append(entry)
        byteCount += entry.cost
    }

    mutating func removeAll() {
        entries.removeAll()
        byteCount = 0
    }
}
