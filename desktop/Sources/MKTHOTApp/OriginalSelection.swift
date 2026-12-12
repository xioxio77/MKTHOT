enum OriginalSelection: Hashable, Identifiable {
    case article(String)
    case capture(String)
    case video(String)

    var id: String {
        switch self {
        case .article(let id): "article:\(id)"
        case .capture(let id): "capture:\(id)"
        case .video(let id): "video:\(id)"
        }
    }
}
