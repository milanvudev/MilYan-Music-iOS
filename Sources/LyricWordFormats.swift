import Foundation
import zlib

/// Giải mã + parse các định dạng lời "từng từ" mã hoá của KuGou (KRC) và QQ (QRC).
/// Cả hai sau giải mã đều ra cùng dạng:
///   `[lineStartMs,lineDurationMs]text(wordStartMs,wordDurationMs)…`
/// — timestamp tính bằng mili-giây tuyệt đối trong bài; text của mỗi từ nằm trước tuple
/// thời gian của nó. KRC/YRC đôi khi dùng tuple 3 giá trị `(ms,dur,x)` — parser nhận cả hai.
/// Port từ CarpeLines (github.com/jayfunc/CarpeLines, GPL-3.0) — giữ credit khi sửa.
enum LyricWordFormats {

    // MARK: - Parse dạng [ms,dur]text(ms,dur)…

    private static let lineRe = try! NSRegularExpression(pattern: #"^\[(\d{1,9}),(\d{1,9})\](.*)$"#)
    private static let wordRe = try! NSRegularExpression(pattern: #"\((\d{1,9}),(\d{1,9})(?:,\d{1,9})?\)"#)
    private static let voiceRe = try! NSRegularExpression(pattern: #"^\s*v\d{1,4}\s*:\s*"#, options: .caseInsensitive)

    /// Trả nil nếu không có dòng nào đúng dạng word-timing.
    static func parse(_ text: String) -> [LyricLine]? {
        var lines: [LyricLine] = []
        var sawTimed = false
        for raw in text.replacingOccurrences(of: "\u{FEFF}", with: "").components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let ns = line as NSString
            guard let m = lineRe.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  m.numberOfRanges >= 4,
                  let lineStart = Int(ns.substring(with: m.range(at: 1))),
                  let lineDur = Int(ns.substring(with: m.range(at: 2))) else { continue }
            var body = ns.substring(with: m.range(at: 3))
            // Bỏ tag voice "v1:" ở đầu thân dòng.
            if let vm = voiceRe.firstMatch(in: body, range: NSRange(location: 0, length: (body as NSString).length)) {
                body = String(body.dropFirst(vm.range.length))
            }
            let bns = body as NSString
            let tuples = wordRe.matches(in: body, range: NSRange(location: 0, length: bns.length))
            let startSec = Double(lineStart) / 1000, endSec = Double(lineStart + lineDur) / 1000
            if tuples.isEmpty {
                let t = body.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { lines.append(LyricLine(time: startSec, text: t)) }
                continue
            }
            sawTimed = true
            var words: [LyricWord] = []
            for (i, t) in tuples.enumerated() {
                guard t.numberOfRanges >= 3,
                      let ws = Int(bns.substring(with: t.range(at: 1))),
                      let wd = Int(bns.substring(with: t.range(at: 2))) else { continue }
                let textFrom = i == 0 ? 0 : tuples[i - 1].range.location + tuples[i - 1].range.length
                let wordText = bns.substring(with: NSRange(location: textFrom, length: t.range.location - textFrom))
                    .replacingOccurrences(of: "\u{FEFF}", with: "")
                guard !wordText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let wStart = Double(ws) / 1000
                var wEnd = wStart + Double(wd) / 1000
                if wEnd <= wStart {
                    if i + 1 < tuples.count,
                       let ns2 = Int(bns.substring(with: tuples[i + 1].range(at: 1))) {
                        wEnd = Double(ns2) / 1000
                    } else {
                        wEnd = max(endSec, wStart + 0.05)
                    }
                }
                words.append(LyricWord(text: wordText, start: wStart, end: max(wEnd, wStart + 0.05)))
            }
            let text = words.map { $0.text }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                lines.append(LyricLine(time: startSec, text: text, words: words))
            }
        }
        return sawTimed && lines.count >= 3 ? lines.sorted { $0.time < $1.time } : nil
    }

    // MARK: - KRC (KuGou): base64 → bỏ 4 byte đầu → XOR key → zlib inflate → bỏ ký tự đầu

    private static let krcKey: [UInt8] = [
        0x40, 0x47, 0x61, 0x77, 0x5e, 0x32, 0x74, 0x47,
        0x51, 0x36, 0x31, 0x2d, 0xce, 0xd2, 0x6e, 0x69,
    ]

    static func decryptKRC(_ encrypted: String) -> String? {
        guard let raw = Data(base64Encoded: encrypted.trimmingCharacters(in: .whitespacesAndNewlines)),
              raw.count > 4 else { return nil }
        var body = [UInt8](raw.dropFirst(4))
        for i in body.indices { body[i] ^= krcKey[i % krcKey.count] }
        guard let inflated = zlibInflate(body), inflated.count > 1,
              let text = String(data: Data(inflated.dropFirst()), encoding: .utf8) else { return nil }
        return text
    }

    // MARK: - QRC (QQ): hex → DES biến thể (3 khoá) → zlib inflate

    private static let qrcKey1 = Array("!@#)(NHL".utf8)
    private static let qrcKey2 = Array("123ZXC!@".utf8)
    private static let qrcKey3 = Array("!@#)(*$%".utf8)
    private static let qrcSchedule1 = QqDes.keySchedule(qrcKey1, decrypt: true)
    private static let qrcSchedule2 = QqDes.keySchedule(qrcKey2, decrypt: false)
    private static let qrcSchedule3 = QqDes.keySchedule(qrcKey3, decrypt: true)

    static func decryptQRC(_ hex: String) -> String? {
        let clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count % 2 == 0, !clean.isEmpty else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(clean.count / 2)
        var i = clean.startIndex
        while i < clean.endIndex {
            let j = clean.index(i, offsetBy: 2)
            guard let b = UInt8(clean[i..<j], radix: 16) else { return nil }
            bytes.append(b)
            i = j
        }
        guard !bytes.isEmpty, bytes.count % 8 == 0 else { return nil }
        for off in stride(from: 0, to: bytes.count, by: 8) {
            QqDes.cryptBlock(&bytes, off, qrcSchedule1)
            QqDes.cryptBlock(&bytes, off, qrcSchedule2)
            QqDes.cryptBlock(&bytes, off, qrcSchedule3)
        }
        guard let inflated = zlibInflate(bytes) else { return nil }
        return String(data: Data(inflated), encoding: .utf8)?.replacingOccurrences(of: "\u{FEFF}", with: "")
    }

    /// inflate zlib (RFC1950) qua zlib C API — KRC/QRC đều nén zlib sau khi giải mã.
    private static func zlibInflate(_ src: [UInt8]) -> [UInt8]? {
        var stream = z_stream()
        guard let ver = zlibVersion(),
              inflateInit_(&stream, ver, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { inflateEnd(&stream) }
        var result = [UInt8]()
        result.reserveCapacity(src.count * 8)
        var chunk = [UInt8](repeating: 0, count: 128 * 1024)
        let outSize = chunk.count
        return src.withUnsafeBufferPointer { inPtr -> [UInt8]? in
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: inPtr.baseAddress)
            stream.avail_in = uInt(src.count)
            while stream.avail_in > 0 {
                let status = chunk.withUnsafeMutableBufferPointer { outPtr -> Int32 in
                    stream.next_out = outPtr.baseAddress
                    stream.avail_out = uInt(outSize)
                    return inflate(&stream, Z_NO_FLUSH)
                }
                result.append(contentsOf: chunk.prefix(outSize - Int(stream.avail_out)))
                if status == Z_STREAM_END { break }
                if status != Z_OK && status != Z_BUF_ERROR { return nil }
                if outSize - Int(stream.avail_out) == 0 && stream.avail_in > 0 { break }
            }
            return result.isEmpty ? nil : result
        }
    }
}

/// DES biến thể của QQ Music — port nguyên xi từ QrcDecrypter.kt của CarpeLines.
/// Kotlin Int (32-bit, tràn wrap) → Swift Int32; `ushr` (shift phải logic) mô phỏng
/// qua UInt32 vì Swift Int không có unsigned shift.
private enum QqDes {
    typealias I = Int32

