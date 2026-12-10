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
- Gerçekteki yaklaşım viyadükleri ayrıca modellenmedi; köprü uçları düzleştirilmiş arazi yatağına oturur.
  OSM otoyol yolları bu düz yatağın yalnızca eksen doğrultusundaki ≈70 m'sini kullanır, ötesinde araziyi izler.
- Kule yüksekliği, kablo sehimi ve askı aralığı kural tabanlıdır (ölçüye yakın, birebir değil).
- Karoların dışı (Üsküdar'ın güneyi, Arnavutköy'ün kuzeyi) deniz/boş görünür.
- Yeni vapur iskeleleri (Beşiktaş, Ortaköy, Üsküdar) rotalara eklenmedi.

## Köprü sürüş testi ve uç düzeltmesi
- `scripts/tests/bridge_drive_test.gd` (`--bridgetest`): gerçek ana sahnede Ortaköy/Beylerbeyi'yi akıtır, köprünün
  main.gd tarafından kurulduğunu doğrular, iki uçta ±30 m yüzey profili çıkarır (2,5 m aralıkla ışın), sonra
  oyuncuyu yaklaşım yolundaki arabaya bindirip (F) şerit tutan basit bir denetleyiciyle köprüyü baştan sona geçer.
- İlk koşu gerçek bir sorun buldu: batı ucunda sağ şeritte **2,5 m basamak** (yamaç tabliye genişliği boyunca ≈3 m
  düşüyordu) ve parabolik tabliye uçta %9 eğimle başlıyordu.
- Düzeltme: dönüştürücüye `--grade-bridge` (eksen hesabı oyundakiyle aynı): uçlarda ±18 m düz yol yatağı, 15 m
  düzlük, 70 m'de doğal araziye yumuşak geçiş, 15 m yanal sönüm; yatak tabliyenin 15 m altına uzanır (kirişin
  içinde gizli), daha içeride zemin tabliyenin altında tutulur. Seviyeler: batı 33,35 m, doğu 34,26 m
  (`LAND_END_HEIGHTS` = +3 cm). Tabliye profili iki yarıda smoothstep: uçta ve ortada eğim sıfır.
- Son koşu (`BRIDGE SUMMARY 0 failed`, çıkış kodu 0): bölgeler 29 sn'de akıtıldı; uç profillerinde en büyük
  sıçrama 0,26 m / 2,5 m (doğal arazi eğimi); araba batıdaki yaklaşımdan doğudaki karaya 80 sn'de geçti
  (70 km/sa hedef, inişte en çok 91 km/sa), tabliye yüzeyinden sapma −0,02…+0,03 m, şerit hatası en çok 0,1 m.
- Test, yazılım render'ında (~1 fps) bitebilsin diye `Engine.max_physics_steps_per_frame = 30` kullanır
  (fizik adımı yine 60 Hz; yalnızca daha az kare çizilir).
- Ekran görüntüsü: `documentation/screenshots/istanbul/37_kopruden_arabayla_gecis.png` (ortada, 68 m'de).
- Yalnızca batıdan doğuya sürüş koşuldu; `--reverse` (doğudan batıya) yazıldı ama koşulmadı.
