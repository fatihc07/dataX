import Foundation

public enum CatalogItemKind: String, Hashable, Sendable {
    case sqlite = "SQLite DB"
    case csv = "CSV Tablo"
    case json = "JSON Tablo"
}

public struct CatalogSourceSite: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let domain: String
    public let subtitle: String
    public let icon: String
    public let isLiveAPI: Bool
}

public struct CatalogDatabaseItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let sourceID: String
    public let name: String
    public let description: String
    public let kind: CatalogItemKind
    public let downloadURL: URL
    public let sizeHint: String
    public let badges: [String]
    public let sourceDomain: String
}

/// Manages curated free open-source SQLite databases and live public Open Data APIs.
public final class DatasetCatalogService: Sendable {
    public static let shared = DatasetCatalogService()

    public init() {}

    public var sourceSites: [CatalogSourceSite] {
        [
            CatalogSourceSite(
                id: "github-sqlite",
                name: "GitHub SQLite",
                domain: "github.com",
                subtitle: "Klasik ilişkisel .sqlite / .db veritabanları",
                icon: "cylinder.split.1x2.fill",
                isLiveAPI: false
            ),
            CatalogSourceSite(
                id: "datasette",
                name: "Datasette.io",
                domain: "latest.datasette.io",
                subtitle: "Açık kaynak SQLite referans veritabanı",
                icon: "server.rack",
                isLiveAPI: true
            ),
            CatalogSourceSite(
                id: "seaborn",
                name: "Seaborn Open Data",
                domain: "github.com/mwaskom/seaborn-data",
                subtitle: "Veri bilimi CSV setleri (Canlı API)",
                icon: "chart.bar.doc.horizontal",
                isLiveAPI: true
            ),
            CatalogSourceSite(
                id: "vega",
                name: "Vega Datasets",
                domain: "github.com/vega/vega-datasets",
                subtitle: "Görselleştirme CSV & JSON setleri (Canlı API)",
                icon: "globe.americas.fill",
                isLiveAPI: true
            ),
            CatalogSourceSite(
                id: "fivethirtyeight",
                name: "FiveThirtyEight",
                domain: "github.com/fivethirtyeight/data",
                subtitle: "Gerçek dünya veri gazeteciliği CSV setleri",
                icon: "newspaper.fill",
                isLiveAPI: false
            )
        ]
    }