    private static let sbox1 : [I] = [
        14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7,
        0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8,
        4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0,
        15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13]
    private static let sbox2 : [I] = [
        15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10,
        3, 13, 4, 7, 15, 2, 8, 15, 12, 0, 1, 10, 6, 9, 11, 5,
        0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15,
        13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9]
    private static let sbox3 : [I] = [
        10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8,
        13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1,
        13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7,
        1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12]
    private static let sbox4 : [I] = [
        7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15,
        13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9,
        10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4,
        3, 15, 0, 6, 10, 10, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14]
    private static let sbox5 : [I] = [
        2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9,
        14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6,
        4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14,
        11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3]
    private static let sbox6 : [I] = [
        12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11,
        10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8,
        9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6,
        4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13]
    private static let sbox7 : [I] = [
        4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1,
        13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6,
        1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2,
        6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12]
    private static let sbox8 : [I] = [
        13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7,
        1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2,
        7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8,
        2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11]
    private static let roundShift: [Int] = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1]
    private static let permC : [Int] = [
        56, 48, 40, 32, 24, 16, 8, 0, 57, 49, 41, 33, 25, 17, 9, 1,
        58, 50, 42, 34, 26, 18, 10, 2, 59, 51, 43, 35]
    private static let permD : [Int] = [
        62, 54, 46, 38, 30, 22, 14, 6, 61, 53, 45, 37, 29, 21, 13, 5,
        60, 52, 44, 36, 28, 20, 12, 4, 27, 19, 11, 3]
    private static let compression : [Int] = [
        13, 16, 10, 23, 0, 4, 2, 27, 14, 5, 20, 9, 22, 18, 11, 3,
        25, 7, 15, 6, 26, 19, 12, 1, 40, 51, 30, 36, 46, 54, 29, 39,
        50, 44, 32, 47, 43, 48, 38, 55, 33, 52, 45, 41, 49, 35, 28, 31]
    private static let ipLeft : [Int] = [
        57, 49, 41, 33, 25, 17, 9, 1, 59, 51, 43, 35, 27, 19, 11, 3,
        61, 53, 45, 37, 29, 21, 13, 5, 63, 55, 47, 39, 31, 23, 15, 7]
    private static let ipRight : [Int] = [
        56, 48, 40, 32, 24, 16, 8, 0, 58, 50, 42, 34, 26, 18, 10, 2,
        60, 52, 44, 36, 28, 20, 12, 4, 62, 54, 46, 38, 30, 22, 14, 6]

