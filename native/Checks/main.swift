// Test runner: each check is a named closure; a failed expectation is printed and counted.
import Foundation
import KoiEngine

nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var checks: [(String, () throws -> Void)] = []
func check(_ name: String, _ body: @escaping () throws -> Void) { checks.append((name, body)) }
func expect(_ ok: Bool, _ msg: @autoclosure () -> String = "", file: String = #fileID, line: Int = #line) {
    if !ok { failures += 1; print("  FAIL \(file):\(line) \(msg())") }
}
let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")

setvbuf(stdout, nil, _IOLBF, 0)
registerSmoke()
registerAll()

let filter = CommandLine.arguments.dropFirst().first
var ran = 0
for (name, body) in checks where filter == nil || name.contains(filter!) {
    let before = failures
    do { try body() } catch { failures += 1; print("  FAIL thrown: \(error)") }
    ran += 1
    print(failures == before ? "PASS \(name)" : "FAIL \(name)")
}
print("\(ran) checks, \(failures) failures")
exit(failures == 0 && ran > 0 ? 0 : 1)
