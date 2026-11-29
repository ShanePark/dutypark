import Foundation

/// The temporary files used to preview or share private attachments.  This is
/// deliberately separate from the offline cache: attachment downloads are
/// not durable app data and must be removed at every session boundary.
nonisolated protocol AttachmentTemporaryFilePurging: Sendable {
    func purge() async
}

nonisolated struct AttachmentTemporaryFileStore: AttachmentTemporaryFilePurging, Sendable {
    static let shared = Self()

    let directoryURL: URL

    init(directoryURL: URL? = nil) {
        self.directoryURL = directoryURL
            ?? FileManager.default.temporaryDirectory
                .appending(path: "DutyparkAttachments", directoryHint: .isDirectory)
    }

    func write(_ data: Data, for attachmentID: AttachmentID, filename: String) throws -> URL {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: directoryURL.path
        )

        // Quick Look titles the preview with the file name, so the file keeps the original
        // name and the attachment id names its folder. Each write gets a folder of its own:
        // two previews of one attachment must not remove each other's file.
        let folderURL = directoryURL.appending(
            path: "\(attachmentID.uuidString)-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(
            at: folderURL,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        let url = folderURL.appending(path: safeFilename(filename), directoryHint: .notDirectory)
        try data.write(
            to: url,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
        return url
    }

    func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        let folderURL = url.deletingLastPathComponent()
        // Only the per-write folder created by `write` goes, never the store itself.
        guard folderURL.standardizedFileURL.deletingLastPathComponent().path
            == directoryURL.standardizedFileURL.path else { return }
        try? FileManager.default.removeItem(at: folderURL)
    }

    func purge() async {
        try? FileManager.default.removeItem(at: directoryURL)
    }

    private func safeFilename(_ filename: String) -> String {
        let value = filename
            .components(separatedBy: .controlCharacters)
            .joined()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        // The name is now a whole path component, so "." and ".." must not reach it.
        return value.isEmpty || value == "." || value == ".." ? "attachment" : value
    }
}
