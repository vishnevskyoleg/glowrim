extension DisplaySelection {
    static func titles(_ all: [DisplayInfo]) -> [String: String] { Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0.name) }) }
}
