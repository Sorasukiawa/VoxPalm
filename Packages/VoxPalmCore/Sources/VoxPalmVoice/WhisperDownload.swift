import CryptoKit
import Darwin
import Foundation

/// 下载 whisper.cpp 的模型：先下到模型目录里的临时文件，大小和 SHA-256 都对上才改成正式文件名。
/// 一个来源下不动就换下一个；中途断了或者取消了，记住断点，重试时从断点接着下（只记在这次运行里）。
public enum WhisperDownload {
    public enum Progress: Sendable, Equatable {
        case downloading(received: Int64, total: Int64, host: String)
        case verifying
    }

    public enum Failure: Error, CustomStringConvertible {
        case notEnoughSpace(needed: Int64)
        case badStatus(Int, host: String)
        case corrupted
        case network(String)

        public var description: String {
            switch self {
            case let .notEnoughSpace(needed):
                return "磁盘空间不够，要 \(ByteCountFormatter.string(fromByteCount: needed, countStyle: .decimal))"
            case let .badStatus(code, host): return "\(host) 返回 \(code)"
            case .corrupted: return "下载的文件和官方的对不上，已经删掉"
            case let .network(message): return message
            }
        }
    }

    /// 下载并核对，成功后返回模型文件位置。progress 在后台线程回调，一秒十来次。取消外面的 Task 就停下。
    @discardableResult
    public static func run(_ model: WhisperModel, progress: @escaping @Sendable (Progress) -> Void) async throws -> URL {
        try await run(model, directory: WhisperModel.directory,
                      fetch: { try await fetch($0, to: $1, expectedBytes: model.bytes, progress: $2) },
                      progress: progress)
    }

    /// 将网络和目录传入，测试只用临时目录和假下载，不访问网络或用户的模型。
    static func run(_ model: WhisperModel, directory: URL,
                    fetch: (URL, URL, @escaping @Sendable (Int64, Int64) -> Void) async throws -> Void,
                    progress: @escaping @Sendable (Progress) -> Void) async throws -> URL {
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // 临时文件和下好的模型同时在盘上，留一点余量
        let needed = model.bytes + model.bytes / 10
        if let free = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           free < needed {
            throw Failure.notEnoughSpace(needed: needed)
        }
        let destination = directory.appendingPathComponent(model.fileName)
        // 并发重试或取消后立即重下时，各自管理自己的临时文件。
        let partial = directory.appendingPathComponent(".\(model.fileName).\(UUID().uuidString).download")
        defer { try? FileManager.default.removeItem(at: partial) }
        var lastError: Error = Failure.network("没有可用的下载地址")
        for source in model.sources {
            try Task.checkCancellation()
            let host = source.host ?? source.absoluteString
            do {
                try await fetch(source, partial) { received, total in
                    progress(.downloading(received: received, total: total > 0 ? total : model.bytes, host: host))
                }
                try Task.checkCancellation()
                progress(.verifying)
                guard try matches(partial, model) else {
                    // 下坏的文件不留断点，推进代次并丢弃旧续传数据，换个来源从头下
                    resumeStore.invalidate(source)
                    throw Failure.corrupted
                }
                try Task.checkCancellation()
                try installVerifiedFile(partial, to: destination)
                // 模型能重新下载，不占时间机器的备份
                var file = destination
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try? file.setResourceValues(values)
                return destination
            } catch let error where error is CancellationError {
                throw error
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// 临时文件和目标在同一个目录，rename 原子替换；失败时旧模型仍然完整。
    static func installVerifiedFile(_ source: URL, to destination: URL) throws {
        let result = source.withUnsafeFileSystemRepresentation { sourcePath in
            destination.withUnsafeFileSystemRepresentation { destinationPath in
                Darwin.rename(sourcePath!, destinationPath!)
            }
        }
        guard result == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    }

    /// 下载的文件和清单里记的一样：先比大小，再算 SHA-256（几百 MB 要一两秒）。
    static func matches(_ file: URL, _ model: WhisperModel) throws -> Bool {
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? -1
        guard Int64(size) == model.bytes else { return false }
        return try sha256(of: file) == model.sha256
    }

    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 一次下载

    /// 断点：下到一半断了、被取消时系统给的续传数据，按下载地址存
    static let resumeStore = ResumeStore()

    final class ResumeStore: @unchecked Sendable {
        private let lock = NSLock()
        private var data: [URL: Data] = [:]
        private var generations: [URL: UInt64] = [:]

        /// 开始新一轮下载：推进该地址的代次并取出上一轮留下的续传数据。
        /// 旧下载晚到的取消或出错回调带着旧代次写入时会被忽略，不能覆盖或抹掉新一轮断点。
        func begin(_ url: URL) -> (data: Data?, token: UInt64) {
            lock.lock()
            defer { lock.unlock() }
            let token = (generations[url] ?? 0) &+ 1
            generations[url] = token
            return (data.removeValue(forKey: url), token)
        }

        /// 只有调用方仍属于当前代次且确实有续传数据时才写入；传 nil 不会擦除已有断点。
        func put(_ value: Data?, for url: URL, token: UInt64) {
            lock.lock()
            defer { lock.unlock() }
            guard generations[url] == token, let value else { return }
            data[url] = value
        }

        /// 校验失败时作废当前断点并推进代次，阻止旧取消回调事后写回损坏断点。
        func invalidate(_ url: URL) {
            lock.lock()
            defer { lock.unlock() }
            generations[url] = (generations[url] ?? 0) &+ 1
            data.removeValue(forKey: url)
        }

        /// 仅当仍为同一轮下载时作废断点（如传输超限或下载完成后清理旧取消回调）。
        func invalidate(_ url: URL, token: UInt64) {
            lock.lock()
            defer { lock.unlock() }
            guard generations[url] == token else { return }
            generations[url] = token &+ 1
            data.removeValue(forKey: url)
        }

        @discardableResult
        func take(_ url: URL) -> Data? {
            lock.lock()
            defer { lock.unlock() }
            return data.removeValue(forKey: url)
        }
    }

    static func allowedRedirect(_ request: URLRequest) -> URLRequest? {
        request.url?.scheme?.lowercased() == "https" ? request : nil
    }

    static func exceedsLimit(written: Int64, expectedToWrite: Int64, maxBytes: Int64) -> Bool {
        written > maxBytes || (expectedToWrite > 0 && expectedToWrite > maxBytes)
    }

    private static func fetch(_ url: URL, to destination: URL, expectedBytes: Int64,
                              progress: @escaping @Sendable (Int64, Int64) -> Void) async throws {
        let (resumeData, token) = resumeStore.begin(url)
        let delegate = FetchDelegate(sourceURL: url, destination: destination, expectedBytes: expectedBytes,
                                     resumeToken: token, progress: progress)
        let configuration = URLSessionConfiguration.ephemeral
        // 连不上的来源（比如在中国大陆连 Hugging Face）20 秒没动静就换下一个
        configuration.timeoutIntervalForRequest = 20
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = resumeData.map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: url)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                if delegate.install(continuation) {
                    task.resume()
                }
            }
        } onCancel: {
            task.cancel { resumeStore.put($0, for: url, token: token) }
        }
    }

