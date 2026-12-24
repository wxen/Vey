// SPDX-License-Identifier: MIT
import Foundation

/// Read only the main document, visible worksheets and presentation slides.
/// Embedded objects, external links and executable spreadsheet formulas are never opened.
enum OfficeReader {
    static func read(_ data: Data, ext: String, into output: DocumentText) throws {
        var archive = try OfficeArchive(data)
        if ["odt", "ods", "odp"].contains(ext) {
            let document = OfficeXML(.openDocument, output)
            try document.parse(archive.read("content.xml"))
            return
        }
        if ext == "docx" {
            let document = OfficeXML(.body, output)
            try document.parse(archive.read("word/document.xml"))
            return
        }
        let sheet = ext == "xlsx"
        let root = sheet ? "xl" : "ppt"
        let main = sheet ? "workbook.xml" : "presentation.xml"
        let prefix = root + (sheet ? "/worksheets/" : "/slides/")
        let index = OfficeXML(sheet ? .workbook : .slides, output)
        try index.parse(archive.read(root + "/" + main))
        let relationships = OfficeXML(.relationships, output)
        try relationships.parse(archive.read(root + "/_rels/" + main + ".rels"))
        let strings = OfficeXML(.shared, output)
        if sheet, archive.contains("xl/sharedStrings.xml") {
            try strings.parse(archive.read("xl/sharedStrings.xml"))
        }
        for (i, item) in index.parts.enumerated() {
            try Task.checkCancellation()
            if output.full || i >= 128 {
                output.markOmitted()
                break
            }
            guard let target = relationships.links[item.id] else { throw VeyFault.invalidFile }
            let path: String
            if target.hasPrefix("/") {
                path = String(target.dropFirst())
            } else if target.hasPrefix("./") {
                path = root + "/" + target.dropFirst(2)
            } else {
                path = root + "/" + target
            }
            guard path.hasPrefix(prefix), path.hasSuffix(".xml"),
                !path.dropFirst(prefix.count).contains("/"), !path.contains("\\"),
                !path.contains("..")
            else { throw VeyFault.invalidFile }
            let part = OfficeXML(sheet ? .sheet : .body, output)
            part.heading = sheet ? "\n\n## \(item.name)\n" : "\n\n[\(i+1)]\n"
            part.shared = strings.shared
            try part.parse(archive.read(path))
        }
    }
}

private final class OfficeXML: NSObject, XMLParserDelegate {
    enum Mode { case body, workbook, slides, relationships, shared, sheet, openDocument }
    let mode: Mode
    let output: DocumentText
    var parts: [(id: String, name: String)] = []
    var links: [String: String] = [:]
    var shared: [String] = []
    var heading = ""
    private var elements: [String] = []
    private var nodeCount = 0
    private var skippedDepth: Int?
    private var exhausted = false
    private var failed = false
    private var buffer = ""
    private var cellType = ""
    private var column = 0, previousColumn = 0
    private var hiddenColumns = IndexSet()
    private var insideCell = false
    private var formula = ""
    private var paragraphDepth = 0
    private var odfCell = false
    private var repeatColumns = 1

    init(_ mode: Mode, _ output: DocumentText) {
        self.mode = mode
        self.output = output
    }

    func parse(_ data: Data) throws {
        try Task.checkCancellation()
        // Office XML is UTF-8. Refuse other encodings and reject DTD declarations
        // before Foundation can attempt to expand a user-supplied entity.
        guard !data.contains(0), String(data: data, encoding: .utf8) != nil,
            data.range(of: Data("<!DOCTYPE".utf8)) == nil,
            data.range(of: Data("<!ENTITY".utf8)) == nil
        else { throw VeyFault.invalidFile }
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = self
        let valid = parser.parse()
        try Task.checkCancellation()
        guard !failed, valid || exhausted else { throw VeyFault.invalidFile }
    }

    private func invalid(_ parser: XMLParser) {
        failed = true
        parser.abortParsing()
    }

    private func emit(_ text: String) {
        guard !text.isEmpty else { return }
        if !heading.isEmpty {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
            output.append(heading)
            heading = ""
        }
        output.append(text)
    }

    private func check(_ parser: XMLParser) -> Bool {
        if output.full {
            output.markOmitted()
            exhausted = true
            parser.abortParsing()
            return false
        }
        if Task.isCancelled {
            parser.abortParsing()
            return false
        }
        return !failed
    }

    private func number(_ reference: String) -> Int? {
        var value = 0
        for byte in reference.utf8 {
            if byte >= 48 && byte <= 57 { break }
            guard byte >= 65, byte <= 90 else { return nil }
            value = value * 26 + Int(byte) - 64
            if value > 16_384 { return nil }
        }
        return value > 0 ? value : nil
    }

