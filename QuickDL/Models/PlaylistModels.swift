import Foundation

struct PlaylistEntry: Identifiable, Equatable, Sendable {
    let id: String
    let index: Int
    let title: String
    let url: String
    let durationString: String?
    let uploader: String?
    let thumbnailURL: URL?
}

struct PlaylistMetadata: Identifiable, Equatable, Sendable {
    var id: String { sourceURL }
    let title: String
    let uploader: String?
    let sourceURL: String
    let entries: [PlaylistEntry]
}
