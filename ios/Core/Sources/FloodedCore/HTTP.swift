import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPError: LocalizedError {
    public var status: Int
    public var url: String
    public var errorDescription: String? { "HTTP \(status) from \(StreamURL.redact(url))" }
}

/// Small wrapper over URLSession: a user agent, sensible timeouts, errors that never show a password.
/// Cancelling the calling task cancels the request.
public final class HTTP: @unchecked Sendable {
    public static let userAgent = "FloodedStream/1.0"
    private let session: URLSession

    public init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 15 * 60 // guides can be large
        config.httpAdditionalHeaders = ["User-Agent": Self.userAgent]
        session = URLSession(configuration: config)
    }

    /// The whole response body.
    public func data(_ url: String, headers: [String: String] = [:]) async throws -> Data {
        var request = try Self.request(url)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let holder = TaskHolder()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
                let task = session.dataTask(with: request) { data, response, error in
                    if let error { return cont.resume(throwing: Self.clean(error, url)) }
                    if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
                        return cont.resume(throwing: HTTPError(status: status, url: url))
                    }
                    cont.resume(returning: data ?? Data())
                }
                holder.task = task
                task.resume()
            }
        } onCancel: { holder.task?.cancel() }
    }

    /// Downloads to a temporary file the caller deletes: guides can be hundreds of MB.
    public func download(_ url: String) async throws -> URL {
        let request = try Self.request(url)
        let holder = TaskHolder()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URL, Error>) in
                let task = session.downloadTask(with: request) { file, response, error in
                    if let error { return cont.resume(throwing: Self.clean(error, url)) }
                    if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
                        return cont.resume(throwing: HTTPError(status: status, url: url))
                    }
                    guard let file else { return cont.resume(throwing: URLError(.zeroByteResource)) }
                    // The system deletes `file` when this handler returns, so move it first.
                    let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    do {
                        try FileManager.default.moveItem(at: file, to: kept)
                        cont.resume(returning: kept)
                    } catch {
                        cont.resume(throwing: error)
                    }
                }
                holder.task = task
                task.resume()
            }
        } onCancel: { holder.task?.cancel() }
    }

    private static func request(_ url: String) throws -> URLRequest {
        guard let u = URL(string: url.trimmed), u.scheme != nil else { throw URLError(.badURL) }
        return URLRequest(url: u)
    }

    /// URLError messages can include the failing URL, which carries the password.
    private static func clean(_ error: Error, _ url: String) -> Error {
        guard let e = error as? URLError else { return error }
        if e.code == .cancelled { return CancellationError() }
        return SourceError(message: "\(e.localizedDescription) (\(StreamURL.redact(url)))")
    }

    private final class TaskHolder: @unchecked Sendable {
        var task: URLSessionTask?
    }
}

public struct SourceError: LocalizedError {
    public var message: String
    public init(message: String) { self.message = message }
    public var errorDescription: String? { message }
}