    /// Always-available verified datasets (guaranteed 200 OK even if GitHub API rate-limits).
    public var builtInVerifiedItems: [CatalogDatabaseItem] {
        [
            // GitHub Relational SQLite
            CatalogDatabaseItem(
                id: "chinook-sqlite",
                sourceID: "github-sqlite",
                name: "Chinook — Dijital Müzik Mağazası",
                description: "Sanatçılar, albümler, parçalar, müşteriler, faturalar ve çalma listelerini içeren 11 tablolu klasik ilişkisel veritabanı.",
                kind: .sqlite,
                downloadURL: URL(string: "https://raw.githubusercontent.com/lerocha/chinook-database/master/ChinookDatabase/DataSources/Chinook_Sqlite.sqlite")!,
                sizeHint: "~1.0 MB · 11 Tablo",
                badges: ["1:N", "M:N", "CPK"],
                sourceDomain: "github.com/lerocha/chinook-database"
            ),
            CatalogDatabaseItem(
                id: "northwind-sqlite",
                sourceID: "github-sqlite",
                name: "Northwind — Ticaret & Lojistik ERP",
                description: "Müşteriler, siparişler, sipariş detayları, ürünler, tedarikçiler ve çalışanlarla 13 tablolu büyük ticaret veritabanı.",
                kind: .sqlite,
                downloadURL: URL(string: "https://raw.githubusercontent.com/jpwhite3/northwind-SQLite3/main/dist/northwind.db")!,
                sizeHint: "~24 MB · 13 Tablo",
                badges: ["Büyük Veri", "1:N", "M:N", "CPK"],
                sourceDomain: "github.com/jpwhite3/northwind-SQLite3"
            ),
            CatalogDatabaseItem(
                id: "sakila-sqlite",
                sourceID: "github-sqlite",
                name: "Sakila — Film & Kiralama Stüdyosu",
                description: "Filmler, aktörler, kategoriler, kiralama, ödeme ve mağaza envanterini içeren 16 tablolu zengin ilişkisel veritabanı.",
                kind: .sqlite,
                downloadURL: URL(string: "https://raw.githubusercontent.com/bradleygrant/sakila-sqlite3/main/sakila_master.db")!,
                sizeHint: "~5.8 MB · 16 Tablo",
                badges: ["1:N", "M:N", "CPK"],
                sourceDomain: "github.com/bradleygrant/sakila-sqlite3"
            ),

            // Datasette.io
            CatalogDatabaseItem(
                id: "datasette-fixtures",
                sourceID: "datasette",
                name: "Datasette Fixtures — Karma İlişkisel Şema",
                description: "Yabancı anahtarlar, bileşik birincil anahtarlar ve farklı veri türlerini barındıran Datasette referans SQLite veritabanı.",
                kind: .sqlite,
                downloadURL: URL(string: "https://latest.datasette.io/fixtures.db")!,
                sizeHint: "~1.2 MB · 20+ Tablo",
                badges: ["CPK", "1:N"],
                sourceDomain: "latest.datasette.io"
            ),

            // Seaborn verified fallback items
            CatalogDatabaseItem(
                id: "seaborn-diamonds",
                sourceID: "seaborn",
                name: "Diamonds (53.940 Satır)",
                description: "Elmas karat, kesim, renk, berraklık ve fiyat verileri — büyük veri performans testi için ideal.",
                kind: .csv,
                downloadURL: URL(string: "https://raw.githubusercontent.com/mwaskom/seaborn-data/master/diamonds.csv")!,
                sizeHint: "2.8 MB",
                badges: ["CSV", "Büyük Veri"],
                sourceDomain: "github.com/mwaskom/seaborn-data"
            ),
            CatalogDatabaseItem(
                id: "seaborn-titanic",
                sourceID: "seaborn",
                name: "Titanic Yolcu Veri Seti",
                description: "Yolcu sınıfı, yaş, cinsiyet, bilet ücreti ve hayatta kalma verileri.",
                kind: .csv,
                downloadURL: URL(string: "https://raw.githubusercontent.com/mwaskom/seaborn-data/master/titanic.csv")!,
                sizeHint: "57 KB",
                badges: ["CSV"],
                sourceDomain: "github.com/mwaskom/seaborn-data"
            ),
            CatalogDatabaseItem(
                id: "seaborn-penguins",
                sourceID: "seaborn",
                name: "Palmer Penguins",
                description: "Antarktika penguen türleri, ada, gaga ve kanat ölçümleri.",
                kind: .csv,
                downloadURL: URL(string: "https://raw.githubusercontent.com/mwaskom/seaborn-data/master/penguins.csv")!,
                sizeHint: "14 KB",
                badges: ["CSV"],
                sourceDomain: "github.com/mwaskom/seaborn-data"
            ),
            CatalogDatabaseItem(
                id: "seaborn-flights",
                sourceID: "seaborn",
                name: "Flights — Havayolu Yolcu İstatistikleri",
                description: "Yıllara ve aylara göre havayolu yolcu sayıları — GROUP BY ve SUM pratikleri için ideal.",
                kind: .csv,
                downloadURL: URL(string: "https://raw.githubusercontent.com/mwaskom/seaborn-data/master/flights.csv")!,
                sizeHint: "2.4 KB",
                badges: ["CSV"],
                sourceDomain: "github.com/mwaskom/seaborn-data"
            ),
            CatalogDatabaseItem(
                id: "seaborn-planets",
                sourceID: "seaborn",
                name: "Exoplanets — Ötegezegen Keşifleri",
                description: "Keşif yöntemi, yörünge periyodu, kütle ve uzaklık verileri.",
                kind: .csv,
                downloadURL: URL(string: "https://raw.githubusercontent.com/mwaskom/seaborn-data/master/planets.csv")!,
                sizeHint: "36 KB",
                badges: ["CSV"],
                sourceDomain: "github.com/mwaskom/seaborn-data"
            ),

            // Vega verified fallback items
            CatalogDatabaseItem(
                id: "vega-movies",
                sourceID: "vega",
                name: "Movies — Sinema & Gişe Verileri",
                description: "3.200+ film, bütçe, ABD/dünya gişe hasılatı, IMDB ve Rotten Tomatoes puanları.",
                kind: .json,
                downloadURL: URL(string: "https://raw.githubusercontent.com/vega/vega-datasets/main/data/movies.json")!,
                sizeHint: "1.6 MB",
                badges: ["JSON", "Büyük Veri"],
                sourceDomain: "github.com/vega/vega-datasets"
            ),
            CatalogDatabaseItem(
                id: "vega-airports",
                sourceID: "vega",
                name: "Airports — Havalimanları",
                description: "3.300+ havalimanının IATA kodu, şehir, eyalet ve koordinat verileri.",
                kind: .csv,
                downloadURL: URL(string: "https://raw.githubusercontent.com/vega/vega-datasets/main/data/airports.csv")!,
                sizeHint: "245 KB",
                badges: ["CSV"],
                sourceDomain: "github.com/vega/vega-datasets"
            ),
            CatalogDatabaseItem(
                id: "vega-cars",
                sourceID: "vega",
                name: "Cars — Otomobil Teknik Özellikleri",
                description: "400+ otomobilin yakıt tüketimi, beygir gücü, silindir ve menşe bilgileri.",
                kind: .json,
                downloadURL: URL(string: "https://raw.githubusercontent.com/vega/vega-datasets/main/data/cars.json")!,
                sizeHint: "110 KB",
                badges: ["JSON"],
                sourceDomain: "github.com/vega/vega-datasets"
            ),
            CatalogDatabaseItem(
                id: "vega-stocks",
                sourceID: "vega",
                name: "Stocks — Teknoloji Hisse Fiyatları",
                description: "MSFT, AMZN, IBM, GOOG, AAPL tarihsel fiyat serileri.",
                kind: .csv,
                downloadURL: URL(string: "https://raw.githubusercontent.com/vega/vega-datasets/main/data/stocks.csv")!,
                sizeHint: "13 KB",
                badges: ["CSV"],
                sourceDomain: "github.com/vega/vega-datasets"
            ),

            // FiveThirtyEight
            CatalogDatabaseItem(
                id: "538-avengers",
                sourceID: "fivethirtyeight",
                name: "Marvel Avengers Karakterleri",
                description: "Karakter adları, görünüm sayıları, katılım yılı ve durum verileri.",
                kind: .csv,
                downloadURL: URL(string: "https://raw.githubusercontent.com/fivethirtyeight/data/master/avengers/avengers.csv")!,
                sizeHint: "45 KB",
                badges: ["CSV"],
                sourceDomain: "github.com/fivethirtyeight/data"
            ),
            CatalogDatabaseItem(
                id: "538-airlines",
                sourceID: "fivethirtyeight",
                name: "Airline Safety — Havayolu Güvenliği",
                description: "56 havayolunun 1985–2014 arası uçuş ve güvenlik istatistikleri.",
                kind: .csv,
                downloadURL: URL(string: "https://raw.githubusercontent.com/fivethirtyeight/data/master/airline-safety/airline-safety.csv")!,
                sizeHint: "3.5 KB",
                badges: ["CSV"],
                sourceDomain: "github.com/fivethirtyeight/data"
            ),
            CatalogDatabaseItem(
                id: "538-drinks",
                sourceID: "fivethirtyeight",
                name: "World Consumption — Ülkeler Verisi",
                description: "193 ülkenin karşılaştırmalı tüketim verileri.",
                kind: .csv,
                downloadURL: URL(string: "https://raw.githubusercontent.com/fivethirtyeight/data/master/alcohol-consumption/drinks.csv")!,
                sizeHint: "4.8 KB",
                badges: ["CSV"],
                sourceDomain: "github.com/fivethirtyeight/data"
            ),
            CatalogDatabaseItem(
                id: "538-drivers",
                sourceID: "fivethirtyeight",
                name: "Bad Drivers — Trafik & Sigorta İstatistikleri",
                description: "Eyaletlere göre trafik kazası oranları ve sigorta primleri.",
                kind: .csv,
                downloadURL: URL(string: "https://raw.githubusercontent.com/fivethirtyeight/data/master/bad-drivers/bad-drivers.csv")!,
                sizeHint: "3.2 KB",
                badges: ["CSV"],
                sourceDomain: "github.com/fivethirtyeight/data"
            )
        ]
    }

