//
//  QPACK.swift
//  BrowserRemote
//
//  QPACK (RFC 9204) with the static table only. The server sends QPACK_MAX_TABLE_CAPACITY 0, so a
//  conforming client never refers to a dynamic table (its Required Insert Count must be 0) and no
//  encoder or decoder streams carry anything. The tables are generated (QPACKTables.swift).
//

typealias HeaderField = (name: String, value: String)

enum QPACKError: Error, Equatable, CustomStringConvertible {
    case truncated
    case dynamicTableReference
    case badStaticIndex(UInt64)
    case huffman
    case integerOverflow
    case tooLarge

    var description: String {
        switch self {
        case .truncated: "field section truncated"
        case .dynamicTableReference: "dynamic table reference, but the table's capacity is 0"
        case .badStaticIndex(let index): "static index \(index) out of range"
        case .huffman: "bad Huffman string"
        case .integerOverflow: "prefix integer overflow"
        case .tooLarge: "field section too large"
        }
    }
}

enum QPACK {
    /// The most a decoded field section may hold, names and values together: far more than a
    /// browser's CONNECT carries (about 150 bytes from WebKit 27.2).
    static let maxDecodedSize = 8 * 1024

    // MARK: Prefix integers (RFC 7541, section 5.1)

    static func decodeInteger(_ reader: inout ByteReader, first: UInt8, prefixBits: Int) throws -> UInt64 {
        let mask = UInt8((1 << prefixBits) - 1)
        var value = UInt64(first & mask)
        guard value == UInt64(mask) else { return value }
        var shift: UInt64 = 0
        while true {
            guard let byte = reader.byte() else { throw QPACKError.truncated }
            guard shift <= 56 else { throw QPACKError.integerOverflow }
            value += UInt64(byte & 0x7f) << shift
            shift += 7
            if byte & 0x80 == 0 { return value }
        }
    }

    static func encodeInteger(_ value: UInt64, prefixBits: Int, flags: UInt8) -> [UInt8] {
        let max = UInt64((1 << prefixBits) - 1)
        if value < max { return [flags | UInt8(value)] }
        var out: [UInt8] = [flags | UInt8(max)]
        var rest = value - max
        while rest >= 128 {
            out.append(UInt8(rest & 0x7f) | 0x80)
            rest >>= 7
        }
        out.append(UInt8(rest))
        return out
    }

    /// A string literal whose length prefix starts in `first`; `huffmanBit` is its H flag.
    static func decodeString(_ reader: inout ByteReader, first: UInt8, prefixBits: Int, huffmanBit: UInt8) throws
        -> String
    {
        let length = try decodeInteger(&reader, first: first, prefixBits: prefixBits)
        guard length <= UInt64(maxDecodedSize) else { throw QPACKError.tooLarge }
        guard let raw = reader.take(length) else { throw QPACKError.truncated }
        let bytes = first & huffmanBit != 0 ? try Huffman.decode(raw) : raw
        return String(decoding: bytes, as: UTF8.self)
    }

    static func staticEntry(_ index: UInt64) throws -> HeaderField {
        guard index < UInt64(QPACKTables.staticTable.count) else { throw QPACKError.badStaticIndex(index) }
        return QPACKTables.staticTable[Int(index)]
    }

    // MARK: Decoding (RFC 9204, section 4.5)

