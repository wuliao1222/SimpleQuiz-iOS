import Foundation
import Compression

/// 零第三方依赖的轻量 PKZIP 读取与写入工具（用于原生解析与生成 Excel .xlsx 文件）
enum MinimalZipArchive {
    enum ZipError: LocalizedError {
        case invalidArchive
        case unsupportedCompression(UInt16)
        case decompressionFailed
        case corruptedEntry(String)

        var errorDescription: String? {
            switch self {
            case .invalidArchive:
                return "无效的 Excel (.xlsx) 压缩包结构"
            case .unsupportedCompression(let method):
                return "不支持的 ZIP 压缩方式 (\(method))"
            case .decompressionFailed:
                return "解压 Excel 数据失败"
            case .corruptedEntry(let name):
                return "Excel 内部文件损坏：\(name)"
            }
        }
    }

    /// 读取 ZIP 归档中所有文件（路径 -> 原始字节）
    static func extractEntries(from data: Data) throws -> [String: Data] {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else {
            throw ZipError.invalidArchive
        }

        // 从文件末尾向前搜索 End of Central Directory (0x06054b50)
        let minEOCDOffset = max(0, bytes.count - 65_557)
        var eocdOffset: Int?
        var cursor = bytes.count - 22
        while cursor >= minEOCDOffset {
            if readUInt32(bytes, at: cursor) == 0x06054b50 {
                eocdOffset = cursor
                break
            }
            cursor -= 1
        }

        guard let eocd = eocdOffset else {
            throw ZipError.invalidArchive
        }

        let totalEntries = Int(readUInt16(bytes, at: eocd + 10))
        let cdOffset = Int(readUInt32(bytes, at: eocd + 16))
        guard cdOffset >= 0 && cdOffset <= bytes.count else {
            throw ZipError.invalidArchive
        }

        var entries: [String: Data] = [:]
        var pos = cdOffset

        for _ in 0..<totalEntries {
            guard pos + 46 <= bytes.count,
                  readUInt32(bytes, at: pos) == 0x02014b50 else {
                throw ZipError.invalidArchive
            }

            let compressionMethod = readUInt16(bytes, at: pos + 10)
            let compressedSize = Int(readUInt32(bytes, at: pos + 20))
            let nameLen = Int(readUInt16(bytes, at: pos + 28))
            let extraLen = Int(readUInt16(bytes, at: pos + 30))
            let commentLen = Int(readUInt16(bytes, at: pos + 32))
            let localHeaderOffset = Int(readUInt32(bytes, at: pos + 42))

            let nameStart = pos + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= bytes.count else {
                throw ZipError.invalidArchive
            }

            let nameData = Data(bytes[nameStart..<nameEnd])
            let fileName = String(data: nameData, encoding: .utf8) ?? ""

            pos = nameEnd + extraLen + commentLen

            // 跳过目录条目
            if fileName.isEmpty || fileName.hasSuffix("/") {
                continue
            }

            // 读取 Local File Header 定位数据起点
            guard localHeaderOffset + 30 <= bytes.count,
                  readUInt32(bytes, at: localHeaderOffset) == 0x04034b50 else {
                throw ZipError.corruptedEntry(fileName)
            }

            let localNameLen = Int(readUInt16(bytes, at: localHeaderOffset + 26))
            let localExtraLen = Int(readUInt16(bytes, at: localHeaderOffset + 28))
            let dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            let dataEnd = dataStart + compressedSize

            guard dataStart >= 0 && dataEnd <= bytes.count else {
                throw ZipError.corruptedEntry(fileName)
            }

            let payload = Data(bytes[dataStart..<dataEnd])
            let normalizedName = fileName.replacingOccurrences(of: "\\", with: "/")

            switch compressionMethod {
            case 0:
                entries[normalizedName] = payload
            case 8:
                entries[normalizedName] = try inflateRawDeflate(payload)
            default:
                throw ZipError.unsupportedCompression(compressionMethod)
            }
        }

        return entries
    }

