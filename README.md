# Port Solano

Godot 4 ile geliştirilen, **özgün** bir kıyı şehri olan Port Solano'da geçen, genişletilebilir açık dünya
üçüncü şahıs aksiyon oyunu. GTA VI'nın türünden ve hissinden *esinlenir*; hiçbir GTA karakteri, logosu,
haritası, markası, müziği veya varlığı kullanılmaz.

> **Durum:** Aşama 1 (temel prototip) tamamlandı. Sonraki aşamaya geçmeden önce onay bekleniyor.

## Çalıştırma

- Godot **4.7** (Forward+ varsayılan; düşük donanım için Mobile renderer desteklenir).
- Projeyi Godot'da açın (`project.godot`) ve **F5** ile çalıştırın. İlk açılışta asset içe aktarımı birkaç dakika sürer.
- Komut satırı:
  ```bash
  godot --path .                                   # oyunu başlat
  godot --path . --rendering-method mobile         # Mobile renderer
  godot --path . -- --quality=0                    # 0 Düşük, 1 Orta, 2 Yüksek, 3 Ultra
  ```

## Kontroller

| Yaya | Tuş | Gamepad |
|---|---|---|
| Hareket | W A S D | Sol çubuk |
| Sprint / Yürü | Shift / Alt | A |
| Zıpla | Space | X |
| Çömel | C veya Ctrl | B |
| Yumruk | Sol tık | RT |
| Araca bin / in | F veya E | Y |
| Kamera / zoom / arkaya bak | Fare / tekerlek / V | Sağ çubuk |

| Araç | Tuş |
|---|---|
| Gaz / Fren – geri vites | W / S |
| Direksiyon | A / D |
| El freni | Space |
| Far / Korna | H / Q |

Sistem: **Esc** duraklat · **F5** hızlı kayıt · **F9** hızlı yükle · **F8** grafik kalitesi · **F1** kontroller · **F3** hata ayıklama.

## Aşama 1 içeriği

- **Şehir merkezi (Downtown – Solano Merkez):** 222 × 222 m. 3 × 3 kavşaklı 4 şeritli cadde ızgarası (72 m blok aralığı).
  Kaldırımlar, kaldırım taşları, mazgallar, rögar kapakları ve yaya geçidi dekalleri var.
  Merkezde 7–15 katlı, çevrede 3–7 katlı binalar bulunur. Binalar 4 cephe stilinden (klasik tuğla, açık tuğla,
  söveli klasik, cam kule) modüler olarak üretilir; ayrıca hazır binalar kullanılır. Pencerelerde sahte iç mekân shader'ı vardır.
  Sokak lambaları, banklar, saksılar, çöp kutuları, yangın muslukları ve bariyerler yerleştirilmiştir.
- **Karakter:** Quaternius modüler kıyafet gövdesi kullanılıyor (gömlek, pantolon, bot; renkler shader ile modernleştirildi). Kafa base karakterden alınıyor; saç ve sakal ekleniyor. Rig ile birlikte gelen UAL animasyonları kullanılır:
  bekleme, yürüme, koşma, sprint, çömelme, zıplama, iniş, yumruk (sadece üst gövde), oturma ve sürüş.
  Kaldırım basamağı tırmanma, coyote time ve zıplama tamponu desteklenir.
- **Kamera:** Omuz üstü orbit kamera. Spring-arm ile duvara çarpma önlenir, hıza bağlı FOV, yakınlaştırma ve arkaya bakma vardır.
  Araçta kamera otomatik olarak arkaya hizalanır.
- **Araç:** Solano Sedan (VehicleBody3D, arkadan itiş). Torque eğrili 6 ileri vitesli otomatik şanzıman, geri vites,
  hıza duyarlı direksiyon, el freniyle kaydırma, aerodinamik sürtünme vardır.
  Ayrıca far, fren ve stop lambaları, prosedürel motor/lastik/korna sesi, çarpma hasarı, duman ve motor arızası bulunur.
  Ölçülen değerler: 0–100 km/s yaklaşık 8.4 s; 120 km/s'ten fren mesafesi yaklaşık 64 m.
- **Harita sınırları:** Görünmez fiziksel duvarlar vardır; komşu bölgelere giden 12 bağlantı yolu "yol kapalı" bariyerleriyle biter.
  Ek olarak `WorldManager` güvenlik ağı, sınır dışına çıkan veya dünyadan düşen oyuncuyu geri döndürür.
