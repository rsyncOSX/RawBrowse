import CoreGraphics
import Foundation
import ImageIO
@testable import RawBrowse
import Testing
import UniformTypeIdentifiers

@Suite("Read-only XMP ratings")
struct XMPRatingReaderTests {
    private func sidecar(rating: String, prefix: String = "xmp", quote: String = "\"") -> Data {
        Data("""
        <?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about="" xmlns:\(prefix)=\(quote)http://ns.adobe.com/xap/1.0/\(quote) \(prefix):Rating="\(rating)"/>
         </rdf:RDF>
        </x:xmpmeta>
        <?xpacket end="w"?>
        """.utf8)
    }

    private func folder() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func `parses ratings in range and rejects others`() {
        #expect(XMPRatingReader.parseRating("3") == 3)
        #expect(XMPRatingReader.parseRating(" 4.0 ") == 4)
        #expect(XMPRatingReader.parseRating("-1") == -1)
        #expect(XMPRatingReader.parseRating("0") == 0)
        #expect(XMPRatingReader.parseRating("6") == nil)
        #expect(XMPRatingReader.parseRating("2.5") == nil)
        #expect(XMPRatingReader.parseRating("0x3") == nil)
        #expect(XMPRatingReader.parseRating("") == nil)
    }

    @Test func `reads rating by namespace with any prefix and single quotes`() {
        #expect(XMPRatingReader.rating(inXMP: sidecar(rating: "5")) == 5)
        #expect(XMPRatingReader.rating(inXMP: sidecar(rating: "2", prefix: "xap")) == 2)
        #expect(XMPRatingReader.rating(inXMP: sidecar(rating: "-1", quote: "'")) == -1)
        #expect(XMPRatingReader.rating(inXMP: Data("not xml".utf8)) == nil)
    }

    @Test func `RAW reads replace and append extension sidecars without writing`() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let raw = root.appending(path: "DSC1.ARW")
        try Data("raw".utf8).write(to: raw)

        #expect(await XMPRatingReader.rating(for: raw) == nil)

        let darktable = root.appending(path: "DSC1.ARW.xmp")
        let bytes = sidecar(rating: "3")
        try bytes.write(to: darktable)
        #expect(await XMPRatingReader.rating(for: raw)
            == XMPRatingInfo(value: 3, source: .sidecar(fileName: "DSC1.ARW.xmp")))
        #expect(try Data(contentsOf: darktable) == bytes)

        // The most recently modified sidecar wins when both conventions exist.
        let lightroom = root.appending(path: "DSC1.xmp")
        try sidecar(rating: "-1").write(to: lightroom)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60)],
                                              ofItemAtPath: darktable.path)
        let rating = try #require(await XMPRatingReader.rating(for: raw))
        #expect(rating.isReject)
        #expect(rating.sourceText.lowercased() == "dsc1.xmp")
    }

    @Test func `JPEG in a RAW pair ignores the RAW sidecar and reads embedded XMP`() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try sidecar(rating: "5").write(to: root.appending(path: "DSC1.xmp"))
        let plain = root.appending(path: "DSC1.jpg")
        try writeJPEG(to: plain, rating: nil)
        #expect(await XMPRatingReader.rating(for: plain) == nil)

        let rated = root.appending(path: "DSC2.jpg")
        try writeJPEG(to: rated, rating: "4")
        #expect(await XMPRatingReader.rating(for: rated) == XMPRatingInfo(value: 4, source: .embedded))
    }

    @Test func `display text`() {
        #expect(XMPRatingInfo(value: 3, source: .embedded).displayText == "★★★☆☆")
        #expect(XMPRatingInfo(value: -1, source: .embedded).displayText == "Rejected")
        #expect(XMPRatingInfo(value: 1, source: .embedded).accessibilityText == "1 star")
    }

    private func writeJPEG(to url: URL, rating: String?) throws {
        let context = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        let metadata = CGImageMetadataCreateMutable()
        if let rating {
            #expect(CGImageMetadataRegisterNamespaceForPrefix(metadata, XMPRatingReader.xmpNamespace as CFString,
                                                              "xmp" as CFString, nil))
            #expect(CGImageMetadataSetValueWithPath(metadata, nil, "xmp:Rating" as CFString, rating as CFString))
        }
        CGImageDestinationAddImageAndMetadata(destination, image, metadata, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
}