    /// 打包标准 ZIP（使用 Store 方式 + IEEE CRC-32，100% 兼容 Excel / Numbers / WPS）
    static func createArchive(entries: [(path: String, data: Data)]) -> Data {
        var archive = Data()
        var centralDirectory = Data()

        for entry in entries {
            let nameData = Data(entry.path.utf8)
            let payload = entry.data
            let crc = crc32(payload)
            let size = UInt32(payload.count)
            let localOffset = UInt32(archive.count)

            // Local File Header
            appendUInt32(&archive, 0x04034b50)
            appendUInt16(&archive, 20)                 // version needed
            appendUInt16(&archive, 0x0800)             // UTF-8 filename flag
            appendUInt16(&archive, 0)                  // compression method: Store
            appendUInt16(&archive, 0)                  // mod time
            appendUInt16(&archive, 0)                  // mod date
            appendUInt32(&archive, crc)
            appendUInt32(&archive, size)
            appendUInt32(&archive, size)
            appendUInt16(&archive, UInt16(nameData.count))
            appendUInt16(&archive, 0)                  // extra len
            archive.append(nameData)
            archive.append(payload)

            // Central Directory Header
            appendUInt32(&centralDirectory, 0x02014b50)
            appendUInt16(&centralDirectory, 20)        // version made by
            appendUInt16(&centralDirectory, 20)        // version needed
            appendUInt16(&centralDirectory, 0x0800)    // UTF-8 filename flag
            appendUInt16(&centralDirectory, 0)         // method: Store
            appendUInt16(&centralDirectory, 0)         // mod time
            appendUInt16(&centralDirectory, 0)         // mod date
            appendUInt32(&centralDirectory, crc)
            appendUInt32(&centralDirectory, size)
            appendUInt32(&centralDirectory, size)
            appendUInt16(&centralDirectory, UInt16(nameData.count))
            appendUInt16(&centralDirectory, 0)         // extra len
            appendUInt16(&centralDirectory, 0)         // comment len
            appendUInt16(&centralDirectory, 0)         // disk number
            appendUInt16(&centralDirectory, 0)         // internal attrs
            appendUInt32(&centralDirectory, 0)         // external attrs
            appendUInt32(&centralDirectory, localOffset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        archive.append(centralDirectory)

        // End of Central Directory Record
        appendUInt32(&archive, 0x06054b50)
        appendUInt16(&archive, 0)                      // disk number
        appendUInt16(&archive, 0)                      // start disk
        appendUInt16(&archive, UInt16(entries.count))
        appendUInt16(&archive, UInt16(entries.count))
        appendUInt32(&archive, cdSize)
        appendUInt32(&archive, cdOffset)
        appendUInt16(&archive, 0)                      // comment len

        return archive
    }

    // MARK: - Raw Deflate Decompression (Apple Compression Framework)

    private static func inflateRawDeflate(_ compressed: Data) throws -> Data {
        if compressed.isEmpty { return Data() }

        let streamPtr = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPtr.deallocate() }

        var status = compression_stream_init(streamPtr, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard status == COMPRESSION_STATUS_OK else {
            throw ZipError.decompressionFailed
        }
        defer { compression_stream_destroy(streamPtr) }

        let chunkSize = 65_536
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { dstBuffer.deallocate() }

        var output = Data()
        try compressed.withUnsafeBytes { rawBuf in
            guard let srcBase = rawBuf.bindMemory(to: UInt8.self).baseAddress else {
                return
            }
            streamPtr.pointee.src_ptr = srcBase
            streamPtr.pointee.src_size = compressed.count

            while true {
                streamPtr.pointee.dst_ptr = dstBuffer
                streamPtr.pointee.dst_size = chunkSize
                status = compression_stream_process(streamPtr, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))

                let produced = chunkSize - streamPtr.pointee.dst_size
                if produced > 0 {
                    output.append(dstBuffer, count: produced)
                }

                switch status {
                case COMPRESSION_STATUS_OK:
                    if produced == 0 && streamPtr.pointee.src_size == 0 {
                        return
                    }
                case COMPRESSION_STATUS_END:
                    return
                default:
                    throw ZipError.decompressionFailed
                }
            }
        }
        return output
    }

    // MARK: - Binary & CRC-32 Helpers

    private static let crcTable: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    private static func readUInt16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private static func appendUInt16(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private static func appendUInt32(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }
}
