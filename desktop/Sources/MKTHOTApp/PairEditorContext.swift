import MKTHOTCore

struct PairEditorContext: Identifiable {
    let topic: Topic
    let index: Int?
    var id: String { topic.id + "/" + (index.map(String.init) ?? "new") }
    var pair: TopicPair? { index.flatMap { topic.pairs.indices.contains($0) ? topic.pairs[$0] : nil } }
}
