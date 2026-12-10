# Sürülebilir şehir, şeritler, yürüme varsayılanı, tabelasız cepheler

## İstek
1. Karakter koşma tuşuna basılmadan koşmasın, yürüsün.
2. Binaların altında hata: yokuşta kaldırım, dükkân camının içinden geçiyor.
3. Tabelaları kaldır.
4. Araba sürecek yer yok; binalar arasında boşluk olsun.
5. Binalar hâlâ kutu gibi; Blender ile hepsini yeniden tasarla (birbirine benzemesin). → **bu turda yapılmadı**, sıradaki iş.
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

## Test
Sonuçlar için aşağıdaki "Sonuç" bölümüne bakın.

## Bilinen sınırlar
- Bitişik nizam binalar hâlâ ortak duvarlıdır; boşluk yol tarafında açıldı (kaldırım + geniş yol), binalar arası
  yan boşluk Blender bina seti ile gelecek.
- Yan yana iki tek yönlü ana cadde arasında refüj yok; yalnız kesikli şerit çizgisi görünür.
- Şerit okları, dur çizgileri ve trafik ışıkları yok (trafik sistemi henüz eklenmedi).
- Bina tasarımı (madde 5) bu turda değişmedi.
