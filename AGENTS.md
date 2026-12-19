# dataX Proje Kuralları

Bu proje üzerinde yapılan **her güncellemede** kullanıcı ayrıca istemeden şu sürümleme ve yayınlama akışı otomatik uygulanır:

1. Sürümü Semantic Versioning (`MAJOR.MINOR.PATCH`) kuralına göre artır (`Sources/dataX/Models/ReleaseNotes.swift`, `CHANGELOG.md`, `scripts/build_app.sh`).
2. `ReleaseNotes.swift` ve `CHANGELOG.md` dosyalarına o sürümde yapılan değişikliklerin Türkçe sürüm notlarını ekle.
3. `./scripts/release.sh <yeni_surum> "<baslik>" "<surum_notlari>"` betiğini çalıştırarak:
   - `dataX.app` uygulamasını Release modunda derle,
   - `git commit` & `git push origin main` yap,
   - `v<yeni_surum>` etiketiyle ve derlenmiş `dataX-v<yeni_surum>-macOS-arm64.zip` dosyasıyla **GitHub Release** yayınla.
4. Güncellenmiş `dataX.app` uygulamasını yeniden aç.
