import Foundation

/// A JSON value read with exact doubles. JSONSerialization rounds some doubles by one ulp
/// (it goes through NSDecimalNumber), which would hide or fake a mismatch.
indirect enum J: Decodable {
    case n(Double), s(String), b(Bool), a([J]), o([String: J]), null
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .b(v) }
        else if let v = try? c.decode(Double.self) { self = .n(v) }
        else if let v = try? c.decode(String.self) { self = .s(v) }
        else if let v = try? c.decode([J].self) { self = .a(v) }
        else { self = .o(try c.decode([String: J].self)) }
    }
    var d: Double { if case .n(let v) = self { return v }; if case .b(let v) = self { return v ? 1 : 0 }; return .nan }
    var str: String { if case .s(let v) = self { return v }; return "" }
    var arr: [J] { if case .a(let v) = self { return v }; return [] }
    var obj: [String: J] { if case .o(let v) = self { return v }; return [:] }
    subscript(_ k: String) -> J { obj[k] ?? .null }
    subscript(_ i: Int) -> J { arr[i] }
    var isNull: Bool { if case .null = self { return true }; return false }
}
func loadJ(_ name: String) -> J {
    let d = try! Data(contentsOf: fixtures.appendingPathComponent(name))
    return try! JSONDecoder().decode(J.self, from: d)
}
