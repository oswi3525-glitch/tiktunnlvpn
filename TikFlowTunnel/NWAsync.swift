import Foundation
import Network

enum NWAsyncError: LocalizedError {
    case failed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .failed(let m): return m
        case .cancelled: return "Kết nối bị hủy"
        }
    }
}

extension NWConnection {
    func establish(timeout: TimeInterval = 8) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            var finished = false
            let deadline = DispatchTime.now() + timeout
            let timer = DispatchQueue.global().schedule(after: deadline) {
                guard !finished else { return }
                finished = true
                self.cancel()
                cont.resume(throwing: NWAsyncError.failed("Không kết nối được server trong \(Int(timeout))s"))
            }
            stateUpdateHandler = { state in
                guard !finished else { return }
                switch state {
                case .ready:
                    finished = true
                    timer.cancel()
                    cont.resume()
                case .failed(let e):
                    finished = true
                    timer.cancel()
                    cont.resume(throwing: NWAsyncError.failed(e.localizedDescription))
                case .cancelled:
                    finished = true
                    timer.cancel()
                    cont.resume(throwing: NWAsyncError.cancelled)
                default:
                    break
                }
            }
            start(queue: .global(qos: .userInitiated))
        }
    }

    func sendAsync(_ data: Data) async throws {
        guard !data.isEmpty else { return }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            send(content: data, completion: .contentProcessed { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            })
        }
    }

    func receiveAsync(min: Int = 1, max: Int = 65535) async throws -> Data {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            receive(minimumIncompleteLength: min, maximumLength: max) { data, _, isComplete, error in
                if let error { cont.resume(throwing: error) }
                else if let data { cont.resume(returning: data) }
                else if isComplete { cont.resume(throwing: NWAsyncError.failed("Server đóng kết nối")) }
                else { cont.resume(throwing: NWAsyncError.failed("Không nhận được dữ liệu")) }
            }
        }
    }
}
