import Foundation
import SwiftUI
import UniformTypeIdentifiers

public struct ReaderBookmarkExportDocument: FileDocument, Equatable {
    public static var markdownContentType: UTType {
        UTType(filenameExtension: "md") ?? .plainText
    }

    public static var readableContentTypes: [UTType] { [.json, markdownContentType, .plainText] }
    public static var writableContentTypes: [UTType] { [.json, markdownContentType, .plainText] }

    public var data: Data

    public init(data: Data = Data()) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