    private struct GitHubContentFile: Decodable {
        let name: String
        let size: Int
        let download_url: String?
    }

    /// Dynamically fetches live open datasets from GitHub Public API (Vega & Seaborn) and merges with built-in verified items.
    public func fetchLiveOpenDataAPI() async -> [CatalogDatabaseItem] {
        async let vega = fetchGitHubRepoFiles(
            apiURL: "https://api.github.com/repos/vega/vega-datasets/contents/data",
            sourceID: "vega",
            sourceDomain: "github.com/vega/vega-datasets"
        )
        async let seaborn = fetchGitHubRepoFiles(
            apiURL: "https://api.github.com/repos/mwaskom/seaborn-data/contents",
            sourceID: "seaborn",
            sourceDomain: "github.com/mwaskom/seaborn-data"
        )

        let live = (await seaborn) + (await vega)
        let builtInURLs = Set(builtInVerifiedItems.map { $0.downloadURL.absoluteString })
        return live.filter { !builtInURLs.contains($0.downloadURL.absoluteString) }
    }

    private func fetchGitHubRepoFiles(apiURL: String, sourceID: String, sourceDomain: String) async -> [CatalogDatabaseItem] {
        guard let url = URL(string: apiURL) else { return [] }
        var request = URLRequest(url: url)
        request.setValue("dataX-SQL-Studio/\(AppRelease.currentVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 12

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let files = try? JSONDecoder().decode([GitHubContentFile].self, from: data) else {
            return []
        }

        var items: [CatalogDatabaseItem] = []
        for file in files {
            guard let dl = file.download_url, let dlURL = URL(string: dl) else { continue }
            let ext = URL(fileURLWithPath: file.name).pathExtension.lowercased()
            let kind: CatalogItemKind
            if ext == "csv" { kind = .csv }
            else if ext == "json" { kind = .json }
            else { continue }

            let stem = URL(fileURLWithPath: file.name).deletingPathExtension().lastPathComponent
            let title = stem.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ").capitalized
            let sizeStr = ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)
            let badges = file.size > 500_000 ? [ext.uppercased(), "Büyük Veri"] : [ext.uppercased()]

            items.append(CatalogDatabaseItem(
                id: "live-\(sourceID)-\(file.name)",
                sourceID: sourceID,
                name: title,
                description: "Canlı API üzerinden '\(stem)' tablosu olarak veritabanınıza aktarılır.",
                kind: kind,
                downloadURL: dlURL,
                sizeHint: sizeStr,
                badges: badges,
                sourceDomain: sourceDomain
            ))
        }
        return items
    }

    public func downloadFile(from remoteURL: URL, suggestedFileName: String? = nil) async throws -> URL {
        var request = URLRequest(url: remoteURL)
        request.setValue("dataX-SQL-Studio/\(AppRelease.currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 60

        let (tempURL, response) = try await URLSession.shared.download(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "dataX.Catalog", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "İndirme başarısız oldu (HTTP \(http.statusCode))."
            ])
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let downloadsDir = appSupport.appendingPathComponent("dataX/Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)

        let fileName = suggestedFileName ?? remoteURL.lastPathComponent
        let safeName = fileName.isEmpty ? "indirilen.sqlite" : fileName
        let destURL = downloadsDir.appendingPathComponent(safeName)
        if FileManager.default.fileExists(atPath: destURL.path) {
            try FileManager.default.removeItem(at: destURL)
        }
        try FileManager.default.moveItem(at: tempURL, to: destURL)
        return destURL
    }
}
