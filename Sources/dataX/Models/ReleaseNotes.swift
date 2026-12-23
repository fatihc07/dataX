import Foundation

public struct ReleaseNoteEntry: Identifiable, Hashable {
    public let id: String
    public let version: String
    public let date: String
    public let title: String
    public let highlights: [String]
}

public enum AppRelease {
    public static let currentVersion = "1.4.1"
    public static let buildNumber = "8"

    public static let history: [ReleaseNoteEntry] = [
        ReleaseNoteEntry(
            id: "1.4.1",
            version: "1.4.1",
            date: "2026-12-24",
            title: "JOIN Zincirinde Doğrudan 'Koşul Ekle' Dropdown Menüsü",
            highlights: [
                "JOIN zinciri başlığının hemen yanına 'Koşul Ekle (WHERE · GROUP · HAVING · ORDER)' dropdown menüsü eklendi.",
                "Eklenen WHERE, GROUP BY, HAVING ve ORDER BY satırları kaydırma gerektirmeden doğrudan JOIN adımlarının hemen altında görünür."
            ]
        ),
        ReleaseNoteEntry(
            id: "1.4.0",
            version: "1.4.0",
            date: "2026-12-24",
            title: "JOIN Stüdyosu: GROUP BY, HAVING, WHERE, Agregasyon & Çoklu ORDER BY",
            highlights: [
                "JOIN Stüdyosuna birleştirilen tüm tabloların sütunlarıyla çalışan dropdown destekli GROUP BY, HAVING (COUNT(*), SUM, AVG, MIN, MAX), WHERE (AND/OR/IN/BETWEEN/LIKE) ve çoklu ORDER BY eklendi.",
                "JOIN ekranında tek tıkla + COUNT(*), + SUM, + AVG, + MIN, + MAX agregasyonları ekleyip özel AS takma adıyla sıralayabilirsiniz.",
                "LIMIT ve OFFSET sayfalama alanları eklendi."
            ]
        ),
        ReleaseNoteEntry(
            id: "1.3.0",
            version: "1.3.0",
            date: "2026-12-23",
            title: "Akıllı SQL IntelliSense, Silik Öneri (Ghost Text) & Tab Rehberi",
            highlights: [
                "SQL Editörüne imleç hizasında silik hayalet tamamlama (Ghost Text) ve Tab ile adım adım rehberli yazım motoru eklendi.",
                "UPDATE akışı: 'u' yazınca silikçe 'UPDATE' önerir → Tab ile tamamlayınca anında gerçek tablo adlarını listeler → Tab seçilince otomatik '\\nSET ' ekleyip o tablonun sütunlarını ve '= ' operatörünü getirir → değer tipini hatırlatıp ardından 'WHERE' ve Primary Key sütununu önerir.",
                "SELECT, INSERT INTO (sütun + VALUES otomatik doldurma), DELETE FROM (otomatik WHERE), JOIN (FK ilişkisi varsa ON koşulunu otomatik tamamlama), GROUP BY, HAVING ve ORDER BY için tam şema duyarlı öneriler ve ↑/↓ + Tab klavye kontrolü eklendi."
            ]
        ),
        ReleaseNoteEntry(
            id: "1.2.0",
            version: "1.2.0",
            date: "2026-12-19",
            title: "Ayrı JOIN Stüdyosu Sekmesi (Venn Diyagramlı)",
            highlights: [
                "Üst çubuğa ayrı 'JOIN' sekmesi (⌘ + 3) eklendi.",
                "INNER, LEFT, RIGHT, FULL OUTER, LEFT ANTI ve CROSS JOIN türleri için interaktif Venn diyagramı kartları eklendi.",
                "Çoklu tablo JOIN zinciri, Foreign Key'lerden tek tıkla otomatik tablo bağlama önerileri, tablo bazlı sütun seçici, canlı SQL önizleme ve CSV/JSON dışa aktarım desteklenir."
            ]
        ),
        ReleaseNoteEntry(
            id: "1.1.1",
            version: "1.1.1",
            date: "2026-12-18",
            title: "Kalıcı Tablo Silme & Son Veritabanını Hatırlama",
            highlights: [
                "Foreign Key kısıtlamasına bağlı tabloların sessizce silinememe sorunu giderildi: DROP TABLE / DROP VIEW artık kalıcı olarak diske yazılır ve silinen tablolar geri gelmez.",
                "Uygulama kapatılıp açıldığında en son üzerinde çalıştığınız veritabanı dosyası otomatik olarak kaldığı yerden açılır."
            ]
        ),
        ReleaseNoteEntry(
            id: "1.1.0",
            version: "1.1.0",
            date: "2026-12-18",
            title: "Kaynak Site Listeli Veritabanı Katalogu",
            highlights: [
                "Katalog ekranı iki panelli tasarıma geçirildi: sol tarafta 5 açık kaynak site & API listesi (GitHub SQLite, Datasette.io, Seaborn Open Data, Vega Datasets, FiveThirtyEight), sağ tarafta tek tıkla eklenebilir veri seti listesi.",
                "Sol kenar çubuğunun altına doğrudan 'Ücretsiz Veritabanı Katalogu' hızlı erişim butonu eklendi ve üst sekme barı taşma olmadan tüm ekran boyutlarına uyarlandı.",
                "GitHub API hız sınırına takılsa bile her zaman çalışan 17 doğrulanmış yerleşik veritabanı + canlı API birleştirmesi eklendi."
            ]
        ),
        ReleaseNoteEntry(
            id: "1.0.1",
            version: "1.0.1",
            date: "2026-12-18",
            title: "Özel macOS Dock Logosu & İkon Paketi",
            highlights: [
                "Obsidian Dark & Neon Emerald temasına özel 3D altıgen veritabanı logolu yüksek çözünürlüklü macOS uygulama ikonu (AppIcon.icns) eklendi.",
                "Dock, Finder ve Uygulama Değiştirici (⌘+Tab) için tüm Retina çözünürlükleri (16px–1024px) paketlendi."
            ]
        ),
        ReleaseNoteEntry(
            id: "1.0.0",
            version: "1.0.0",
            date: "2026-12-18",
            title: "İlk Kararlı Sürüm — Native macOS SQL Studio",
            highlights: [
                "Apple Silicon (arm64) native SwiftUI + AppKit mimarisi ve doğrudan C libsqlite3 motoru (256 MB mmap, 32 MB önbellek, arka plan kuyruğu).",
                "Obsidian Dark & Neon Emerald modern geliştirici arayüzü.",
                "Sanallaştırılmış NSTableView tablo görünümü: sayfalama, canlı arama, sıralama, şema denetçisi ve CSV/JSON dışa aktarımı.",
                "Kapsamlı Görsel CRUD & Sorgu Oluşturucu: SELECT, DISTINCT, SUM/AVG/MIN/MAX/COUNT, JOIN (otomatik FK önerisi), WHERE (AND/OR/IN/BETWEEN/LIKE), GROUP BY, HAVING, çoklu ORDER BY, LIMIT/OFFSET, INSERT, UPDATE, DELETE.",
                "Sözdizimi renklendirmeli çoklu sekmeli SQL Editörü (⌘ + ⏎), EXPLAIN QUERY PLAN ve sorgu geçmişi.",
                "İnteraktif UML / ER Diyagramı: 1:1, 1:N, M:N (ara tablo algılama), Composite Primary Key (CPK / PK1, PK2), görsel ilişkili tablo oluşturma ve PNG dışa aktarımı.",
                "Ücretsiz Çevrimiçi Veritabanı Katalogu: Chinook, Northwind, Sakila, Datasette Fixtures ve canlı GitHub Açık Veri API'si (Vega & Seaborn 80+ veri seti) + özel URL'den indirme."
            ]
        )
    ]
}
