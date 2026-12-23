import Darwin
import Foundation
import WebKit

@MainActor
final class WebDownloads: NSObject, WKDownloadDelegate {
    private struct Destination {
        let downloads: URL
        let staging: URL
        let filename: String

        var temporaryFile: URL { staging.appendingPathComponent("download", isDirectory: false) }
    }

    private struct Transfer {
        let download: WKDownload
        var destination: Destination?
    }

    private let onFailure: (String) -> Void
    private let onSuccess: (URL) -> Void
    private var transfers: [ObjectIdentifier: Transfer] = [:]

    init(onFailure: @escaping (String) -> Void, onSuccess: @escaping (URL) -> Void) {
        self.onFailure = onFailure
        self.onSuccess = onSuccess
    }

    func begin(_ download: WKDownload) {
        let id = ObjectIdentifier(download)
        guard transfers[id] == nil else { return }
        transfers[id] = Transfer(download: download)
        download.delegate = self
    }

    func cancelAll() async {
        let cancelled = transfers.values
        transfers.removeAll()
        for transfer in cancelled {
            _ = await transfer.download.cancel()
            if let directory = transfer.destination?.staging {
                removeStagingDirectory(directory)
            }
        }
    }

    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String
    ) async -> URL? {
        let id = ObjectIdentifier(download)
        guard transfers[id] != nil else { return nil }
        if let destination = transfers[id]?.destination { return destination.temporaryFile }
        do {
            let files = FileManager.default
            let downloads = try files.url(for: .downloadsDirectory, in: .userDomainMask,
                                          appropriateFor: nil, create: true)
            let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                        appropriateFor: downloads, create: true)
            let destination = Destination(downloads: downloads, staging: staging,
                                          filename: Self.safeFilename(suggestedFilename))
            transfers[id]?.destination = destination
            return destination.temporaryFile
        } catch {
            transfers.removeValue(forKey: id)
            onFailure(L10n.text("Не удалось подготовить файл. Проверьте доступ к папке «Загрузки»."))
            return nil
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let transfer = transfers.removeValue(forKey: ObjectIdentifier(download)) else { return }
        guard let destination = transfer.destination else {
            onFailure(L10n.text("Не удалось определить место сохранения файла."))
            return
        }
        defer { removeStagingDirectory(destination.staging) }
        do {
            let file = try Self.publish(destination.temporaryFile, in: destination.downloads,
                                        filename: destination.filename)
            onSuccess(file)
        } catch {
            onFailure(L10n.text("Не удалось сохранить файл в папку «Загрузки»."))
        }
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        guard let transfer = transfers.removeValue(forKey: ObjectIdentifier(download)) else { return }
        if let directory = transfer.destination?.staging {
            removeStagingDirectory(directory)
        }
        let details = error as NSError
        if details.domain != NSURLErrorDomain || details.code != NSURLErrorCancelled {
            onFailure(L10n.text("Загрузка файла прервалась. Попробуйте скачать его ещё раз."))
        }
    }

    private func removeStagingDirectory(_ directory: URL) {
        try? FileManager.default.removeItem(at: directory)
    }

    nonisolated static func safeFilename(_ suggested: String) -> String {
        let component = suggested.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        let cleaned = String(component.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && $0 != ":"
        }).trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        guard !cleaned.isEmpty else { return L10n.text("Загрузка") }
        let name = cleaned as NSString
        let shortExtension = prefixOfUTF8(name.pathExtension, limit: 32)
        let prefix = shortExtension.isEmpty ? cleaned : name.deletingPathExtension
        let stem = prefixOfUTF8(prefix, limit: 200)
        let visibleStem = stem.isEmpty ? L10n.text("Загрузка") : stem
        return shortExtension.isEmpty ? visibleStem : visibleStem + "." + shortExtension
    }

    private nonisolated static func prefixOfUTF8(_ value: String, limit: Int) -> String {
        var result = ""
        var remaining = limit
        for character in value {
            let width = String(character).utf8.count
            guard width <= remaining else { break }
            result.append(character)
            remaining -= width
        }
        return result
    }

    nonisolated static func publish(_ temporaryFile: URL, in directory: URL, filename: String) throws -> URL {
        let safeName = safeFilename(filename)
        let name = safeName as NSString
        let stem = name.deletingPathExtension
        let suffix = name.pathExtension.isEmpty ? "" : "." + name.pathExtension
        for number in 1...10_000 {
            let candidate = number == 1 ? safeName : "\(stem) (\(number))\(suffix)"
            let destination = directory.appendingPathComponent(candidate, isDirectory: false)
            let status = renamex_np(temporaryFile.path, destination.path, UInt32(RENAME_EXCL))
            if status == 0 { return destination }
            let code = errno
            if code != EEXIST {
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
        }
        throw POSIXError(.EEXIST)
    }

    static func mediaCapturePermission(
        origin: WKSecurityOrigin, frame: WKFrameInfo, pageURL: URL?
    ) -> WKPermissionDecision {
        let host = origin.host.lowercased()
        guard frame.isMainFrame, origin.protocol.lowercased() == "https",
              origin.port == 0 || origin.port == 443,
              host == "chatgpt.com" || host == "www.chatgpt.com",
              let pageURL, pageURL.scheme?.lowercased() == "https",
              pageURL.host?.lowercased() == host, pageURL.port == nil || pageURL.port == 443,
              pageURL.user == nil, pageURL.password == nil else { return .deny }
        return .prompt
    }
}
