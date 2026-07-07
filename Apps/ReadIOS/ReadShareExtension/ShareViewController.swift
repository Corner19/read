import Foundation
import ReadShareImport
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private var didStart = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didStart else {
            return
        }
        didStart = true
        Task { @MainActor in
            await handleSharedItems()
        }
    }

    @MainActor
    private func handleSharedItems() async {
        do {
            guard let payload = try await firstSupportedPayload() else {
                extensionContext?.completeRequest(returningItems: nil)
                return
            }
            let context = extensionContext
            if let directOpenURL = payload.directOpenURL {
                context?.open(directOpenURL) { _ in
                    context?.completeRequest(returningItems: nil)
                }
                return
            }
            let store = try ShareImportPayloadStore.appGroup()
            let metadata = try store.save(
                data: payload.data,
                fileName: payload.fileName,
                suggestedKind: payload.suggestedKind
            )
            let url = try ShareImportURLBuilder().url(for: metadata)
            context?.open(url) { _ in
                context?.completeRequest(returningItems: nil)
            }
        } catch {
            extensionContext?.cancelRequest(withError: error)
        }
    }

    private func firstSupportedPayload() async throws -> ShareExtensionPayload? {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let providers = items.flatMap { $0.attachments ?? [] }

        for provider in providers {
            if let payload = try await filePayload(from: provider, type: .json) {
                return payload
            }
            if let payload = try await filePayload(from: provider, type: .zip) {
                return payload
            }
            if let payload = try await filePayload(from: provider, type: .data) {
                return payload
            }
            if let payload = try await urlPayload(from: provider) {
                return payload
            }
            if let payload = try await textPayload(from: provider) {
                return payload
            }
        }

        return nil
    }

    private func filePayload(from provider: NSItemProvider, type: UTType) async throws -> ShareExtensionPayload? {
        guard provider.hasItemConformingToTypeIdentifier(type.identifier) else {
            return nil
        }
        return try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let url else {
                    continuation.resume(returning: nil)
                    return
                }
                do {
                    let data = try Data(contentsOf: url)
                    continuation.resume(returning: ShareExtensionPayload(
                        data: data,
                        fileName: url.lastPathComponent,
                        suggestedKind: ShareExtensionPayload.suggestedKind(fileName: url.lastPathComponent)
                    ))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func urlPayload(from provider: NSItemProvider) async throws -> ShareExtensionPayload? {
        guard provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) else {
            return nil
        }
        return try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let url = item as? URL else {
                    continuation.resume(returning: nil)
                    return
                }
                do {
                    let openURL = try ShareImportURLBuilder().addBookURL(for: url)
                    continuation.resume(returning: ShareExtensionPayload(
                        data: Data(),
                        fileName: nil,
                        suggestedKind: .unknown,
                        directOpenURL: openURL
                    ))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func textPayload(from provider: NSItemProvider) async throws -> ShareExtensionPayload? {
        guard provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) else {
            return nil
        }
        return try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let text = item as? String else {
                    continuation.resume(returning: nil)
                    return
                }
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let fileName = trimmed.hasPrefix("{") || trimmed.hasPrefix("[") ? "shared-import.json" : "shared-import.txt"
                continuation.resume(returning: ShareExtensionPayload(
                    data: Data(text.utf8),
                    fileName: fileName,
                    suggestedKind: ShareExtensionPayload.suggestedKind(fileName: fileName)
                ))
            }
        }
    }
}

private struct ShareExtensionPayload {
    var data: Data
    var fileName: String?
    var suggestedKind: ShareImportSuggestedKind
    var directOpenURL: URL? = nil

    static func suggestedKind(fileName: String?) -> ShareImportSuggestedKind {
        let lowercased = (fileName ?? "").lowercased()
        if lowercased.hasSuffix(".zip") {
            return .backup
        }
        if lowercased.contains("httptts") || lowercased.contains("tts") {
            return .tts
        }
        if lowercased.contains("replace") || lowercased.contains("purify") {
            return .replace
        }
        if lowercased.contains("booksource") || lowercased.contains("source") {
            return .bookSource
        }
        return .unknown
    }
}
