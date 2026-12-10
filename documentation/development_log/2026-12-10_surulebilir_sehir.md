# Sürülebilir şehir, şeritler, yürüme varsayılanı, tabelasız cepheler

## İstek
1. Karakter koşma tuşuna basılmadan koşmasın, yürüsün.
2. Binaların altında hata: yokuşta kaldırım, dükkân camının içinden geçiyor.
3. Tabelaları kaldır.
4. Araba sürecek yer yok; binalar arasında boşluk olsun.
5. Binalar hâlâ kutu gibi; Blender ile hepsini yeniden tasarla (birbirine benzemesin). → Blender cephe seti (aşağıda).
6. Otobanlar olsun.
7. Araç yolunda şeritler olsun.

## Yapılanlar
- **Yürüme (1):** Varsayılan hız artık yürüyüş (1,9 m/s). Shift basılıyken koşar, Alt hafif koşu. Eski "walk"
  eylemi "jog" oldu (`input_setup.gd`, `player_controller.gd`, yardım metni).
- **Bina altı (2):** Kök neden: bina tabanı, ayak izinin en *alçak* zemin noktasına oturuyordu; yokuşun üst
  tarafında zemin kat (dükkân camı) toprağın altında kalıyor, kaldırım camı çapraz kesiyordu. Artık taban,
  sokağa bakan kenarlardaki en *yüksek* zemine oturur; yokuşun alt tarafında açıkta kalan duvar shader'da
  taş kaide olarak çizilir (`osm_region.gd`, `osm_facade.gdshader`).
- **Tabelalar (3):** Shader'daki tabela kodu, atlas dokusu ve üreteci (`tools/signs`) silindi.
- **Yollar (4, 6, 7):** `tools/osm/osm_to_region.py`
  - Yol sınıfı → genişlik + şerit tablosu (ara sokak 7 m / 2 şerit … ana cadde 14,6 m / 4 şerit, otoyol 15,5 m /
    4 şerit; tek yön ana cadde 11 m / 3 şerit). OSM `lanes` etiketi varsa o kullanılır.
  - Binalar yol + 2,2 m kaldırım payından geri kesilir; 35 m²'den küçük veya 4,5 m'den dar kalanlar kaldırılır.
    OSM 3B parçalı yapılar (camiler, kule) ve anıtlar kesilmez.
  - `lane_markings()`: kesikli şerit çizgileri, çift düz orta çizgi, kenar çizgisi, kavşak girişlerinde yaya
    geçidi. Çizgiler asfalttan kesilip ayrı `marking` zemin katmanı olarak yazılır.
  - Altı bölge yeniden üretildi; ESC haritası (`tools/map/build_map.py`) ve GPS yol grafiği yenilendi.

| Bölge | Geri çekilen bina | Kaldırılan bina | Şerit boyası |
|---|---|---|---|
| Beyoğlu | 3112 | 732 | 10 262 m² |
| Sultanahmet | 1439 | 352 | 4 135 m² |
| Kabataş | 279 | 23 | 2 536 m² |
| Beşiktaş | 1803 | 211 | 8 195 m² |
| Ortaköy | 528 | 43 | 5 486 m² |
| Beylerbeyi | 611 | 167 | 5 611 m² |

## Blender cephe seti (5)
- `tools/blender/buildings/build_facade_kit.py` (Blender 5.3, `blender -b --python ... -- --out ...`) 12 üslup ×
  6–7 modül = 79 modül üretir (toplam 11 238 üçgen, modül başına 42–380): zemin kat `g_shop`, `g_door`,
  `g_plain`; üst kat `u_a`, `u_b`, `u_balcony`, `u_bay`. Modül 3,0 m genişlik, zemin 3,75 m, üst kat 3,25 m.
  Köşe rengi = yüzey rengi, UV2.x = malzeme türü (sıva, tuğla, ahşap, taş, doğrama, metal, cam, panjur, çini,
  beton, vitrin camı, panel). Çıktı: `assets/models/buildings/facade_kit.glb`.
- `facade_kit.gdshader`: tek malzeme; tuğla / ahşap / kesme taş / çini desenleri prosedürel, cam yansıtıcı ve gece
  ışıklı (`city_night`), duvar rengi MultiMesh örnek verisinden gelir.
- `osm_region.gd`: konut ve ticari binaların sokağa bakan duvarları (≥ 1,9 m) modüllerle kurulur. Bina başına
  üslup (kat sayısı, alan ve kullanım türüne göre havuzdan), renk, sütun ritmi (5 düzen: pencere, ortada balkon,
  ortada cumba, tüm balkon, dönüşümlü), seyrek balkon, kapı sütunu tohumdan seçilir. Bina yüksekliği kat sayısına
  bölünür, modüller dikeyde 0,77–1,3 ölçeklenir (bina yüksekliği değişmez). Yatayda duvar boyu / 3 m bölme.
- Görünürlük: modüller 100 m karolarda MultiMesh, görüş ayarına göre 150 / 200 / 260 m'ye kadar; ötesinde aynı
  duvar 5 cm geride duran düz shader cephesidir (geçiş solmalı). Görüş "Düşük" iken set kapalıdır. Gölgeyi pencere
  girintilerinin arkasına çekilmiş düz bir vekil duvar düşürür (modüller gölge düşürmez).
- Kodla üretilen eski cumba / balkon / plastır, set duvarlarında kapatıldı (set kendi balkon ve cumbalarını getirir).
- Beyoğlu: 12 559 duvar, 274 183 modül örneği; yakın görüşte ~1,1–2,0 M üçgen, 900–1 800 çizim çağrısı
  (yazılım renderer'da ölçüldü; gerçek GPU'da ölçülmedi). Bölge kurulumu ~6,7 sn (başsız).

## Test
Sonuçlar için aşağıdaki "Sonuç" bölümüne bakın.

## Bilinen sınırlar
- Bitişik nizam binalar hâlâ ortak duvarlıdır (gerçek İstanbul dokusu); boşluk yol tarafında açıldı (kaldırım +
  geniş yol).
- Cephe seti yalnız sokağa bakan duvarlarda; arka ve yan duvarlar düz shader cephesi. Camiler, kiliseler, OSM 3B
  parçalı yapılar ve altyapı binaları sete dahil değil.
- Bina iç mekânı yok; kapılar açılmaz.
- Yan yana iki tek yönlü ana cadde arasında refüj yok; yalnız kesikli şerit çizgisi görünür.
- Şerit okları, dur çizgileri ve trafik ışıkları yok (trafik sistemi henüz eklenmedi).
