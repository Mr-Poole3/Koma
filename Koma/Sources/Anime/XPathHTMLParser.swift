import Foundation

/// 基于系统 libxml2 的轻量 HTML XPath 解析器，专门兼容 KazumiRules 语法：
/// 在子节点上下文中执行以 `//` 开头的相对查询时，自动改写为 `.//`。
final class XPathDocument {
    private let doc: htmlDocPtr

    init?(html: String) {
        guard let data = html.data(using: .utf8), !data.isEmpty else { return nil }
        let parsed: htmlDocPtr? = data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: CChar.self) else { return nil }
            return koma_html_parse(base, Int32(data.count))
        }
        guard let d = parsed else { return nil }
        self.doc = d
    }

    deinit {
        xmlFreeDoc(doc)
    }

    func query(_ xpath: String, context: xmlNodePtr? = nil) -> [XPathNode] {
        let trimmed = xpath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let normalized = context == nil ? trimmed : Self.normalizeRelativeXPath(trimmed)

        let obj: xmlXPathObjectPtr? = normalized.withCString { cExpr in
            koma_xpath_eval(doc, context, cExpr)
        }
        guard let xpathObj = obj else { return [] }
        defer { xmlXPathFreeObject(xpathObj) }

        guard let nodeSet = xpathObj.pointee.nodesetval else { return [] }
        let count = Int(nodeSet.pointee.nodeNr)
        guard count > 0, let tab = nodeSet.pointee.nodeTab else { return [] }

        var results: [XPathNode] = []
        results.reserveCapacity(count)
        for i in 0..<count {
            if let ptr = tab[i] {
                results.append(XPathNode(doc: self, ptr: ptr))
            }
        }
        return results
    }

    /// KazumiRules 在子元素内写 `//a` 或 `//a | //li/a` 意为“当前节点子树内查找”，
    /// 而标准 libxml2 的 `//` 会回到文档根节点；这里按 `|` 分段将前导 `//` 改写为 `.//`。
    private static func normalizeRelativeXPath(_ expr: String) -> String {
        let parts = expr.components(separatedBy: "|")
        return parts.map { rawPart -> String in
            let p = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
            if p.hasPrefix("//") {
                return "." + p
            } else if p.hasPrefix("/") {
                return "." + p
            }
            return p
        }.joined(separator: " | ")
    }
}

struct XPathNode {
    /// 保持对所属 XPathDocument 的强引用，确保 xmlNodePtr 生命周期安全
    let doc: XPathDocument
    let ptr: xmlNodePtr

    var text: String {
        guard let content = xmlNodeGetContent(ptr) else { return "" }
        defer { koma_xml_free(content) }
        return String(cString: content).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func attr(_ name: String) -> String? {
        let val: UnsafeMutablePointer<xmlChar>? = name.withCString { cName in
            koma_xml_get_prop(ptr, cName)
        }
        guard let v = val else { return nil }
        defer { koma_xml_free(v) }
        return String(cString: v).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func query(_ xpath: String) -> [XPathNode] {
        doc.query(xpath, context: ptr)
    }
}

// MARK: - Lightweight JSONPath evaluator for KazumiRules API mode (e.g. lzizy.json)

enum JSONPathMini {
    /// 支持常见路径：`$`, `$.list[*]`, `$.list[0].vod_play_from`, `$.vod_name`
    static func eval(_ path: String, in root: Any) -> [Any] {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var body = trimmed
        if body.hasPrefix("$.") {
            body = String(body.dropFirst(2))
        } else if body == "$" {
            return [root]
        } else if body.hasPrefix("$") {
            body = String(body.dropFirst(1))
        }

        var current: [Any] = [root]
        let tokens = tokenize(body)
        for token in tokens {
            var next: [Any] = []
            for item in current {
                switch token {
                case .key(let k):
                    if let dict = item as? [String: Any], let v = dict[k] {
                        next.append(v)
                    }
                case .index(let idx):
                    if let arr = item as? [Any], idx >= 0, idx < arr.count {
                        next.append(arr[idx])
                    }
                case .wildcard:
                    if let arr = item as? [Any] {
                        next.append(contentsOf: arr)
                    } else if let dict = item as? [String: Any] {
                        next.append(contentsOf: dict.values)
                    }
                }
            }
            current = next
            if current.isEmpty { break }
        }
        return current
    }

    static func string(_ path: String, in root: Any) -> String {
        guard let first = eval(path, in: root).first else { return "" }
        if let s = first as? String { return s }
        if let n = first as? NSNumber { return n.stringValue }
        return "\(first)"
    }

    private enum Token {
        case key(String)
        case index(Int)
        case wildcard
    }

    private static func tokenize(_ expr: String) -> [Token] {
        var tokens: [Token] = []
        var buf = ""
        let chars = Array(expr)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "." {
                if !buf.isEmpty { tokens.append(.key(buf)); buf = "" }
                i += 1
            } else if ch == "[" {
                if !buf.isEmpty { tokens.append(.key(buf)); buf = "" }
                if let close = chars[(i + 1)...].firstIndex(of: "]") {
                    let inside = String(chars[(i + 1)..<close]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if inside == "*" {
                        tokens.append(.wildcard)
                    } else if let idx = Int(inside) {
                        tokens.append(.index(idx))
                    } else {
                        let unquoted = inside.trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
                        if !unquoted.isEmpty { tokens.append(.key(unquoted)) }
                    }
                    i = close + 1
                } else {
                    i += 1
                }
            } else {
                buf.append(ch)
                i += 1
            }
        }
        if !buf.isEmpty { tokens.append(.key(buf)) }
        return tokens
    }
}
