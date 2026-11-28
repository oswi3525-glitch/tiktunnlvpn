import Foundation
import Compression

enum CompressionError: LocalizedError {
    case unsupportedVersion
    case decompressionLimitExceeded
    case decompressionFailed
    case verificationFailed

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion: return "Phiên bản định dạng nén không được hỗ trợ"
        case .decompressionLimitExceeded: return "Dữ liệu giải nén vượt giới hạn an toàn"
        case .decompressionFailed: return "Giải nén thất bại"
        case .verificationFailed: return "Kiểm tra toàn vẹn sau giải nén thất bại"
        }
    }
}

struct CompressionConfig {
    var minBytes: Int = 256
    var maxDecompressedBytes: Int = 4 << 20
    var algorithm: compression_algorithm = COMPRESSION_LZ4
    var version: UInt8 = 1
}

/// Selective, versioned compression. Not enabled on the VLESS wire by default:
/// the upstream sing-box endpoint has no matching decompressor, so enabling it
/// would corrupt relayed traffic. Kept as a real, usable primitive for a future
/// transport that negotiates this capability on both sides.
struct SelectiveCompressor {
    private let config: CompressionConfig
    private let magic: [UInt8] = [0x54, 0x46, 0x43] // TFC

    init(config: CompressionConfig = CompressionConfig()) {
        self.config = config
    }

    func isWorthCompressing(_ data: Data) -> Bool {
        guard data.count >= config.minBytes else { return false }
        if data.count >= 2 {
            let b0 = data[0], b1 = data[1]
            let known: [UInt8] = [0x1F, 0x8B, 0x78, 0x50, 0x4B, 0xFD, 0x37, 0x7A]
            if known.contains(b0) && known.contains(b1) { return false }
        }
        let sample = data.prefix(512)
        var counts = [UInt32](repeating: 0, count: 256)
        for b in sample { counts[Int(b)] += 1 }
        let distinct = counts.filter { $0 > 0 }.count
        return distinct < 200
    }

    func compress(_ data: Data) -> Data? {
        guard isWorthCompressing(data) else { return nil }
        let bound = compression_encode_scratch_buffer_size(config.algorithm)
        var output = [UInt8](repeating: 0, count: data.count + bound)
        let capacity = output.count
        let outCount = data.withUnsafeBytes { src -> Int in
            guard let base = src.baseAddress else { return 0 }
            return output.withUnsafeMutableBytes { dst in
                compression_encode_buffer(dst.baseAddress!, capacity, base, data.count, nil, config.algorithm)
            }
        }
        guard outCount > 0, outCount < data.count else { return nil }
        var header = Data(magic)
        header.append(config.version)
        var crc = Self.crc32(data).bigEndian
        withUnsafeBytes(of: &crc) { header.append(contentsOf: $0) }
        header.append(Data(output.prefix(outCount)))
        return header
    }

    func decompress(_ data: Data) throws -> Data {
        guard data.count >= 9, Array(data.prefix(3)) == magic else {
            throw CompressionError.unsupportedVersion
        }
        guard data[3] == config.version else { throw CompressionError.unsupportedVersion }
        let expectedCRC = UInt32(data[4]) << 24 | UInt32(data[5]) << 16 | UInt32(data[6]) << 8 | UInt32(data[7])
        let input = data.dropFirst(8)
        let bound = config.maxDecompressedBytes
        var output = [UInt8](repeating: 0, count: bound)
        let outCount = input.withUnsafeBytes { src -> Int in
            guard let base = src.baseAddress else { return 0 }
            return output.withUnsafeMutableBytes { dst in
                compression_decode_buffer(dst.baseAddress!, bound, base, input.count, nil, config.algorithm)
            }
        }
        guard outCount > 0 else { throw CompressionError.decompressionFailed }
        if outCount == bound { throw CompressionError.decompressionLimitExceeded }
        let result = Data(output.prefix(outCount))
        guard Self.crc32(result) == expectedCRC else { throw CompressionError.verificationFailed }
        return result
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for b in data {
            crc ^= UInt32(b)
            for _ in 0..<8 {
                crc = (crc >> 1) ^ ((crc & 1) != 0 ? 0xEDB88320 : 0)
            }
        }
        return ~crc
    }
}
