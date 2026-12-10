# 2026-12-10 — Boğaz kıyısı (4 karo) ve 15 Temmuz Şehitler Köprüsü

## Yapılanlar
- **Dört yeni bölge**, Beyoğlu karosunun doğusuna/kuzeyine aynı 0.018° × 0.022° ızgarayla:
  `istanbul_kabatas` (41.0205–41.0385 K, 28.990–29.012 D), `istanbul_besiktas` (41.0385–41.0565 K, 28.990–29.012 D),
  `istanbul_ortakoy` (41.0385–41.0565 K, 29.012–29.034 D), `istanbul_beylerbeyi` (41.0385–41.0565 K, 29.034–29.056 D).
  Sahne dosyaları `scenes/world/regions/istanbul_*.tscn`, kayıt `data/regions/world.json` (komşuluk zinciri
  beyoglu ↔ kabatas ↔ besiktas ↔ ortakoy ↔ beylerbeyi).
- **Veri indirme**: Overpass aynaları o gün çalışmıyordu (ana sunucu bağlantıyı kesiyor, iki ayna "osm3s_osm_base
  bulunamadı" hatası veriyordu). Veriler resmî OSM API 0.6 `map.json` çağrısıyla, her karo 4×4 alt kutuda indirilip
  (type, id) ile tekilleştirilerek birleştirildi. Dosya adları dönüştürücü komutlarıyla uyum için `*_overpass.json`.
- **Dönüştürücü** (`tools/osm/osm_to_region.py`):
  - `--dem` birden çok pafta alır (N41E028 + N41E029, batıdan doğuya mozaik). 29.0° D dikişinde arazi süreklidir.
  - Asma köprü yolları (`bridge:structure=suspension` / "Şehitler Köprüsü") normal yol/köprü tabliyesi olarak
    çizilmez, `suspension_bridges` anahtarına yazılır (köprüyü ayrı kurucu yapar).
  - Beyoğlu yeniden üretildi: tek fark yeni, boş `suspension_bridges` anahtarı (diğer 22 anahtar birebir aynı).
- **Köprü** (`scripts/world/builders/bosphorus_bridge.gd`, `BosphorusBridge`): OSM dış hattı (way 403255158) ve kule
  izlerinden ekseni, genişliği (31,5 m) ve kule yerlerini (1077 m ana açıklık) çıkarır. Tek ArrayMesh (çelik, asfalt,
  boya, kablo, gece ışığı yüzeyleri): kutu kesitli tabliye, yürüme yolları, korkuluk, bariyer, refüj, şerit
  çizgileri; 165 m kuleler (üç portal kirişi, LED hatları); parabolik ana kablolar ve geri gergiler; 18 m'de bir
  zikzak askılar (MultiMesh). Çarpışma: tabliye + bariyer (ConcavePolygon) ve kule ayakları (Box).
  Tabliye uçları arazinin köprü uçlarındaki yüksekliğine (33,6 / 32,6 m) bağlanır, ortada ≈68,5 m'ye çıkar.
  `main.gd` Ortaköy ya da Beylerbeyi yüklenince köprüyü bir kez kurar ve `world_root` altında tutar.
- **Deniz trafiği**: kargo şeritleri köprünün altından karonun kuzey kenarına kadar uzatıldı, dördüncü kargo gemisi
  ve Ortaköy önünde bir motorbot turu eklendi (tüm noktalar bölgelerin deniz poligonlarında doğrulandı).
- **Önizleme**: `city_preview` Boğaz karoları için `bo_aerial`, `bo_bridge_side`, `bo_ortakoy`, `bo_besiktas`,
  `bo_kabatas`, `bo_deck` kameraları; Ortaköy/Beylerbeyi kurulunca köprüyü de kurar.

## Bilinen sınırlar (dürüst durum)
- Köprünün kara bağlantı yolları OSM'deki otoyol yollarıdır ve araziyi izler; tabliye ucu ile yol arasında küçük
  basamak/eğim farkı kalabilir. Gerçekteki yaklaşım viyadükleri ayrıca modellenmedi.
- Kule yüksekliği, kablo sehimi ve askı aralığı kural tabanlıdır (ölçüye yakın, birebir değil).
- Karoların dışı (Üsküdar'ın güneyi, Arnavutköy'ün kuzeyi) deniz/boş görünür.
- Yeni vapur iskeleleri (Beşiktaş, Ortaköy, Üsküdar) rotalara eklenmedi.
