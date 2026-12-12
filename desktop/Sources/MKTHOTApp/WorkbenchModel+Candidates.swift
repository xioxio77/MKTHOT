import MKTHOTCore

extension WorkbenchModel {
    @discardableResult
    func saveObsidianCandidate(_ candidate: ObsidianCandidate) -> Bool {
        mutate { try store.upsertObsidianCandidate(candidate) }
    }

    @discardableResult
    func deleteObsidianCandidate(id: String) -> Bool {
        mutate { try store.deleteObsidianCandidate(id: id) }
    }
}
