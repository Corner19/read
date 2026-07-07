import Foundation
import ReadCompatibility

public struct AndroidPreferenceEntry: Codable, Equatable, Sendable {
    public var key: String
    public var type: String
    public var value: JSONValue

    public init(key: String, type: String, value: JSONValue) {
        self.key = key
        self.type = type
        self.value = value
    }
}

public struct AndroidPreferenceFileEnvelope: Codable, Equatable, Sendable {
    public var fileName: String
    public var rawXML: String
    public var entries: [AndroidPreferenceEntry]

    public init(fileName: String, rawXML: String, entries: [AndroidPreferenceEntry]) {
        self.fileName = fileName
        self.rawXML = rawXML
        self.entries = entries
    }

    public init(fileName: String, data: Data) {
        let xml = String(data: data, encoding: .utf8) ?? ""
        self.init(
            fileName: fileName,
            rawXML: xml,
            entries: AndroidPreferenceXMLParser.parse(xml)
        )
    }

    public var id: String {
        fileName
    }

    public var keys: [String] {
        entries.map(\.key).sorted()
    }

    public func exportedData() -> Data {
        Data(rawXML.utf8)
    }
}

private final class AndroidPreferenceXMLParser: NSObject, XMLParserDelegate {
    private var entries = [AndroidPreferenceEntry]()
    private var currentStringName: String?
    private var currentStringText = ""
    private var currentSetName: String?
    private var currentSetValues = [JSONValue]()
    private var currentSetStringText: String?

    static func parse(_ xml: String) -> [AndroidPreferenceEntry] {
        guard let data = xml.data(using: .utf8) else {
            return []
        }
        let delegate = AndroidPreferenceXMLParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            return []
        }
        return delegate.entries
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        switch elementName {
        case "string":
            if currentSetName != nil, attributeDict["name"] == nil {
                currentSetStringText = ""
            } else if let name = attributeDict["name"] {
                currentStringName = name
                currentStringText = ""
            }
        case "int", "long", "float":
            appendNumber(name: attributeDict["name"], type: elementName, text: attributeDict["value"])
        case "boolean":
            appendBool(name: attributeDict["name"], text: attributeDict["value"])
        case "set":
            currentSetName = attributeDict["name"]
            currentSetValues = []
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if currentSetStringText != nil {
            currentSetStringText? += string
        } else if currentStringName != nil {
            currentStringText += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        switch elementName {
        case "string":
            if currentSetName != nil, let text = currentSetStringText {
                currentSetValues.append(.string(text))
                currentSetStringText = nil
            } else if let name = currentStringName {
                entries.append(AndroidPreferenceEntry(key: name, type: "string", value: .string(currentStringText)))
                currentStringName = nil
                currentStringText = ""
            }
        case "set":
            if let name = currentSetName {
                entries.append(AndroidPreferenceEntry(key: name, type: "set", value: .array(currentSetValues)))
            }
            currentSetName = nil
            currentSetValues = []
        default:
            break
        }
    }

    private func appendNumber(name: String?, type: String, text: String?) {
        guard let name, let text, let value = Double(text) else {
            return
        }
        entries.append(AndroidPreferenceEntry(key: name, type: type, value: .number(value)))
    }

    private func appendBool(name: String?, text: String?) {
        guard let name, let text else {
            return
        }
        entries.append(AndroidPreferenceEntry(key: name, type: "boolean", value: .bool(text == "true")))
    }
}