    private static let topBit: I = I.min

    static func keySchedule(_ key: [UInt8], decrypt: Bool) -> [[I]] {
        var schedule = [[I]](repeating: [I](repeating: 0, count: 6), count: 16)
        var c: I = 0, d: I = 0
        for i in 0..<28 {
            c |= bitNum(key, permC[i], 31 - i)
            d |= bitNum(key, permD[i], 31 - i)
        }
        for i in 0..<16 {
            c = rotate(c, i)
            d = rotate(d, i)
            let target = decrypt ? 15 - i : i
            var subKey = [I](repeating: 0, count: 6)
            for j in 0..<24 { subKey[j / 8] |= bitNumIntR(c, compression[j], 7 - (j % 8)) }
            for j in 24..<48 { subKey[j / 8] |= bitNumIntR(d, compression[j] - 27, 7 - (j % 8)) }
            schedule[target] = subKey
        }
        return schedule
    }

    private static func rotate(_ value: I, _ round: Int) -> I {
        let shift = roundShift[round]
        return ((value << I(shift)) | ushr(value, 28 - shift)) & I(bitPattern: 0xFFFFFFF0)
    }

    static func cryptBlock(_ data: inout [UInt8], _ offset: Int, _ schedule: [[I]]) {
        var left: I = 0, right: I = 0
        for i in 0..<32 {
            let dest = 31 - i
            left |= I(bit(data, offset, ipLeft[i])) << I(dest)
            right |= I(bit(data, offset, ipRight[i])) << I(dest)
        }
        for round in 0..<15 {
            let swap = right
            right = f(right, schedule[round]) ^ left
            left = swap
        }
        left = f(right, schedule[15]) ^ left

        data[offset + 3] = UInt8(truncatingIfNeeded: byteOf(
            right, 7, 7, left, 7, 6, right, 15, 5, left, 15, 4,
            right, 23, 3, left, 23, 2, right, 31, 1, left, 31, 0))
        data[offset + 2] = UInt8(truncatingIfNeeded: byteOf(
            right, 6, 7, left, 6, 6, right, 14, 5, left, 14, 4,
            right, 22, 3, left, 22, 2, right, 30, 1, left, 30, 0))
        data[offset + 1] = UInt8(truncatingIfNeeded: byteOf(
            right, 5, 7, left, 5, 6, right, 13, 5, left, 13, 4,
            right, 21, 3, left, 21, 2, right, 29, 1, left, 29, 0))
        data[offset] = UInt8(truncatingIfNeeded: byteOf(
            right, 4, 7, left, 4, 6, right, 12, 5, left, 12, 4,
            right, 20, 3, left, 20, 2, right, 28, 1, left, 28, 0))
        data[offset + 7] = UInt8(truncatingIfNeeded: byteOf(
            right, 3, 7, left, 3, 6, right, 11, 5, left, 11, 4,
            right, 19, 3, left, 19, 2, right, 27, 1, left, 27, 0))
        data[offset + 6] = UInt8(truncatingIfNeeded: byteOf(
            right, 2, 7, left, 2, 6, right, 10, 5, left, 10, 4,
            right, 18, 3, left, 18, 2, right, 26, 1, left, 26, 0))
        data[offset + 5] = UInt8(truncatingIfNeeded: byteOf(
            right, 1, 7, left, 1, 6, right, 9, 5, left, 9, 4,
            right, 17, 3, left, 17, 2, right, 25, 1, left, 25, 0))
        data[offset + 4] = UInt8(truncatingIfNeeded: byteOf(
            right, 0, 7, left, 0, 6, right, 8, 5, left, 8, 4,
            right, 16, 3, left, 16, 2, right, 24, 1, left, 24, 0))
    }

