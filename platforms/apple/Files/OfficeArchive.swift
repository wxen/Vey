// SPDX-License-Identifier: MIT
import Foundation
import zlib

/// Read selected, in-memory Office XML members. No file is created or extracted.
/// ZIP64, encryption, split archives and unknown compression methods are rejected.
struct OfficeArchive {
    private struct Member {
        let flags, method, checksum, packed, unpacked, local: Int
    }
    private let bytes: Data
    private let directoryOffset: Int
    private let members: [String: Member]
    private var remaining = 24 * 1_048_576

    init(_ data: Data) throws {
        guard data.startIndex == 0, data.count >= 22, data.count <= 32 * 1_048_576 else {
            throw VeyFault.invalidFile
        }
        var trailer: Int?
        let last = data.count - 22
        for i in stride(from: last, through: max(0, last - 65_535), by: -1) {
            if data[i] == 0x50, data.u32(i) == 0x0605_4b50, i + 22 + data.u16(i + 20) == data.count {
                trailer = i
                break
            }
        }
        guard let end = trailer, data.u16(end + 4) == 0, data.u16(end + 6) == 0 else {
            throw VeyFault.invalidFile
        }
        let count = data.u16(end + 10)
        let start = data.u32(end + 16)
        guard count > 0, count <= 8192, count == data.u16(end + 8),
            start + data.u32(end + 12) == end
        else { throw VeyFault.invalidFile }
        var offset = start
        var found: [String: Member] = [:]
        for i in 0..<count {
            if i % 128 == 0 { try Task.checkCancellation() }
            guard offset + 46 <= end, data.u32(offset) == 0x0201_4b50,
                data.u16(offset + 34) == 0
            else { throw VeyFault.invalidFile }
            let flags = data.u16(offset + 8)
            let method = data.u16(offset + 10)
            let length = data.u16(offset + 28)
            let nameStart = offset + 46
            let next = nameStart + length + data.u16(offset + 30) + data.u16(offset + 32)
            guard length > 0, length <= 1024, next <= end, flags & 0x41 == 0,
                method == 0 || method == 8,
                let name = String(data: data[nameStart..<nameStart + length], encoding: .utf8),
                !name.hasPrefix("/"), !name.contains("\\"), !name.contains("\0"),
                !name.split(separator: "/").contains(".."), found[name] == nil
            else {
                throw VeyFault.invalidFile
            }
            let packed = data.u32(offset + 20)
            let unpacked = data.u32(offset + 24)
            let local = data.u32(offset + 42)
            guard local + 30 <= start, packed <= start - local - 30, unpacked < 0xffff_ffff else {
                throw VeyFault.invalidFile
            }
            found[name] = Member(
                flags: flags, method: method, checksum: data.u32(offset + 16),
                packed: packed, unpacked: unpacked, local: local)
            offset = next
        }
        guard offset == end else { throw VeyFault.invalidFile }
        bytes = data
        directoryOffset = start
        members = found
    }

    func contains(_ path: String) -> Bool { members[path] != nil }

    mutating func read(_ path: String) throws -> Data {
        try Task.checkCancellation()
        guard let entry = members[path], entry.unpacked > 0, entry.unpacked <= 8 * 1_048_576,
            entry.unpacked <= remaining, entry.packed > 0
        else { throw VeyFault.invalidFile }
        let offset = entry.local
        let nameLength = bytes.u16(offset + 26)
        let start = offset + 30 + nameLength + bytes.u16(offset + 28)
        guard bytes.u32(offset) == 0x0403_4b50, bytes.u16(offset + 6) == entry.flags,
            bytes.u16(offset + 8) == entry.method, start + entry.packed <= directoryOffset,
            bytes[offset + 30..<offset + 30 + nameLength].elementsEqual(path.utf8)
        else {
            throw VeyFault.invalidFile
        }
        if entry.flags & 8 == 0 {
            guard bytes.u32(offset + 14) == entry.checksum,
                bytes.u32(offset + 18) == entry.packed,
                bytes.u32(offset + 22) == entry.unpacked
            else { throw VeyFault.invalidFile }
        }
        remaining -= entry.unpacked
        let output: Data
        if entry.method == 0 {
            guard entry.packed == entry.unpacked else { throw VeyFault.invalidFile }
            output = bytes.subdata(in: start..<start + entry.packed)
        } else {
            output = try inflateMember(start: start, entry: entry)
        }
        let checksum = output.withUnsafeBytes { (ptr: UnsafeRawBufferPointer) in
            crc32(0, ptr.bindMemory(to: Bytef.self).baseAddress, uInt(ptr.count))
        }
        guard Int(checksum) == entry.checksum else { throw VeyFault.invalidFile }
        return output
    }

    private func inflateMember(start: Int, entry: Member) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
        else {
            throw VeyFault.invalidFile
        }
        defer { inflateEnd(&stream) }
        // The extra byte distinguishes a full buffer from a correctly terminated stream.
        var result = Data(count: entry.unpacked + 1)
        let status = bytes.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
            result.withUnsafeMutableBytes { (target: UnsafeMutableRawBufferPointer) -> Int32 in
                guard let src = source.bindMemory(to: Bytef.self).baseAddress,
                    let dst = target.bindMemory(to: Bytef.self).baseAddress
                else { return Z_DATA_ERROR }
                stream.next_in = UnsafeMutablePointer(mutating: src.advanced(by: start))
                stream.avail_in = uInt(entry.packed)
                stream.next_out = dst
                stream.avail_out = uInt(target.count)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END, stream.avail_in == 0, Int(stream.total_out) == entry.unpacked else {
            throw VeyFault.invalidFile
        }
        result.removeLast()
        return result
    }
}

extension Data {
    // Callers validate the entire containing record before accessing fixed-width fields.
    fileprivate func u16(_ offset: Int) -> Int { Int(self[offset]) | (Int(self[offset + 1]) << 8) }
    fileprivate func u32(_ offset: Int) -> Int { u16(offset) | (u16(offset + 2) << 16) }
}