    func parser(
        _ parser: XMLParser, didStartElement elementName: String,
        namespaceURI: String?, qualifiedName qName: String?, attributes attrs: [String: String]
    ) {
        guard check(parser) else { return }
        nodeCount += 1
        guard nodeCount <= 350_000, elements.count < 128, attrs.count < 128 else {
            invalid(parser)
            return
        }
        let name = elementName.split(separator: ":").last.map(String.init) ?? ""
        elements.append(name)
        if skippedDepth != nil { return }
        if mode == .body && ["vanish", "webHidden", "specVanish"].contains(name),
            !["false", "0", "off"].contains(attrs["w:val"] ?? ""),
            let run = elements.lastIndex(of: "r")
        {
            skippedDepth = run + 1
            return
        }
        if ["del", "moveFrom", "rPh"].contains(name)
            || (name == "sld" && ["0", "false"].contains(attrs["show"] ?? ""))
        {
            skippedDepth = elements.count
            return
        }
        switch mode {
        case .openDocument:
            if ["annotation", "tracked-changes", "hidden-text", "notes", "scripts", "binary-data"].contains(
                name)
                || ["collapse", "filter"].contains(attrs["table:visibility"] ?? "")
            {
                skippedDepth = elements.count
                return
            }
            guard elements.contains("body") else { return }
            switch name {
            case "p", "h": paragraphDepth += 1
            case "line-break": emit("\n")
            case "tab": emit("\t")
            case "s":
                let n = Int(attrs["text:c"] ?? "1") ?? 1
                emit(String(repeating: " ", count: max(1, min(n, 128))))
            case "table-row": previousColumn = 0
            case "table-cell":
                odfCell = true
                repeatColumns = max(1, min(Int(attrs["table:number-columns-repeated"] ?? "1") ?? 1, 32))
                if previousColumn > 0 { emit(String(repeating: "\t", count: previousColumn)) }
            default: break
            }
        case .relationships:
            if name == "Relationship", attrs["TargetMode"] != "External",
                let id = attrs["Id"], let path = attrs["Target"]
            {
                guard id.utf8.count <= 256, path.utf8.count <= 1024, links.count < 8192,
                    links[id] == nil
                else {
                    invalid(parser)
                    return
                }
                links[id] = path
            }
        case .workbook, .slides:
            if name == (mode == .workbook ? "sheet" : "sldId"),
                !["hidden", "veryHidden"].contains(attrs["state"] ?? "")
            {
                guard let id = attrs["r:id"] ?? attrs.first(where: { $0.key.hasSuffix(":id") })?.value,
                    !id.isEmpty, id.utf8.count <= 256,
                    parts.count < 8192
                else {
                    invalid(parser)
                    return
                }
                parts.append((id, String((attrs["name"] ?? id).prefix(128))))
            }
        case .body:
            if name == "tab" { emit("\t") }
            if name == "br" || name == "cr" { emit("\n") }
        case .shared:
            if name == "si" { buffer = "" }
        case .sheet:
            let hidden = ["1", "true"].contains(attrs["hidden"] ?? "")
            if name == "col" && hidden {
                guard let minCol = Int(attrs["min"] ?? ""), let maxCol = Int(attrs["max"] ?? ""),
                    minCol > 0, minCol <= maxCol, maxCol <= 16_384
                else {
                    invalid(parser)
                    return
                }
                hiddenColumns.insert(integersIn: minCol...maxCol)
            }
            if name == "row" {
                if hidden {
                    skippedDepth = elements.count
                    return
                }
                previousColumn = 0
                column = 0
            }
            if name == "c" {
                if let ref = attrs["r"] {
                    guard let index = number(ref) else {
                        invalid(parser)
                        return
                    }
                    column = index
                } else {
                    column += 1
                }
                guard column <= 16_384 else {
                    invalid(parser)
                    return
                }
                if hiddenColumns.contains(column) {
                    skippedDepth = elements.count
                    return
                }
                insideCell = true
                cellType = attrs["t"] ?? "n"
                buffer = ""
                formula = ""
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard skippedDepth == nil, let name = elements.last, check(parser) else { return }
        if mode == .body && name == "t" {
            emit(string)
            return
        }
        if mode == .openDocument && paragraphDepth > 0 {
            emit(string)
            return
        }
        if mode == .shared && name == "t" || mode == .sheet && insideCell && (name == "v" || name == "t") {
            guard buffer.utf8.count + string.utf8.count <= 256 * 1024 else {
                invalid(parser)
                return
            }
            buffer += string
        } else if mode == .sheet && insideCell && name == "f" {
            guard formula.utf8.count + string.utf8.count <= 32 * 1024 else {
                invalid(parser)
                return
            }
            formula += string
        }
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        guard let text = String(data: data, encoding: .utf8) else {
            invalid(parser)
            return
        }
        self.parser(parser, foundCharacters: text)
    }

    func parser(
        _ parser: XMLParser, didEndElement elementName: String,
        namespaceURI: String?, qualifiedName qName: String?
    ) {
        guard let name = elements.last else {
            invalid(parser)
            return
        }
        defer { elements.removeLast() }
        if let level = skippedDepth {
            if elements.count == level { skippedDepth = nil }
            return
        }
        switch mode {
        case .openDocument:
            if (name == "p" || name == "h") && paragraphDepth > 0 {
                paragraphDepth -= 1
                if !odfCell { emit("\n") }
            }
            if name == "table-cell" {
                odfCell = false
                previousColumn = repeatColumns
            }
            if name == "table-row" { emit("\n") }
        case .body:
            if name == "p" { emit("\n") }
        case .shared:
            if name == "si" {
                guard shared.count < 100_000 else {
                    invalid(parser)
                    return
                }
                shared.append(buffer)
            }
        case .sheet:
            if name == "c" && insideCell {
                insideCell = false
                var value = buffer
                if cellType == "s" {
                    guard let id = Int(buffer), shared.indices.contains(id) else {
                        invalid(parser)
                        return
                    }
                    value = shared[id]
                } else if cellType == "b" && (buffer == "1" || buffer == "0") {
                    value = buffer == "1" ? "TRUE" : "FALSE"
                } else if buffer.isEmpty && !formula.isEmpty {
                    value = "=" + formula
                }
                guard !value.isEmpty else { return }
                let gap = column - previousColumn - (previousColumn == 0 ? 1 : 0)
                if gap > 32 {
                    emit("\t[\(column)] ")
                } else if gap > 0 {
                    emit(String(repeating: "\t", count: gap))
                }
                emit(value)
                previousColumn = column
            }
            if name == "row" && previousColumn > 0 { emit("\n") }
        default: break
        }
    }
}