- **Kayıt sistemi:** JSON tabanlıdır (`user://saves/`). `persist` grubundaki her nesne kendi durumunu kaydeder.
- **Grafik:** PBR, AgX tonemap, SSAO/SSIL/SSR/glow/hacimsel sis (Forward+), derinlik sisi ve hava perspektifi kullanılır.
  4 kalite ön ayarı vardır. Performans için MultiMesh ile toplu çizim, importer LOD'ları, görünürlük mesafeleri ve occluder'lar kullanılır.

## Mimari

```
project.godot                Autoload'lar: InputSetup, GameSettings, WorldManager, SaveSystem
systems/world_manager/       WorldManager (bölge yükleme/boşaltma, sınırlar), RegionDefinition
systems/save_system/         SaveSystem (JSON kayıt slotları)
data/regions/world.json      Dünya haritası: tüm bölgeler, sınırları (XZ), komşular, bağlantı noktaları
data/regions/downtown_core.json   Bölge tarifi: ızgara, yol parçaları, bina stilleri, prop yoğunluğu, spawn'lar
data/vehicles/sedan.tres     VehicleSpec (yeni araç = yeni .tres)
scenes/main/main.tscn        Giriş sahnesi (scripts/main/main.gd)
scenes/world/regions/        Bölge sahneleri (RegionRoot alt sınıfları)
scripts/world/               KitLibrary, MeshBatcher, StaticCollisionBuilder, RegionRoot, builders/
scripts/buildings/           ModularBuildingGenerator, BuildingStyles
scripts/player/              PlayerController, CharacterAnimator, CharacterAppearance
scripts/camera/              ThirdPersonCamera
scripts/vehicles/            VehicleController, VehicleSpec
scripts/ui/                  HUD (Türkçe)
scripts/tests/               Otomatik oynanış testi, araç sürüş testi, şehir önizleme
documentation/               Asset lisansları, geliştirme günlüğü
```

### Dünya ve bölge genişletme
Dünya, `data/regions/world.json` içinde tanımlı bölgelerden oluşur. Koordinat sistemi şöyledir: X doğu, Z güney (−Z kuzey).
Birim metredir ve Y yukarıdır.

| Bölge | Durum | Sınırlar (X / Z, m) |
|---|---|---|
| downtown_core – Solano Merkez | **Aktif** | −111…111 / −111…111 |
| commercial_east – Ticaret | Planlı | 111…471 / −111…111 |
| residential_north – Konut | Planlı | −399…399 / −543…−111 |
| industrial_west – Sanayi | Planlı | −543…−111 / −111…111 |
| beach_south – Sahil | Planlı | −399…399 / 111…471 |
| luxury_hills, port_area, airport, highway_ring, rural_north | Planlı | world.json içinde |

Merkezde her kenarda 3 adet olmak üzere 12 bağlantı noktası var (`dt_east_0..2` vb., −72 / 0 / +72 hizasında, 4 şeritli yol).
Yeni bir bölge şu adımlarla eklenir:
1. `world.json`'da ilgili bölgeyi `enabled: true` yapın.
2. Bir `RegionRoot` alt sınıfı ve veri JSON'u ekleyin.
3. Bağlantıları `connects_to` ile eşleyin.

Açılan komşu kenardaki sınır duvarı (`BoundaryBuilder.open_edges_for`) ve yol bariyerleri otomatik olarak kalkar.
`WorldManager` bölgeleri oyuncuya olan mesafeye göre thread'li olarak yükler ve uzaklaşınca boşaltır.

## Testler

```bash
# Otomatik oynanış testi (gerçek ana sahne, simüle girdi; 21 kontrol). Başarılıysa çıkış kodu 0:
godot --headless --path . -- --autotest --no-mouse-capture
# Ekran görüntüleriyle:
godot --path . -- --autotest --no-mouse-capture --shots=/tmp/shots
# Araç sürüş testi (sürüş yüksekliği, 0-100, fren mesafesi, geri vites):
godot --headless --path . res://scenes/tests/vehicle_handling_test.tscn
# Şehir önizleme kameraları:
godot --path . res://scenes/tests/city_preview.tscn -- --out=/tmp/city
```

## Lisans
Kod: proje sahibine aittir. Asset'lerin hepsi CC0'dır; ayrıntılar `documentation/asset_licenses/ASSETS.md` dosyasındadır.