    static func decodeFieldSection(_ bytes: [UInt8]) throws -> [HeaderField] {
        var reader = ByteReader(bytes)
        guard let b0 = reader.byte() else { throw QPACKError.truncated }
        let requiredInsertCount = try decodeInteger(&reader, first: b0, prefixBits: 8)
        guard let b1 = reader.byte() else { throw QPACKError.truncated }
        _ = try decodeInteger(&reader, first: b1, prefixBits: 7)  // Delta Base: no meaning without a table
        guard requiredInsertCount == 0 else { throw QPACKError.dynamicTableReference }

        var fields: [HeaderField] = []
        var size = 0
        while let byte = reader.byte() {
            let field: HeaderField
            if byte & 0x80 != 0 {  // 1Txxxxxx: indexed field line
                let index = try decodeInteger(&reader, first: byte, prefixBits: 6)
                guard byte & 0x40 != 0 else { throw QPACKError.dynamicTableReference }
                field = try staticEntry(index)
            } else if byte & 0x40 != 0 {  // 01NTxxxx: literal with a name reference
                let index = try decodeInteger(&reader, first: byte, prefixBits: 4)
                guard byte & 0x10 != 0 else { throw QPACKError.dynamicTableReference }
                let name = try staticEntry(index).name
                guard let valueByte = reader.byte() else { throw QPACKError.truncated }
                field = (name, try decodeString(&reader, first: valueByte, prefixBits: 7, huffmanBit: 0x80))
            } else if byte & 0x20 != 0 {  // 001NHxxx: literal with a literal name
                let name = try decodeString(&reader, first: byte, prefixBits: 3, huffmanBit: 0x08)
                guard let valueByte = reader.byte() else { throw QPACKError.truncated }
                field = (name, try decodeString(&reader, first: valueByte, prefixBits: 7, huffmanBit: 0x80))
            } else {  // 0001xxxx and 0000Nxxx: post-base references, dynamic table only
                throw QPACKError.dynamicTableReference
            }
            size += field.name.utf8.count + field.value.utf8.count
            guard size <= maxDecodedSize else { throw QPACKError.tooLarge }
            fields.append(field)
        }
        return fields
    }

    // MARK: Encoding (a static table match, else plain literals; no Huffman)

    static func encodeFieldSection(_ fields: [HeaderField]) -> [UInt8] {
        var out: [UInt8] = [0x00, 0x00]  // Required Insert Count 0, Delta Base 0
        let table = QPACKTables.staticTable
        for field in fields {
            if let exact = table.firstIndex(where: { $0.name == field.name && $0.value == field.value }) {
                out += encodeInteger(UInt64(exact), prefixBits: 6, flags: 0xc0)  // 11xxxxxx: static
            } else if let named = table.firstIndex(where: { $0.name == field.name }) {
                out += encodeInteger(UInt64(named), prefixBits: 4, flags: 0x50)  // 0101xxxx: N=0, static
                out += encodeInteger(UInt64(field.value.utf8.count), prefixBits: 7, flags: 0x00)
                out += Array(field.value.utf8)
            } else {
                out += encodeInteger(UInt64(field.name.utf8.count), prefixBits: 3, flags: 0x20)  // 0010 0xxx
                out += Array(field.name.utf8)
                out += encodeInteger(UInt64(field.value.utf8.count), prefixBits: 7, flags: 0x00)
                out += Array(field.value.utf8)
            }
        }
        return out
    }
}

/// The canonical Huffman code of RFC 7541, which QPACK uses for string literals. Decoding only.
enum Huffman {
    /// (bit length << 32 | code) to symbol.
    private static let lookup: [UInt64: Int] = {
        var map: [UInt64: Int] = [:]
        for (symbol, entry) in QPACKTables.huffmanCodes.enumerated() {
            map[UInt64(entry.length) << 32 | UInt64(entry.code)] = symbol
        }
        return map
    }()

    static func decode(_ input: [UInt8]) throws -> [UInt8] {
        var out: [UInt8] = []
        var code: UInt64 = 0
        var length: UInt64 = 0
        for byte in input {
            for bit in (0..<8).reversed() {
                code = code << 1 | UInt64((byte >> UInt8(bit)) & 1)
                length += 1
                if let symbol = lookup[length << 32 | code] {
                    guard symbol != 256 else { throw QPACKError.huffman }  // EOS inside a string
                    out.append(UInt8(symbol))
                    code = 0
                    length = 0
                } else if length > 30 {
                    throw QPACKError.huffman
                }
            }
        }
        // Padding: fewer than 8 bits, all ones (the start of EOS).
        guard length < 8, code == (1 << length) - 1 else { throw QPACKError.huffman }
        return out
    }
}
