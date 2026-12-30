import Foundation

public struct UploadedFile: Sendable, Equatable {
    /// Realm-relative, e.g. `/user_uploads/2/ab/xyz/photo.jpg`.
    public let path: String
    public let filename: String
}

/// Reports how much of a request body has gone out, as a fraction from 0 to 1.
private final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    private let report: @Sendable (Double) -> Void

    init(report: @escaping @Sendable (Double) -> Void) {
        self.report = report
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend > 0 else { return }
        report(Double(totalBytesSent) / Double(totalBytesExpectedToSend))
    }
}

private struct UploadResponse: Decodable {
    /// `url` arrived at feature level 272; `uri` is the older spelling still sent by
    /// every server that predates it.
    let url: String?
    let uri: String?
    let filename: String?
}

/// The one-file form an upload is sent as.
struct MultipartFile {
    private static let copyChunk = 1 << 20

    let boundary = "zulu.\(UUID().uuidString)"
    let filename: String
    let contentType: String

    // The server takes whichever single file is attached; the field name is ignored.
    private var head: Data {
        Data("""
            --\(boundary)\r
            Content-Disposition: form-data; name="file"; filename="\(filename)"\r
            Content-Type: \(contentType)\r
            \r

            """.utf8)
    }

    private var tail: Data { Data("\r\n--\(boundary)--\r\n".utf8) }

    func body(of data: Data) -> Data { head + data + tail }

    /// Copied a piece at a time, so a file larger than memory can still be sent.
    func writeBody(of file: URL, to destination: URL) throws {
        try head.write(to: destination)
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        try output.seekToEnd()
        while let chunk = try input.read(upToCount: Self.copyChunk), !chunk.isEmpty {
            try output.write(contentsOf: chunk)
        }
        try output.write(contentsOf: tail)
    }
}

extension ZulipClient {

    public func upload(
        _ data: Data,
        filename: String,
        contentType: String,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> UploadedFile {
        let form = MultipartFile(filename: filename, contentType: contentType)
        return try await upload(form) { request in
            try await URLSession.shared.upload(
                for: request, from: form.body(of: data), delegate: progress.map(UploadProgressDelegate.init)
            ).0
        }
    }

    /// Streams the file from disk, for a process with little memory to spare.
    public func upload(
        contentsOf file: URL,
        filename: String,
        contentType: String,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> UploadedFile {
        let form = MultipartFile(filename: filename, contentType: contentType)
        let body = FileManager.default.temporaryDirectory.appending(path: form.boundary)
        defer { try? FileManager.default.removeItem(at: body) }
        try form.writeBody(of: file, to: body)
        return try await upload(form) { request in
            try await URLSession.shared.upload(
                for: request, fromFile: body, delegate: progress.map(UploadProgressDelegate.init)
            ).0
        }
    }

    private func upload(
        _ form: MultipartFile, send: (URLRequest) async throws -> Data
    ) async throws -> UploadedFile {
        let url = realmURL.appending(path: "api/v1/user_uploads")
        var request = URLRequest(url: url, timeoutInterval: 300)
        request.httpMethod = "POST"
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("multipart/form-data; boundary=\(form.boundary)", forHTTPHeaderField: "Content-Type")
        if let account {
            let pair = "\(account.email):\(account.apiKey)"
            request.setValue("Basic \(Data(pair.utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        }

        let responseData: Data
        do {
            responseData = try await send(request)
        } catch {
            throw ZulipError(kind: .transport, message: error.localizedDescription)
        }

        if let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: responseData),
           envelope.result == "error" {
            throw ZulipError.api(
                code: envelope.code ?? "BAD_REQUEST",
                status: 400,
                message: envelope.msg ?? "The upload was rejected."
            )
        }

        guard let decoded = try? JSONDecoder().decode(UploadResponse.self, from: responseData),
              let path = decoded.url ?? decoded.uri
        else {
            throw ZulipError(kind: .decoding, message: "The server's upload reply could not be read.")
        }
        return UploadedFile(path: path, filename: decoded.filename ?? form.filename)
    }
}

struct ErrorEnvelope: Decodable {
    let result: String
    let msg: String?
    let code: String?
}
