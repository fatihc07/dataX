# dataX — Native macOS SQL Studio

**dataX**, Apple Silicon (`arm64`) için saf **SwiftUI + AppKit + C `libsqlite3`** ile geliştirilmiş, ultra hafif (~2.6 MB), düşük CPU/GPU tüketimli native macOS SQLite & veri analizi stüdyosudur.

## Özellikler
- **Yüksek Performanslı Native SQLite3 Motoru**: 256 MB bellek haritalı I/O (`mmap_size`), 32 MB sayfa önbelleği ve arka plan seri sorgu kuyruğu.
- **Obsidian Dark & Neon Emerald Arayüz**: Modern koyu geliştirici arayüzü, özel macOS Dock ikonu ve `⌘1`–`⌘6` sekme kısayolları.
- **Sanallaştırılmış Tablo Gezgini (`⌘1`)**: AppKit `NSTableView`, sayfalama, canlı arama, sıralama, sağ şema denetçisi ve CSV/JSON dışa aktarımı.
- **Tam Görsel CRUD & Sorgu Oluşturucu (`⌘2`)**: `SELECT`, `DISTINCT`, `SUM`, `AVG`, `MIN`, `MAX`, `COUNT`, `JOIN`, `WHERE` (`AND`/`OR`, `IN`, `BETWEEN`, `LIKE`, `IS NULL`), `GROUP BY`, `HAVING`, çoklu `ORDER BY`, `LIMIT`/`OFFSET`, `INSERT`, `UPDATE`, `DELETE`.
- **Ayrı JOIN Stüdyosu (`⌘3`)**: İnteraktif Venn diyagramlı `INNER`, `LEFT`, `RIGHT`, `FULL OUTER`, `LEFT ANTI` ve `CROSS JOIN` + çoklu tablo zinciri ve otomatik FK önerileri.
- **Akıllı SQL Editörü (`⌘4`)**: Çoklu sekme, sözdizimi renklendirme, `⌘ + ⏎` çalıştırma, `EXPLAIN QUERY PLAN` ve sorgu geçmişi.
- **İnteraktif UML / ER Diyagramı (`⌘5`)**: `1:1`, `1:N`, `M:N` (ara tablo algılama), `Composite Primary Key (CPK / PK1, PK2)`, görsel ilişkili tablo oluşturma ve PNG dışa aktarımı.
- **Ücretsiz Veritabanı Katalogu (`⌘6`)**: GitHub SQLite (Chinook, Northwind, Sakila), Datasette.io, Seaborn Open Data, Vega Datasets ve FiveThirtyEight kaynaklarından tek tıkla indirme + özel URL desteği.

## Kurulum & Derleme
```bash
# Release modunda native dataX.app paketini oluşturur
./scripts/build_app.sh
open dataX.app
```

Hazır derlenmiş macOS `.app` paketlerini [GitHub Releases](../../releases) sayfasından indirebilirsiniz.

## Sürüm Geçmişi
Tüm sürüm notları için [CHANGELOG.md](CHANGELOG.md) dosyasına bakın.