    private static func f(_ state: I, _ key: [I]) -> I {
        let t1 = bitNumIntL(state, 31, 0)
            | ushr(state & I(bitPattern: 0xF0000000), 1)
            | bitNumIntL(state, 4, 5) | bitNumIntL(state, 3, 6)
            | ushr(state & I(bitPattern: 0x0F000000), 3)
            | bitNumIntL(state, 8, 11) | bitNumIntL(state, 7, 12)
            | ushr(state & I(bitPattern: 0x00F00000), 5)
            | bitNumIntL(state, 12, 17) | bitNumIntL(state, 11, 18)
            | ushr(state & I(bitPattern: 0x000F0000), 7)
            | bitNumIntL(state, 16, 23)
        let t2 = bitNumIntL(state, 15, 0)
            | ((state & I(bitPattern: 0x0000F000)) << 15)
            | bitNumIntL(state, 20, 5) | bitNumIntL(state, 19, 6)
            | ((state & I(bitPattern: 0x00000F00)) << 13)
            | bitNumIntL(state, 24, 11) | bitNumIntL(state, 23, 12)
            | ((state & I(bitPattern: 0x000000F0)) << 11)
            | bitNumIntL(state, 28, 17) | bitNumIntL(state, 27, 18)
            | ((state & I(bitPattern: 0x0000000F)) << 9)
            | bitNumIntL(state, 0, 23)
        let lrg = [
            (ushr(t1, 24) & 0xFF) ^ key[0], (ushr(t1, 16) & 0xFF) ^ key[1],
            (ushr(t1, 8) & 0xFF) ^ key[2], (ushr(t2, 24) & 0xFF) ^ key[3],
            (ushr(t2, 16) & 0xFF) ^ key[4], (ushr(t2, 8) & 0xFF) ^ key[5],
        ]
        var result = (sbox1[sBoxBit(Int(lrg[0]) >> 2)] << 28)
            | (sbox2[sBoxBit(Int(((lrg[0] & 0x03) << 4) | (lrg[1] >> 4)))] << 24)
            | (sbox3[sBoxBit(Int(((lrg[1] & 0x0F) << 2) | (lrg[2] >> 6)))] << 20)
            | (sbox4[sBoxBit(Int(lrg[2] & 0x3F))] << 16)
            | (sbox5[sBoxBit(Int(lrg[3]) >> 2)] << 12)
            | (sbox6[sBoxBit(Int(((lrg[3] & 0x03) << 4) | (lrg[4] >> 4)))] << 8)
            | (sbox7[sBoxBit(Int(((lrg[4] & 0x0F) << 2) | (lrg[5] >> 6)))] << 4)
            | sbox8[sBoxBit(Int(lrg[5] & 0x3F))]
        result = bitNumIntL(result, 15, 0) | bitNumIntL(result, 6, 1)
            | bitNumIntL(result, 19, 2) | bitNumIntL(result, 20, 3)
            | bitNumIntL(result, 28, 4) | bitNumIntL(result, 11, 5)
            | bitNumIntL(result, 27, 6) | bitNumIntL(result, 16, 7)
            | bitNumIntL(result, 0, 8) | bitNumIntL(result, 14, 9)
            | bitNumIntL(result, 22, 10) | bitNumIntL(result, 25, 11)
            | bitNumIntL(result, 4, 12) | bitNumIntL(result, 17, 13)
            | bitNumIntL(result, 30, 14) | bitNumIntL(result, 9, 15)
            | bitNumIntL(result, 1, 16) | bitNumIntL(result, 7, 17)
            | bitNumIntL(result, 23, 18) | bitNumIntL(result, 13, 19)
            | bitNumIntL(result, 31, 20) | bitNumIntL(result, 26, 21)
            | bitNumIntL(result, 2, 22) | bitNumIntL(result, 8, 23)
            | bitNumIntL(result, 18, 24) | bitNumIntL(result, 12, 25)
            | bitNumIntL(result, 29, 26) | bitNumIntL(result, 5, 27)
            | bitNumIntL(result, 21, 28) | bitNumIntL(result, 10, 29)
            | bitNumIntL(result, 3, 30) | bitNumIntL(result, 24, 31)
        return result
    }

