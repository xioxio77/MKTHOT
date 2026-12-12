import Foundation
import MKTHOTCore

extension WorkbenchModel {
    @discardableResult
    func saveOriginalCapture(_ capture: OriginalCapture) -> Bool {
        guard capture.path.hasPrefix("/"), !capture.path.contains("\0"),
              !capture.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else {
            errorMessage = "照片或截图必须引用安全的本机绝对路径。"
            return false
        }
        let path = URL(fileURLWithPath: capture.path).standardizedFileURL.path
        var value = capture
        value.path = path
        value.title = value.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        return mutate {
            try store.editOriginals { originals in
                if let index = originals.captures.firstIndex(where: { $0.id == value.id }) {
                    originals.captures[index] = value
                } else {
                    originals.captures.append(value)
                }
            }
        }
    }

    @discardableResult
    func removeOriginalCapture(id: String) -> Bool {
        mutate { try store.editOriginals { $0.captures.removeAll { $0.id == id } } }
    }

    @discardableResult
    func saveOriginalVideo(_ video: ExternalVideoReference) -> Bool {
        let title = video.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = video.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty,
              let components = URLComponents(string: address),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              components.host?.isEmpty == false,
              video.timepoints.allSatisfy({ $0.seconds.isFinite && $0.seconds >= 0 && !$0.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        else {
            errorMessage = "视频需要标题、有效的 HTTP(S) 外链，以及非负时间点和笔记。"
            return false
        }
        var value = video
        value.title = title
        value.url = address
        value.cover = value.cover?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        value.timepoints = value.timepoints.map {
            VideoTimepointNote(seconds: $0.seconds, note: $0.note.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return mutate {
            try store.editOriginals { originals in
                if let index = originals.videos.firstIndex(where: { $0.id == value.id }) {
                    originals.videos[index] = value
                } else {
                    originals.videos.append(value)
                }
            }
        }
    }

    @discardableResult
    func removeOriginalVideo(id: String) -> Bool {
        mutate { try store.editOriginals { $0.videos.removeAll { $0.id == id } } }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
