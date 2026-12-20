// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

import Testing
import TOML

/// RFC-0055: hostile input throws instead of crashing.
@Suite("Hostile input")
struct HostileInputTests {
    static func arrays(_ depth: Int) -> String {
        "a = " + String(repeating: "[", count: depth) + "1" + String(repeating: "]", count: depth) + "\n"
    }

    static func inlineTables(_ depth: Int) -> String {
        "a = " + String(repeating: "{b = ", count: depth) + "1" + String(repeating: "}", count: depth) + "\n"
    }

    static func segments(_ count: Int) -> String {
        Array(repeating: "a", count: count).joined(separator: ".")
    }

    @Test("the default limit is 128 levels")
    func defaultLimit() throws(TOMLError) {
        _ = try TOML.parse(Self.arrays(TOML.defaultMaxDepth))
        _ = try TOML.parse(Self.inlineTables(TOML.defaultMaxDepth))
        _ = try TOML.parse("[\(Self.segments(128))]\nx = 1\n")
        _ = try TOML.parse("\(Self.segments(129)) = 1\n")
        #expect(throws: TOMLError.nestingTooDeep(line: 1)) { try TOML.parse(Self.arrays(129)) }
        #expect(throws: TOMLError.nestingTooDeep(line: 1)) { try TOML.parse(Self.inlineTables(129)) }
        #expect(throws: TOMLError.nestingTooDeep(line: 1)) { try TOML.parse("[\(Self.segments(129))]\n") }
        #expect(throws: TOMLError.nestingTooDeep(line: 1)) { try TOML.parse("\(Self.segments(130)) = 1\n") }
    }

    @Test("a million levels throw instead of overflowing the stack")
    func hostileDepth() {
        #expect(throws: TOMLError.nestingTooDeep(line: 1)) { try TOML.parse(Self.arrays(1_000_000)) }
        #expect(throws: TOMLError.nestingTooDeep(line: 1)) { try TOML.parse(Self.inlineTables(1_000_000)) }
    }

    @Test("long table headers and dotted keys throw", arguments: [
        "[\(segments(200_000))]\nx = 1\n",
        "[[\(segments(200_000))]]\nx = 1\n",
        "\(segments(200_000)) = 1\n",
        "x = {\(segments(200_000)) = 1}\n",
    ])
    func longKeys(document: String) {
        #expect(throws: TOMLError.nestingTooDeep(line: 1)) { try TOML.parse(document) }
    }

    @Test("levels add up across headers, dotted keys and values")
    func combined() throws(TOMLError) {
        // Table at depth 2, dotted key adds 1, array adds 1, inline table adds 1: 5.
        let doc = "[a.b]\nc.d = [{e = 1}]\n"
        _ = try TOML.parse(doc, maxDepth: 5)
        #expect(throws: TOMLError.nestingTooDeep(line: 2)) { try TOML.parse(doc, maxDepth: 4) }
        // An array of tables is an array holding tables: two levels per segment at the end.
        _ = try TOML.parse("[[a]]\nx = 1\n", maxDepth: 2)
        #expect(throws: TOMLError.nestingTooDeep(line: 1)) { try TOML.parse("[[a]]\nx = 1\n", maxDepth: 1) }
        // Walking through an array of tables counts the array too.
        #expect(throws: TOMLError.nestingTooDeep(line: 3)) { try TOML.parse("[[a]]\n\n[a.b]\n", maxDepth: 2) }
        _ = try TOML.parse("[[a]]\n\n[a.b]\n", maxDepth: 3)
    }

    @Test("maxDepth is configurable; 0 allows top-level scalars only")
    func custom() throws(TOMLError) {
        #expect(try TOML.parse("a = 1\n", maxDepth: 0) == .table([.init(key: "a", value: .integer(1))]))
        #expect(throws: TOMLError.nestingTooDeep(line: 1)) { try TOML.parse("a = []\n", maxDepth: 0) }
        #expect(throws: TOMLError.nestingTooDeep(line: 1)) { try TOML.parse("a = {}\n", maxDepth: 0) }
        #expect(throws: TOMLError.nestingTooDeep(line: 1)) { try TOML.parse("[t]\n", maxDepth: 0) }
        #expect(throws: TOMLError.nestingTooDeep(line: 1)) { try TOML.parse("a.b = 1\n", maxDepth: 0) }
    }

    @Test("depth is released when a container closes")
    func siblings() throws(TOMLError) {
        let items = Array(repeating: "[1]", count: 1000).joined(separator: ", ")
        let tables = Array(repeating: "{x = 1}", count: 1000).joined(separator: ", ")
        var doc = "a = [\(items)]\nb = [\(tables)]\n"
        for i in 0..<100 { doc += "[t\(i).u]\nv = [1]\n" }
        guard case .table(let entries) = try TOML.parse(doc, maxDepth: 3) else {
            Issue.record("expected a table"); return
        }
        #expect(entries.count == 102)
    }
}