    private static func byteOf(_ triples: I...) -> I {
        var value: I = 0
        var index = 0
        while index < triples.count {
            value |= bitNumIntR(triples[index], Int(triples[index + 1]), Int(triples[index + 2]))
            index += 3
        }
        return value
    }

    private static func bit(_ input: [UInt8], _ offset: Int, _ index: Int) -> Int {
        let byteIndex = index / 32 * 4 + 3 - index % 32 / 8
        return (Int(input[offset + byteIndex]) >> (7 - index % 8)) & 1
    }

    private static func bitNum(_ input: [UInt8], _ index: Int, _ shift: Int) -> I {
        I(bit(input, 0, index)) << I(shift)
    }

    /// (value >>> (31-index)) & 1 << shift — shift phải LOGIC trên 32-bit.
    private static func bitNumIntR(_ value: I, _ index: Int, _ shift: Int) -> I {
        let u = UInt32(bitPattern: value) >> UInt32(31 - index)
        return I(u & 1) << I(shift)
    }

    /// ((value << index) & 0x80000000) ushr shift — cả hai đều shift phải LOGIC.
    private static func bitNumIntL(_ value: I, _ index: Int, _ shift: Int) -> I {
        let shifted = UInt32(bitPattern: value &<< I(index)) & 0x80000000
        return Int32(bitPattern: shifted >> UInt32(shift))
    }

    private static func sBoxBit(_ value: Int) -> Int {
        (value & 0x20) | ((value & 0x1F) >> 1) | ((value & 0x01) << 4)
    }

    /// Shift phải logic 32-bit cho Int32 (mô phỏng Kotlin `ushr`).
    private static func ushr(_ value: I, _ n: Int) -> I {
        Int32(bitPattern: UInt32(bitPattern: value) >> UInt32(n))
    }
}
