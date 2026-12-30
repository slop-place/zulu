import Foundation
import Testing
@testable import ZulipAPI

struct MultipartFileTests {
    @Test func aFileOnDiskIsSentAsTheSameBytesAsOneInMemory() throws {
        let form = MultipartFile(filename: "photo.jpg", contentType: "image/jpeg")
        let content = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0) })
        let folder = FileManager.default.temporaryDirectory.appending(path: form.boundary)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "photo.jpg")
        let body = folder.appending(path: "body")
        try content.write(to: file)

        try form.writeBody(of: file, to: body)

        let expected = Data("""
            --\(form.boundary)\r
            Content-Disposition: form-data; name="file"; filename="photo.jpg"\r
            Content-Type: image/jpeg\r
            \r

            """.utf8) + content + Data("\r\n--\(form.boundary)--\r\n".utf8)
        #expect(try Data(contentsOf: body) == expected)
        #expect(form.body(of: content) == expected)
    }
}
