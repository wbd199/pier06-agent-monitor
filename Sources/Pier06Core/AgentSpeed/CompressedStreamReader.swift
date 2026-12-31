// From zoefix/agent-speed v1.13.2 (MIT). See ThirdParty/AgentSpeed.
// IO/CompressedStreamReader.swift, yielding to the Pier 06 monitor between bounded passes.
import CZstd
import Darwin

/// A Codex rollout is a stream. One frame can expand beyond 1 GiB. Retain only the decoder and its cursor.
final class CompressedStreamReader {
    private let stream: OpaquePointer
    private(set) var offset: Int64
    private(set) var damaged = false
    private var outputFull = false
    private var frameOpen = false

    /// A fresh decoder may also resume at the beginning of an independent frame.
    init(frameOffset: Int64 = 0) throws {
        guard let stream = ZSTD_createDStream() else { throw StoreError.access }
        guard ZSTD_isError(ZSTD_initDStream(stream)) == 0 else {
            ZSTD_freeDStream(stream)
            throw StoreError.access
        }
        self.stream = stream
        offset = frameOffset
    }

    deinit { ZSTD_freeDStream(stream) }

    /// Limit both input and output per pass. The next pread starts at the first unconsumed compressed byte.
    func read(_ fd: Int32, size: Int64, budget: Int, consume: (UnsafeRawBufferPointer) -> Void) throws -> Bool {
        let inputSize = min(1 << 20, budget)
        let input = UnsafeMutableRawBufferPointer.allocate(byteCount: inputSize, alignment: 16)
        defer { input.deallocate() }
        let outputSize = ZSTD_DStreamOutSize()
        let output = UnsafeMutableRawBufferPointer.allocate(byteCount: outputSize, alignment: 16)
        defer { output.deallocate() }
        var remaining = budget
        let stop = offset + min(Int64(budget), size - offset)
        while offset < stop || outputFull {
            let wanted = Int(min(Int64(inputSize), stop - offset))
            let count = Darwin.pread(fd, input.baseAddress, wanted, off_t(offset))
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 && (count > 0 || wanted == 0) else { throw StoreError.access }
            var source = ZSTD_inBuffer(src: input.baseAddress, size: count, pos: 0)
            repeat {
                let prior = source.pos
                var target = ZSTD_outBuffer(dst: output.baseAddress, size: min(outputSize, remaining), pos: 0)
                let status = ZSTD_decompressStream(stream, &target, &source)
                if ZSTD_isError(status) != 0 || (source.pos == prior && target.pos == 0 && source.pos < count) {
                    damaged = true
                    return false
                }
                offset += Int64(source.pos - prior)
                if target.pos > 0 {
                    consume(UnsafeRawBufferPointer(rebasing: output[0..<target.pos]))
                    remaining -= target.pos
                }
                frameOpen = status != 0
                outputFull = frameOpen && target.pos == target.size
                if remaining == 0 { break }
            } while source.pos < source.size || outputFull
            if remaining == 0 { break }
        }
        if offset < size || outputFull { return true }
        damaged = frameOpen
        return false
    }
}
