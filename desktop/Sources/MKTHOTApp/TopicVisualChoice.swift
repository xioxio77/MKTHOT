import MKTHOTCore

struct TopicVisualChoice: Identifiable, Hashable {
    var id: String { caseID + "\u{0}" + (asset ?? "") }
    let caseID: String
    let caseTitle: String
    let asset: String?
    let label: String
    let observation: String

    static func choices(caseIDs: [String], cases: [ResearchCase]) -> [TopicVisualChoice] {
        caseIDs.compactMap { caseID in cases.first { $0.id == caseID } }.flatMap { item in
            if item.visualReferences.isEmpty {
                return [TopicVisualChoice(
                    caseID: item.id,
                    caseTitle: item.title,
                    asset: nil,
                    label: "无图案例",
                    observation: "本案当前没有可并排展示的原图。"
                )]
            }
            return item.visualReferences.map { reference in
                TopicVisualChoice(
                    caseID: item.id,
                    caseTitle: item.title,
                    asset: reference.asset,
                    label: reference.label,
                    observation: reference.observation
                )
            }
        }
    }
}
