import Foundation
#if canImport(Compression)
import Compression
#endif

/// Gzipped guides (.xml.gz) are common. Detected by their magic number, whatever the URL looks like.
public enum Gzip {
    public static func isGzip(_ data: Data) -> Bool { data.count >= 2 && data[data.startIndex] == 0x1F && data[data.startIndex + 1] == 0x8B }

    public static func isGzip(fileAt url: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        return isGzip((try? h.read(upToCount: 2)) ?? Data())
    }

    /// Length of the gzip member header (RFC 1952), so the raw deflate data after it can be inflated.
    static func headerLength(_ d: Data) throws -> Int {
        let b = [UInt8](d.prefix(65536))
        guard b.count >= 10, b[0] == 0x1F, b[1] == 0x8B, b[2] == 8 else { throw SourceError(message: "Not a gzip file") }
        let flags = b[3]
        var i = 10
        if flags & 0x04 != 0 { // FEXTRA
            guard i + 2 <= b.count else { throw SourceError(message: "Bad gzip header") }
            i += 2 + Int(b[i]) + Int(b[i + 1]) << 8
        }
        if flags & 0x08 != 0 { while i < b.count, b[i] != 0 { i += 1 }; i += 1 } // FNAME
        if flags & 0x10 != 0 { while i < b.count, b[i] != 0 { i += 1 }; i += 1 } // FCOMMENT
        if flags & 0x02 != 0 { i += 2 } // FHCRC
        guard i <= b.count else { throw SourceError(message: "Bad gzip header") }
        return i
    }

    /// Inflates a gzip file into `destination`, a chunk at a time, so a large guide never sits in memory whole.
    public static func decompress(fileAt source: URL, to destination: URL) throws {
        #if canImport(Compression)
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        let first = try input.read(upToCount: 1 << 20) ?? Data()
        var pending = Data(first.dropFirst(try headerLength(first)))
        var eof = false

        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        var status = compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) // raw deflate
        guard status == COMPRESSION_STATUS_OK else { throw SourceError(message: "Can't start gzip decoding") }
        defer { compression_stream_destroy(stream) }

        let outSize = 1 << 20
        let outBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: outSize)
        defer { outBuf.deallocate() }
        var empty: UInt8 = 0

        repeat {
            if pending.isEmpty, !eof {
                let next = try input.read(upToCount: 1 << 20) ?? Data()
                if next.isEmpty { eof = true } else { pending = next }
            }
            let flags = eof ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
            let consumed: Int = pending.withUnsafeBytes { raw in
                let src = raw.bindMemory(to: UInt8.self)
                withUnsafePointer(to: &empty) { emptyPtr in
                    stream.pointee.src_ptr = src.baseAddress ?? emptyPtr
                    stream.pointee.src_size = src.count
                    stream.pointee.dst_ptr = outBuf
                    stream.pointee.dst_size = outSize
                    status = compression_stream_process(stream, flags)
                }
                return src.count - stream.pointee.src_size
            }
            let produced = outSize - stream.pointee.dst_size
            if produced > 0 { try output.write(contentsOf: Data(bytes: outBuf, count: produced)) }
            pending = Data(pending.dropFirst(consumed))
        } while status == COMPRESSION_STATUS_OK // FINALIZE ends with END (or ERROR for a truncated file)

        if status == COMPRESSION_STATUS_ERROR { throw SourceError(message: "The guide file is damaged (gzip)") }
        #else
        throw SourceError(message: "Gzip isn't supported on this platform")
        #endif
    }
}
