# dataX SQL Studio — Sürüm Notları (Changelog)

Bu proje [Semantic Versioning](https://semver.org/) (`MAJOR.MINOR.PATCH`) standardını takip eder.

## [v1.4.1] — 2026-12-24
### JOIN Zincirinde Doğrudan 'Koşul Ekle' Dropdown Menüsü
- JOIN zinciri kartının üst sağ köşesine **`Koşul Ekle (WHERE · GROUP · HAVING · ORDER)`** dropdown menüsü eklendi.
- Eklenen `WHERE`, `GROUP BY`, `HAVING` ve `ORDER BY` satırları aşağı kaydırma gerekmeden doğrudan JOIN satırlarının hemen altında açılır.

## [v1.4.0] — 2026-12-24
### JOIN Stüdyosu: GROUP BY, HAVING, WHERE, Agregasyon & Çoklu ORDER BY
- **GROUP BY Dropdown**: Birleştirilen tüm tabloların sütunlarını dropdown üzerinden seçip çoklu gruplama yapabilirsiniz.
- **HAVING Koşulları**: `COUNT(*)`, `SUM`, `AVG`, `MIN`, `MAX`, `COUNT(DISTINCT)` üzerinde `AND`/`OR` destekli grup filtreleri eklendi.
- **WHERE & Agregasyonlar**: JOIN ekranında satır filtreleri (`=`, `!=`, `LIKE`, `IN`, `BETWEEN`, `IS NULL`) ve tek tıkla agregasyon (`AS takma_ad`) desteği eklendi.
- **Çoklu ORDER BY + LIMIT/OFFSET**: Hem tablo sütunlarına hem agregasyon takma adlarına göre çoklu `ASC`/`DESC` sıralama eklendi.

## [v1.3.0] — 2026-12-23
### Akıllı SQL IntelliSense, Silik Öneri (Ghost Text) & Tab Rehberi
- **Silik Hayalet Öneri (Ghost Text) + `Tab` Tamamlama**: SQL Editöründe yazarken imleç hizasında silik zümrüt tamamlama görünür; `Tab` ile anında kabul edebilir, `↑`/`↓` ile öneriler arasında gezebilir, `Esc` ile kapatabilirsiniz.
- **Adım Adım Kural Rehberi (`UPDATE`, `SELECT`, `INSERT`, `DELETE`, `JOIN`)**:
  - `u` → `UPDATE` → gerçek tablo listesi → `Tab` ile otomatik `\nSET ` → tablonun sütunları + `= ` → değer tipi ipucu → `WHERE` + Primary Key sütunu.
  - `i` → `INSERT INTO` → tablo seçilince sütun listesi ve `VALUES (` otomatik yazılır.
  - `d` → `DELETE FROM` → tablo seçilince otomatik `\nWHERE ` ve PK önerilir.
  - `JOIN` → Foreign Key ilişkili tablolar en üstte önerilir ve `ON` koşulu otomatik tamamlanır.
- **Canlı Kural Çubuğu**: Editör altında aktif SQL kuralı ve sıradaki adımın açıklaması canlı olarak gösterilir.

## [v1.2.0] — 2026-12-19
### Ayrı JOIN Stüdyosu Sekmesi (Venn Diyagramlı)
- **Ayrı `JOIN` Sekmesi (`⌘ + 3`)**: `INNER JOIN`, `LEFT JOIN`, `RIGHT JOIN`, `FULL OUTER JOIN`, `LEFT ANTI JOIN` ve `CROSS JOIN` türlerini görsel Venn diyagramlarıyla seçebilirsiniz.
- **Çoklu JOIN Zinciri & Otomatik FK Önerisi**: 2, 3 veya daha fazla tabloyu zincirleyebilir, Foreign Key ilişkilerine göre tek tıkla ilişkili tabloları bağlayabilirsiniz.
- **Sütun Seçici & Sonuç Izgarası**: Birleştirilen tüm tabloların sütunlarını seçip `ORDER BY` / `LIMIT` ekleyebilir, sonuçları canlı izleyip CSV/JSON olarak dışa aktarabilirsiniz.

## [v1.1.1] — 2026-12-18
### Kalıcı Tablo Silme & Son Veritabanını Hatırlama
- **Kalıcı DROP TABLE / VIEW**: Yabancı anahtar (`FOREIGN KEY`) kısıtlamasına sahip tablolar silinirken oluşan sessiz hata giderildi; silinen tablolar diskteki `.sqlite` dosyasından kalıcı olarak kaldırılır ve bir daha geri gelmez.
- **Son Veritabanını Hatırlama**: `dataX` kapatılıp yeniden açıldığında en son açtığınız veritabanı dosyası (`UserDefaults` üzerinden) otomatik olarak açılır.

## [v1.1.0] — 2026-12-18
### Kaynak Site Listeli Veritabanı Katalogu
- **İki Panelli Katalog Görünümü**: Sol panelde kaynak siteler ve alan adları (`github.com`, `latest.datasette.io`, `seaborn-data`, `vega-datasets`, `fivethirtyeight/data`), sağ panelde seçili sitenin veri setleri listesi ve tek tıkla **İndir ve Aç / Tablo Olarak Ekle** butonları.
- **Kesintisiz Katalog**: Canlı API'ye ek olarak 17 doğrulanmış ücretsiz SQLite, CSV ve JSON veri seti her zaman hazır listelenir.
- **Hızlı Erişim**: Sol kenar çubuğu altına doğrudan **Ücretsiz Veritabanı Katalogu** butonu eklendi; üst çubuktaki `Katalog` sekmesi taşma yapmayacak şekilde optimize edildi.

## [v1.0.1] — 2026-12-18
### Özel macOS Dock Logosu & İkon Paketi
- Obsidian Dark & Neon Emerald tasarım diline uygun özel macOS uygulama logosu (`Assets/AppIcon.icns`) üretildi ve `dataX.app` paketine gömüldü.
- Dock, Finder ve `⌘+Tab` için tam Retina (16px–1024px) squircle maskeli ikon desteği eklendi.

## [v1.0.0] — 2026-12-18
### İlk Kararlı Sürüm — Native macOS SQL Studio
- **Native Apple Silicon Performansı**: Doğrudan C `libsqlite3` motoru (`256 MB` mmap, `32 MB` page cache, arka plan seri kuyruk) ve sanallaştırılmış AppKit `NSTableView`.
- **Obsidian Dark & Neon Emerald Arayüz**: Koyu obsidiyen kartlar, neon zümrüt (`#10F287`) aksanlar, kısayol rozetleri (`cmd + ⏎`) ve canlı durum göstergeleri.
- **Tablo Gezgini & Şema Denetçisi**: Sayfalama, canlı arama, sıralama, sütun türleri, FK listesi, DDL görünümü ve CSV/JSON dışa aktarımı.
- **Tam Görsel CRUD & Sorgu Oluşturucu**: `SELECT`, `DISTINCT`, `SUM`, `AVG`, `MIN`, `MAX`, `COUNT`, `COUNT(DISTINCT)`, `GROUP_CONCAT`, `JOIN` (otomatik FK önerisi), `WHERE` (`AND`/`OR`, `IN`, `BETWEEN`, `LIKE`, `IS NULL`), `GROUP BY`, `HAVING`, çoklu `ORDER BY`, `LIMIT`/`OFFSET`, `INSERT`, `UPDATE`, `DELETE`.
- **Gelişmiş SQL Editörü**: Çoklu sekme, altın/zümrüt sözdizimi renklendirme, `⌘ + Enter`, `EXPLAIN QUERY PLAN` ve sorgu geçmişi.
- **İnteraktif UML / ER Diyagramı**: `1:1`, `1:N`, `M:N` (ara tablo algılama), `Composite Primary Key (CPK / PK1, PK2)`, sürüklenebilir kartlar, görsel ilişkili tablo oluşturma ve PNG dışa aktarım.
- **Ücretsiz Veritabanı Katalogu (Canlı Open Data API)**: Chinook, Northwind, Sakila, Datasette Fixtures ve canlı GitHub Açık Veri API'si (Vega & Seaborn 80+ CSV/JSON veri seti) + özel URL'den doğrudan indirme.
