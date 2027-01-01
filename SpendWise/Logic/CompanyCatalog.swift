import Foundation

struct BillCompany: Identifiable, Hashable {
    enum Group: String, CaseIterable, Identifiable {
        case featured = "Popular"
        case streaming = "Streaming & Music"
        case cloud = "Cloud Storage"
        case telecom = "Phone & Internet"
        case more = "More Services"
        var id: Self { self }
    }

    let id: String
    let name: String
    let group: Group
    var assetName: String { "logo_\(id)" }
}

enum CompanyCatalog {
    static let all: [BillCompany] = [
        // Featured / user subscriptions
        BillCompany(id: "tesla", name: "Tesla", group: .featured),
        BillCompany(id: "att", name: "AT&T", group: .featured),
        BillCompany(id: "spotify", name: "Spotify", group: .featured),
        BillCompany(id: "dte", name: "DTE", group: .featured),
        // Streaming & Music
        BillCompany(id: "netflix", name: "Netflix", group: .streaming),
        BillCompany(id: "hulu", name: "Hulu", group: .streaming),
        BillCompany(id: "disney_plus", name: "Disney+", group: .streaming),
        BillCompany(id: "max", name: "Max", group: .streaming),
        BillCompany(id: "apple_tv", name: "Apple TV+", group: .streaming),
        BillCompany(id: "youtube", name: "YouTube", group: .streaming),
        BillCompany(id: "amazon_prime", name: "Amazon Prime", group: .streaming),
        BillCompany(id: "peacock", name: "Peacock", group: .streaming),
        BillCompany(id: "paramount_plus", name: "Paramount+", group: .streaming),
        BillCompany(id: "apple_music", name: "Apple Music", group: .streaming),
        // Cloud Storage
        BillCompany(id: "icloud", name: "iCloud+", group: .cloud),
        BillCompany(id: "google_one", name: "Google One", group: .cloud),
        BillCompany(id: "dropbox", name: "Dropbox", group: .cloud),
        BillCompany(id: "onedrive", name: "OneDrive", group: .cloud),
        // Phone & Internet
        BillCompany(id: "verizon", name: "Verizon", group: .telecom),
        BillCompany(id: "tmobile", name: "T-Mobile", group: .telecom),
        BillCompany(id: "xfinity", name: "Xfinity", group: .telecom),
        BillCompany(id: "spectrum", name: "Spectrum", group: .telecom),
        // More Services
        BillCompany(id: "planet_fitness", name: "Planet Fitness", group: .more),
        BillCompany(id: "peloton", name: "Peloton", group: .more),
        BillCompany(id: "costco", name: "Costco", group: .more),
        BillCompany(id: "adobe", name: "Adobe", group: .more),
        BillCompany(id: "chatgpt", name: "ChatGPT", group: .more),
        BillCompany(id: "microsoft_365", name: "Microsoft 365", group: .more),
        BillCompany(id: "state_farm", name: "State Farm", group: .more),
        BillCompany(id: "geico", name: "GEICO", group: .more),
    ]

    static func company(for id: String?) -> BillCompany? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }

    static let genericSymbols: [String] = [
        "doc.text.fill", "bolt.fill", "house.fill", "car.fill", "wifi", "phone.fill",
        "tv.fill", "music.note", "cloud.fill", "creditcard.fill", "heart.fill", "shield.fill",
        "cart.fill", "flame.fill", "drop.fill", "dumbbell.fill",
    ]

    static let genericColors: [String] = [
        "D49B27", "5B9A6F", "4FA3A5", "5F8FD9", "6C6FD1", "8E7AD6", "D977A8", "D95F6A", "E39A5B", "8A8F98",
    ]
}
