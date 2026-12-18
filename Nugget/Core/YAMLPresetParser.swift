import Foundation

/// A small YAML reader for the subset GoldenNugget desktop writes for v3
/// presets: block and flow mappings, block sequences, scalars, and `|`
/// block scalars.  It is intentionally limited to what a preset document
/// contains; it is not a general YAML implementation.
enum YAMLPresetParser {
    static func parse(_ text: String) -> [String: Any]? {
        var lines = text.components(separatedBy: "\n")
        // Drop a trailing empty line produced by the final newline.
        if lines.last == "" { lines.removeLast() }
        var index = 0
        let value = parseNode(lines: lines, index: &index, indent: 0)
        return value as? [String: Any]
    }

    // MARK: - Node dispatch

    private static func parseNode(lines: [String], index: inout Int, indent: Int) -> Any? {
        skipBlank(lines: lines, index: &index)
        guard index < lines.count else { return nil }
        let currentIndent = leadingSpaces(lines[index])
        if currentIndent < indent { return nil }
        let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- ") || trimmed == "-" {
            return parseSequence(lines: lines, index: &index, indent: currentIndent)
        }
        return parseMapping(lines: lines, index: &index, indent: currentIndent)
    }

    // MARK: - Mapping

    private static func parseMapping(lines: [String], index: inout Int, indent: Int) -> [String: Any] {
        var result: [String: Any] = [:]
        while index < lines.count {
            skipBlank(lines: lines, index: &index)
            if index >= lines.count { break }
            let line = lines[index]
            let currentIndent = leadingSpaces(line)
            if currentIndent < indent { break }
            if currentIndent > indent { break }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- ") || trimmed == "-" { break }
            if trimmed.hasPrefix("#") { index += 1; continue }

            guard let colon = findColon(trimmed) else {
                // Not a mapping line; stop.
                break
            }
            let key = String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces)
            let rest = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            index += 1

            if rest == "|" || rest == ">" || rest == "|-" || rest == ">-" {
                let scalar = parseBlockScalar(lines: lines, index: &index, indent: indent, folded: rest.hasPrefix(">"))
                result[key] = scalar
            } else if rest.isEmpty {
                let childIndex = firstNonBlank(lines: lines, from: index)
                if childIndex < lines.count {
                    let childIndent = leadingSpaces(lines[childIndex])
                    let childTrimmed = lines[childIndex].trimmingCharacters(in: .whitespaces)
                    if childTrimmed.hasPrefix("- ") || childTrimmed == "-" || childIndent > indent {
                        if let child = parseNode(lines: lines, index: &index, indent: childIndent) {
                            result[key] = child
                        } else {
                            result[key] = [:]
                        }
                    } else {
                        result[key] = NSNull()
                    }
                } else {
                    result[key] = NSNull()
                }
            } else {
                result[key] = parseScalar(rest)
            }
        }
        return result
    }

    // MARK: - Sequence

    private static func parseSequence(lines: [String], index: inout Int, indent: Int) -> [Any] {
        var result: [Any] = []
        while index < lines.count {
            skipBlank(lines: lines, index: &index)
            if index >= lines.count { break }
            let line = lines[index]
            let currentIndent = leadingSpaces(line)
            if currentIndent < indent { break }
            if currentIndent > indent { break }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("- ") || trimmed == "-" else { break }
            let itemText = trimmed == "-" ? "" : String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            index += 1
            if itemText.isEmpty {
                let childIndent = nextIndent(lines: lines, from: index)
                if childIndent > indent {
                    if let child = parseNode(lines: lines, index: &index, indent: childIndent) {
                        result.append(child)
                    } else {
                        result.append(NSNull())
                    }
                } else {
                    result.append(NSNull())
                }
            } else {
                result.append(parseScalar(itemText))
            }
        }
        return result
    }

    // MARK: - Block scalar

    private static func parseBlockScalar(lines: [String], index: inout Int, indent: Int, folded: Bool) -> String {
        var collected: [String] = []
        let baseIndent = indent + 2
        while index < lines.count {
            let line = lines[index]
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                collected.append("")
                index += 1
                continue
            }
            let currentIndent = leadingSpaces(line)
            if currentIndent < baseIndent { break }
            collected.append(String(line.dropFirst(currentIndent)))
            index += 1
        }
        // Remove common leading indentation already stripped; join.
        if folded {
            return collected.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Trim trailing empty lines to one newline as YAML does for `|-`? Keep simple.
        while collected.last == "" { collected.removeLast() }
        return collected.joined(separator: "\n")
    }

    // MARK: - Scalars

    private static func parseScalar(_ text: String) -> Any {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty || t == "null" || t == "~" { return NSNull() }
        if t == "true" || t == "True" || t == "TRUE" { return true }
        if t == "false" || t == "False" || t == "FALSE" { return false }
        if t.hasPrefix("\"") && t.hasSuffix("\"") && t.count >= 2 {
            return String(t.dropFirst().dropLast())
                .replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\\\"", with: "\"")
        }
        if t.hasPrefix("'") && t.hasSuffix("'") && t.count >= 2 {
            return String(t.dropFirst().dropLast())
        }
        if let i = Int(t) { return i }
        if let d = Double(t) { return d }
        if t.hasPrefix("{") || t.hasPrefix("[") {
            if let data = t.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) {
                return obj
            }
        }
        return t
    }

    // MARK: - Helpers

    private static func leadingSpaces(_ line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " { count += 1 } else { break }
        }
        return count
    }

    private static func skipBlank(lines: [String], index: inout Int) {
        while index < lines.count {
            let t = lines[index].trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") { index += 1 } else { break }
        }
    }

    private static func nextIndent(lines: [String], from: Int) -> Int {
        var i = from
        while i < lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if !t.isEmpty && !t.hasPrefix("#") {
                return leadingSpaces(lines[i])
            }
            i += 1
        }
        return 0
    }

    private static func firstNonBlank(lines: [String], from: Int) -> Int {
        var i = from
        while i < lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if !t.isEmpty && !t.hasPrefix("#") { return i }
            i += 1
        }
        return lines.count
    }

    private static func findColon(_ text: String) -> String.Index? {
        var inSingle = false
        var inDouble = false
        for (idx, ch) in text.enumerated() {
            if ch == "'" && !inDouble { inSingle.toggle() }
            else if ch == "\"" && !inSingle { inDouble.toggle() }
            else if ch == ":" && !inSingle && !inDouble {
                // ensure followed by space or end
                let nextIndex = text.index(text.startIndex, offsetBy: idx + 1)
                if nextIndex == text.endIndex || text[nextIndex] == " " || text[nextIndex] == "\t" {
                    return text.index(text.startIndex, offsetBy: idx)
                }
            }
        }
        return nil
    }
}