    final class FetchDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        let sourceURL: URL
        let destination: URL
        let expectedBytes: Int64
        let resumeToken: UInt64
        let progress: @Sendable (Int64, Int64) -> Void
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Void, Error>?
        private var finished = false
        private var pendingResult: Result<Void, Error>?
        private var moveError: Error?
        private var lastReport = Date.distantPast

        init(sourceURL: URL, destination: URL, expectedBytes: Int64 = .max, resumeToken: UInt64 = 0,
             progress: @escaping @Sendable (Int64, Int64) -> Void) {
            self.sourceURL = sourceURL
            self.destination = destination
            self.expectedBytes = expectedBytes
            self.resumeToken = resumeToken
            self.progress = progress
        }

        /// 登记续体；若在此前已结束（例如并发取消），立刻兑现并返回 false，避免挂死。
        func install(_ continuation: CheckedContinuation<Void, Error>) -> Bool {
            lock.lock()
            if finished, let result = pendingResult {
                pendingResult = nil
                lock.unlock()
                continuation.resume(with: result)
                return false
            }
            self.continuation = continuation
            lock.unlock()
            return true
        }

        func finish(_ result: Result<Void, Error>) {
            lock.lock()
            guard !finished else { lock.unlock(); return }
            finished = true
            let continuation = continuation
            self.continuation = nil
            if continuation == nil { pendingResult = result }
            lock.unlock()
            continuation?.resume(with: result)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            if let allowed = WhisperDownload.allowedRedirect(request) {
                completionHandler(allowed)
                return
            }
            lock.lock()
            moveError = Failure.network("拒绝跳转到非 HTTPS 地址")
            lock.unlock()
            completionHandler(nil)
            task.cancel()
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
            if WhisperDownload.exceedsLimit(written: totalBytesWritten, expectedToWrite: totalBytesExpectedToWrite, maxBytes: expectedBytes) {
                lock.lock()
                if moveError == nil { moveError = Failure.corrupted }
                lock.unlock()
                WhisperDownload.resumeStore.invalidate(sourceURL, token: resumeToken)
                downloadTask.cancel()
                return
            }
            // 每收一小块都会回调，界面一秒刷十来次就够了
            let now = Date()
            guard now.timeIntervalSince(lastReport) > 0.1 || totalBytesWritten == totalBytesExpectedToWrite else { return }
            lastReport = now
            progress(totalBytesWritten, totalBytesExpectedToWrite)
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
            // 系统给的临时文件回调一结束就删，要当场挪走
            if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                lock.lock()
                moveError = Failure.badStatus(http.statusCode, host: sourceURL.host ?? "下载地址")
                lock.unlock()
                return
            }
            do {
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: location, to: destination)
            } catch {
                lock.lock()
                moveError = error
                lock.unlock()
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            lock.lock()
            let recordedMoveError = moveError
            lock.unlock()
            if let recordedMoveError {
                finish(.failure(recordedMoveError))
                return
            }
            if let error = error as? URLError {
                if error.code == .cancelled {
                    finish(.failure(CancellationError()))
                    return
                }
                // 断在半路的留着断点，按原始下载地址和本次代次存，避免重定向或旧取消回调错乱。
                WhisperDownload.resumeStore.put(error.downloadTaskResumeData, for: sourceURL, token: resumeToken)
                finish(.failure(Failure.network(Self.describe(error, host: sourceURL.host))))
            } else if let error {
                finish(.failure(error))
            } else {
                WhisperDownload.resumeStore.invalidate(sourceURL, token: resumeToken)
                finish(.success(()))
            }
        }

        static func describe(_ error: URLError, host: String?) -> String {
            let host = host ?? "下载地址"
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost: return "网络断了"
            case .timedOut: return "连 \(host) 超时"
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return "连不上 \(host)"
            default: return "\(host)：\(error.localizedDescription)"
            }
        }
    }
}
