# Port Solano

Godot 4 ile geliştirilen, **özgün** bir kıyı şehri olan Port Solano'da geçen, genişletilebilir açık dünya
üçüncü şahıs aksiyon oyunu. GTA VI'nın türünden ve hissinden *esinlenir*; hiçbir GTA karakteri, logosu,
haritası, markası, müziği veya varlığı kullanılmaz.

> **Durum:** Aşama 1–2, PART 2 (silah sistemi), PART 3 (araç tuşları) ve PART 4 (Blender ile tasarlanan 3 yeni
> araç) tamamlandı. Sonraki aşamaya geçmeden önce onay bekleniyor.

## Çalıştırma

- Godot **4.7** (Forward+ varsayılan; düşük donanım için Mobile renderer desteklenir).
- Projeyi Godot'da açın (`project.godot`) ve **F5** ile çalıştırın. İlk açılışta asset içe aktarımı birkaç dakika sürer.
- Komut satırı:
  ```bash
  godot --path .                                   # oyunu başlat
  godot --path . --rendering-method mobile         # Mobile renderer
  godot --path . -- --quality=0                    # 0 Düşük, 1 Orta, 2 Yüksek, 3 Ultra, 4 Maksimum (kayıtlı ayarları geçersiz kılar)
  godot --path . -- --safe-graphics                # görüntü bozulduysa: güvenli varsayılanlara (pencereli 1600×900) dön
  ```

## Kontroller

| Yaya | Tuş | Gamepad |
|---|---|---|
| Hareket | W A S D | Sol çubuk |
| Koş (basılı tut) / Hafif koşu — tuşsuz hareket yürümedir | Shift / Alt | A |
| Zıpla | Space | X |
| Çömel | C veya Ctrl | B |
| Ateş et (silahsızken yumruk) | Sol tık | RT |
| Nişan al / dürbün | Sağ tık | LT |
| Şarjör değiştir | R | RB |
| Silah çarkı (basılı tut, fareyle seç, bırak) | Tab | LB |
| Kategori seç (tabanca, hafif makineli, tüfek, pompalı, keskin nişancı) | 1 – 5 | D-pad sağ: sıradaki |
| Silahı kılıfa koy | ` veya 0 | D-pad aşağı |
| Omuz değiştir / atış modu | X / B | D-pad sol |
| Kamera / zoom / arkaya bak | Fare / tekerlek / V | Sağ çubuk |

| Araç | Tuş | Gamepad |
|---|---|---|
| Araca bin / araçtan in | **F** (E kullanılmaz) | Y |
| Gaz | W | RT |
| Fren / geri vites | S | LT |
| Sola / sağa dön | A / D | Sol çubuk |
| El freni | Space | X |
| Kamera değiştir (yakın takip → uzak takip → kaput) | C | D-pad sağ |
| Farları aç / kapat | E | D-pad yukarı |
| Motoru çalıştır / durdur (binince kendiliğinden çalışır) | R | D-pad aşağı |
| Korna | Q | LB |

Aynı tuşun yayada ve araçta farklı işi var: C yayada çömelir, araçta kamera değiştirir; R yayada şarjör
değiştirir, araçta motoru açar/kapar; Space yayada zıplar, araçta el frenidir. Her işlev yalnız kendi bağlamında
çalışır. Duman testi bunu ve aynı bağlamda tuş çakışması olmadığını kontrol eder.

Sistem: **Esc** menü (harita/GPS, grafik, oyun) · **F5** hızlı kayıt · **F9** hızlı yükle · **F8** grafik kalitesi · **F6** hava (kuru → yağmur → yağmur sonrası) · **F1** kontroller · **F3** hata ayıklama.
Zaman: **T** saati 1 saat ileri al · **N** gün/gece döngüsünü başlat/durdur (varsayılan: 1 oyun günü = 24 dakika).

### ESC menüsü — harita, GPS ve grafik ayarları

**Esc** oyunu duraklatır (oyuncu, araçlar, NPC'ler, silahlar, fizik, gün saati, hava ve ezan durur) ve menüyü açar;
oyun dünyası arkada bulanık ve karartılmış görünür, HUD gizlenir, fare imleci görünür olur. **Esc** tekrar basınca
menü kapanır, oyun ve fare kontrolü geri gelir. Sekmeler: **HARİTA** (ilk açılan), **GRAFİK**, **OYUN**
(devam, hızlı kayıt/yükle, kontroller, çıkış). **Q / E** (gamepad LB / RB) sekme değiştirir.

- **Harita:** OSM bölge verisinden üretilen 1 piksel = 1 m harita (6 karo, Beyoğlu'ndan Beylerbeyi'ne), oyuncunun
  gerçek konumu ve baktığı yön (araçtayken aracın), polis, hastane, benzinlik, garaj/otopark, mağaza/market, iskele
  ve önemli yerler (lejanttan açılıp kapanır). Tekerlek: imlecin olduğu yere yakınlaş/uzaklaş · sol tık sürükle: kaydır ·
  sol tık: hedef (ikonun üstüne tıklamak o yeri hedefler) · sağ tık / Delete: hedefi kaldır · **C**: konumuma dön.
- **GPS:** Hedef seçilince araç yolları ağı üzerinde (3465 kavşak, 15 Temmuz Şehitler Köprüsü dahil) A* ile en kısa
  rota çizilir; mesafe ve tahmini süre gösterilir. Menü kapalıyken sol üstte GPS şeridi kalan mesafeyi ve sıradaki
  dönüşün yönünü gösterir; rota hareket ettikçe yenilenir, hedefe 20 m kala "Hedefe ulaşıldı" denir.
- **Grafik:** ekran modu (pencereli / kenarlıksız / tam ekran), çözünürlük (pencereli modda), V-Sync, FPS sınırı
  (30/60/90/120/sınırsız), genel kalite (Düşük/Orta/Yüksek/Ultra/Maksimum, tek ayar değişince "Özel"), doku kalitesi,
  gölge kalitesi, görüş mesafesi (kamera uzaklığı + LOD + bölge yükleme mesafesi), kenar yumuşatma (FXAA / MSAA / TAA),
  anizotropik filtre, render ölçeği (%50–100, FSR), ortam ışığı (SSAO/SSIL), efekt kalitesi. Hepsi gerçek
  Viewport / RenderingServer / DisplayServer / ışık / kamera ayarlarına bağlıdır. **Uygula** ile uygulanır ve
  `user://settings.cfg` (ConfigFile) dosyasına kaydedilir; oyun her açılışta bunu yükler. **Varsayılanlara dön**
  güvenli ayarlara döner. Ekran ayarı değişince 15 sn içinde **Koru** denmezse eski ayara otomatik dönülür
  (onaylanana kadar dosyada eski ayar durur); görüntü tamamen bozulursa `-- --safe-graphics` ile başlatın.
- Harita verisini yeniden üretmek: `python3 tools/map/build_map.py` (Pillow, shapely; `data/regions/*.json` +
  `data/osm/*_overpass.json` → `assets/textures/map/*.png` + `data/istanbul/map.json`).
- Sınırlar: görev sistemi henüz olmadığı için haritada görev noktası yok. Beylerbeyi'nin iç sokakları harita
  alanı içinde ana yol ağına bağlanmıyor (gerçek bağlantı harita dışında); oraya rota en yakın ulaşılabilir noktaya
  kadar çizilir, kalan kısım kesikli düz çizgidir. Su ve bayrak gibi shader animasyonları duraklatmada akmaya devam eder.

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
  Lastik tutuşu gerçek asfalt değerlerindedir (`friction_slip` ≈ 0.95–1.25): araç virajda en fazla ~1–1.3 g
  yanal ivmeyle kayar, devrilmez (tam direksiyonda 20–110 km/s, gövde yatışı 2–6°).
- **Harita sınırları:** Görünmez fiziksel duvarlar vardır; komşu bölgelere giden 12 bağlantı yolu "yol kapalı" bariyerleriyle biter.
  Ek olarak `WorldManager` güvenlik ağı, sınır dışına çıkan veya dünyadan düşen oyuncuyu geri döndürür.
- **Kayıt sistemi:** JSON tabanlıdır (`user://saves/`). `persist` grubundaki her nesne kendi durumunu kaydeder.
- **Grafik:** PBR, AgX tonemap, SSAO/SSIL/SSR/glow/hacimsel sis (Forward+), derinlik sisi ve hava perspektifi kullanılır.
  Beş kalite seviyesi (**F8** ile veya ESC → GRAFİK menüsünden değişir, her ayar ayrıca değiştirilebilir): Düşük, Orta, Yüksek, Ultra, **Maksimum** (masaüstünde varsayılan).
  Maksimum: TAA + 4× MSAA, 16× anizotropik filtre, Ultra SSAO/SSIL, 128 adımlı SSR, 500 m güneş gölgesi
  (16K atlas, PCSS yumuşak gölge — duvar dibinde keskin, uzakta yumuşak), 512'lik gökyüzü yansıması, uzak alan
  bulanıklığı, geniş bloom. Binalarda pencere arkasında gerçek derinlikli odalar (interior mapping, kit'in CC0 oda
  görselleri), 18 cm içeride cam + görünen pervaz (paralaks), Fresnel cam yansıması, sıva/taş derz/korniş kabartması
  (normal), kiremitlerde yuvarlak profil normali; deniz üç katmanlı kayan dalga normali ve SSR ile şehri yansıtır.
  Deneysel: `--sdfgi` (gerçek zamanlı GI; dar sokakları fazla karartıyor) ve `--auto-exposure` (açık manzarayı
  soluklaştırıyor) — ikisi de testte kötü sonuç verdiği için varsayılan kapalı.
  4 kalite ön ayarı vardır. Performans için MultiMesh ile toplu çizim, importer LOD'ları, görünürlük mesafeleri ve occluder'lar kullanılır.

## Aşama 2 içeriği — şehir ortamı genişletmesi

Ekran görüntüleri: `documentation/screenshots/phase2/` (gündüz ve gece).

- **Harita genişlemesi:** Yeni bölge **Doğu Çarşı (commercial_east)**, x = 111…399. Merkezin doğu kenarına bağlanır ve merkezin
  koordinatları değişmez. Üç doğu–batı caddesi x = 111'de kesintisiz devam eder (`region_seam_test`).
  Kuzey/güney/doğu kenarlarında gelecek bölgeler için 11 bağlantı noktası bırakıldı. Yeni planlı bölge: `commercial_east_outer`.
  Şehirde artık 21 kavşak, 115 bina, 2 park, 2 meydan ve 2 otopark var.
- **Yollar:** Her ızgara çizgisinin bir sınıfı var. **Cadde** iki yönde 2'şer şeritlidir: çift sarı orta çizgi ve kesikli şerit
  çizgileri. **Ara sokak** iki yönde 1'er şeritlidir: kesikli orta çizgi ve kaldırım kenarında park şeridi.
  Her kavşak girişinde dur çizgisi ve şerit okları bulunur.
  Her kavşağın dört köşesinde direk kollu trafik lambası vardır; D–B ve K–G yönleri ters fazda yanar (shader saatiyle, 30 s döngü).
  Ara sokaklarda park etmiş araçlar bulunur.
- **Binalar:** Merkez bloklarda **gökdelenler** vardır: 2–4 katlı podyum ve üstünde geri çekilmiş kule, yaklaşık 40–90 m (şu an 3 adet).
  Yeni **balkonlu konut** stili eklendi. 7 renk paleti var (kumtaşı, gri taş, terrakota, beyaz sıva, koyu/bronz/açık cam).
  Dükkân tenteleri, balkonlar, çatı su depoları, kulelerde teknik kat ve kırmızı uyarı ışıklı anten direği bulunur.
- **Çevre:** Kaldırımlarda ızgaralı çukurlarda sokak ağaçları var.
  **Park:** çim, çakıl yollar, çeşmeli merkez, çalı sınırı, ağaçlar, çiçek ve otlar, banklar ve lambalar.
  **Meydan:** taş döşeme, çeşme, ağaç halkası ve kenar ağaç sıraları, banklar, babalar ve reklam panosu.
  **Otopark:** park yeri çizgileri, park etmiş araçlar, lambalar ve kenar ağaçları.
- **Materyaller:** Poly Haven PBR zemin dokuları (asfalt, beton döşeme, çakıl, çim) kullanıldı.
  Dokular dünya-uzayı triplanar olarak gerçek ölçekte döşenir; normal, roughness ve AO haritaları vardır.
  Ortak materyal kütüphanesi `MaterialLibrary`'dir; cam materyali iyileştirildi.
- **Aydınlatma:** Tam gün/gece döngüsü var (güneş, ay, gökyüzü, ortam ışığı, pozlama, glow). Gece pencerelerin %55'i yanar ve
  ılık/soğuk tonlar karışır. Lamba ampulleri parlar, reklam panoları arkadan aydınlatılır.
  `CityLightPool`, kameraya en yakın 36 noktaya gerçek OmniLight taşır; ışıklar mesafeyle söner ve gündüz tamamen kapanır.
- **Performans:** Tüm sahne verileri, `perf_benchmark` (yazılım renderer, 5 görünüm ortalaması) ile ölçüldü.
  | Ölçüm | Önce | Sonra |
  |---|---|---|
  | Draw call | 4797 | 3071 |
  | Primitive | 4.58 M | 2.22 M |
  | Video bellek | 945 MB | 474 MB |
  | Doku bellek | 868 MB | 382 MB |

  Uygulananlar:
  - 3B dokular VRAM sıkıştırmalı ve mipmap'li.
  - Prop'lar MultiMesh'te toplanıyor ve görünürlük mesafesi var.
  - Binalar blok başına toplanıyor.
  - Cepheler yerine bina başına tek gölge kutusu var.
  - Yollar gölge düşürmüyor.

## PART 2 — Silah sistemi ve savaş animasyonları

* **12 silah, 5 kategori** (`data/weapons/*.tres`, her biri ayrı model, ses ve istatistik):
  P-9 Servis, Kartal .50 ağır tabanca, Gölge-9 susturuculu · Vespa MK hafif makineli, Kobra-K kompakt ·
  Karakurt-47, Atmaca TR-5 taktik, Liman M4K karabina · Bekçi-12 pompalı, Doğan yarı otomatik av tüfeği ·
  Sahil L-30 sürgülü keskin nişancı, Avcı DMR dürbünlü tüfek. Yeni silah = yeni `.tres` (kod gerekmez).
* **Modeller:** CC0 Quaternius silahları gerçek ölçekte; şarjör, sürgü, pompa, kurma kolu ve sürgü mekanizması ayrı
  hareketli parçalar. Düz renkli kutu görünümü yerine PBR çelik (Poly Haven metal doku), noktalı polimer ve
  vernikli ahşap malzemeler.
* **Animasyon:** silah her karede karakterin *o anki* animasyonlu omuzlarına göre konumlanır. Her iki kol
  `TwoBoneIK3D` ile silaha çözülür, el yönü ve parmak kavrayışı `HandPoseModifier` ile, gövde ve baş nişan yönüne
  `AimSpineModifier` ile döner. Kategoriye özel klipler `AnimationPlayer` ile oynatılır (`WeaponAnimLibrary`):
  çekme (bacak / göğüs / sırt kılıfından), kılıfa koyma, şarjörlü ve boş şarjörlü doldurma (tabancada şarjör düşer,
  sürgü açık kalır; tüfekte kurma kolu çekilir), pompalıda tek tek fişek doldurma ve pompa, keskin nişancıda
  sürgü çekme. Ayrıca bekleme (hazır), nişan, nişanlı yürüme/koşma (yan ve geri adım; geri yürüyüşte
  animasyon ters oynar), çömelerek nişan/yürüme, silahla koşu duruşu, isabet tepkisi ve silah değiştirme.
  Klipler kategoriye göre seçilir, aynı anda tek klip çalışır; istekler kuyruğa alınır ya da reddedilir.
* **Nişan:** GTA tarzı sağ omuz kamerası (X ile omuz değişir), nişan alınca yakınlaşma ve FOV. Namlu her karede
  kamera merkez ışınının vurduğu noktaya döner. Mermi namludan çıkar ve nişangâhın gösterdiği yere gider; arada
  engel varsa nişangâhta engel işareti çıkar. Kalçadan ateşte silah önce kalkar (savaş duruşu).
* **Geri tepme:** silaha özgü kamera tepmesi ve doğal geri dönüş; silah modelinde yay tabanlı tepme (geri itme,
  namlu kalkması); omuz ve gövde tepkisi. Sürekli ateşte artan tepme ve sapma (bloom).
* **Atış:** RayCast hitscan, pompalıda saçma, keskin nişancıda yerçekimli fiziksel mermi, ince yüzeylerden delip
  geçme, mesafeye göre hasar düşüşü. Kafa / gövde / uzuv hasar çarpanları, NPC'lerde isabet tepkisi, ölüm ve
  kaçma. Namlu alevi, duman, iz mermisi, kovan, yüzeye göre isabet efekti ve mermi deliği. Yakın ve uzak atış
  sesleri, mekanik sesler ve ortam yankısı.
* **Arayüz:** nişangâh (sapma ile açılır, isabet ve öldürme işareti), mühimmat paneli, dürbün görünümü ve 6 dilimli
  silah çarkı. Çarkta silahın üzerine gelince istatistik kartı açılır: ad, kategori, hasar, şarjör, toplam
  mühimmat, atış modu, doldurma süresi, atış hızı, geri tepme, nişan hassasiyeti, etkili menzil.

Ekran görüntüleri: `documentation/screenshots/part2/` (tabanca / tüfek nişan ve ateş, isabet izleri, şarjör değiştirme,
çömelerek nişan, NPC isabeti, pompalı fişek doldurma, dürbün, silah çarkı, tüfekle koşu).

## PART 4 — Blender ile tasarlanan araçlar

Şehirde üç yeni, özgün araç var. Hepsi başlangıç noktasının yanında, caddenin doğu kaldırımına park edilmiş:

| Araç | Tip | Öne çıkan | Üçgen |
|---|---|---|---|
| **Solano Aurora GT** | Kırmızı, önden motorlu coupe (arkadan itiş) | Sarı kaliper, dörtlü egzoz, taba iç döşeme | 113 bin |
| **Solano Terra EV** | Petrol yeşili elektrikli SUV (dört çeker) | Kabartmalı krom ızgara, kabarık kaput, siyah yüzen tavan, tavan rayları, türbin jant | 128 bin |
| **Solano Vento R** | Gümüş, ortadan motorlu süper otomobil (dört çeker) | Cam altında motor, yan hava girişi, arka kanat | 132 bin |

* Modeller Blender 5.3'te Python ile **koddan üretilir**: `tools/blender/cars/` (`designs.py` tasarımlar,
  `car_lib.py` gövde, detay ve tekerlek üretimi, `build_car.py` komut satırı). Gerçek marka, logo veya tasarım
  kopyalanmadı.
* **Detaylar:**
  * Cam: ön, arka ve yan camlar; siyah serigrafi bantları; içerisi görünüyor.
  * Işıklar: lensli farlar ve stoplar, sinyaller.
  * Gövde: ızgaralar, kapı aralıkları ve kolları, aynalar, plaka yuvası, içi boş egzozlar.
  * Tekerlek: diş oluklu lastikler, jant kolları ve bijonlar, delikli fren diskleri, fren kaliperleri.
  * İç mekân: gösterge paneli ve ekranlar, direksiyon, koltuklar, konsol.
* **Oyunda:**
  * Dört tekerlek ayrı döner; kaliperler direksiyonla döner ama tekerlekle dönmez.
  * Boya vernikli; cam yarı saydam.
  * Farlar (E) far ve stop elemanlarını yakar.
  * Kaput kamerası (C) her araçta kendi yüksekliğinde.
* Ölçülen 0–100 km/s süreleri: Aurora GT 5.2 sn, Terra EV 5.5 sn, Vento R 3.9 sn.

Ayrıntılar, QA sonuçları ve bilinen sınırlamalar: `documentation/development_log/2026-12-09_part4_araclar.md`.
Ekran görüntüleri: `documentation/screenshots/cars/` (Blender render'ları ve oyun içi görüntüler).

## Kadın oyuncu karakteri (Blender)

Oyuncu artık Blender'da kodla giydirilmiş, özgün bir kadın karakter:

* **Taban:** Quaternius Universal Base Characters kadın gövdesi (CC0). İskelet aynı, bu yüzden tüm animasyonlar
  (yürüme, koşu, çömelme, silah, araç) değişmeden çalışıyor.
* **Kıyafet:** kısa siyah deri ceket (yakalar, dik yaka, orta fermuar ve çekme dili, cep fermuarları, kol ve
  omuz dikişleri, bel bandı ve manşetler), içeri sokulmuş beyaz tişört, kot pantolon (kemer ve toka, kemer
  köprüleri, ön ve arka cepler, katlanmış paçalar), beyaz spor ayakkabı (ayrı taban, bağcıklar, topuk şeridi).
* **Saç ve aksesuar:** geriye taranmış saç tutamları ve at kuyruğu, saç tokası, altın halka küpeler, gerdanlık,
  kol saati.
* **Üretim:** `tools/blender/character/build_female.py` (Blender 5.3). Dokular (kot, deri, saç) numpy ile üretilir.
* **Boyut:** yaklaşık 80 bin üçgen.

Ekran görüntüleri: `documentation/screenshots/character/`.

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
scripts/world/               KitLibrary, MeshBatcher, StaticCollisionBuilder, RegionRoot, RegionBuildContext,
                             ProcPieces, VegetationLibrary, builders/ (sokak ağı, blok planlayıcı, prop,
                             park, meydan), roads/ (yol mobilyası, otopark), materials/ (MaterialLibrary)
scripts/buildings/           ModularBuildingGenerator, BuildingStyles, BuildingPalette, BuildingFactory
scripts/environment/         EnvironmentController (gün/gece), CityLightingBuilder, CityLightPool
scripts/player/              PlayerController, CharacterAnimator, CharacterAppearance
scripts/camera/              ThirdPersonCamera
scripts/vehicles/            VehicleController, VehicleSpec
scripts/ui/                  HUD (Türkçe); ui/combat/ nişangâh, silah çarkı, mühimmat, dürbün
scripts/combat/              WeaponData, WeaponRegistry, WeaponInventory, WeaponModelBuilder, WeaponMaterials,
                             CombatController, Ballistics, BallisticProjectile, DamageInfo, HealthComponent, Hitbox
scripts/combat/rig/          WeaponRig, WeaponAnimLibrary, AimSpine/WeaponPose/HandPose SkeletonModifier3D'leri
scripts/combat/fx|audio/     WeaponFX (havuzlu efektler), WeaponAudio (3B ses, yankı)
scripts/npc/                 NpcCharacter (vuruş bölgeleri, tepki, kaçma, ölüm), NpcSpawner
data/weapons/                Silah tanımları (.tres)
scripts/tests/               Otomatik oynanış testi, araç sürüş testi, şehir önizleme
documentation/               Asset lisansları, geliştirme günlüğü
```

### İstanbul haritası (OpenStreetMap + Copernicus DEM)
Ana harita İstanbul'un altı komşu bölgesidir; hepsi gerçek ölçekte (karo başına ≈1,85 × 2 km) ve aynı koordinat merkezindedir:

- **Beyoğlu–Galata–Karaköy** (`istanbul_beyoglu`): İstiklal, Tarlabaşı, Kemeraltı, Necatibey, Galip Dede, Sıraselviler…
  Oyuncu Galata Kulesi'nin yanında başlar.
- **Eminönü–Sultanahmet** (`istanbul_sultanahmet`): Galata Köprüsü'nün güney yarısı, Yeni Cami, Divanyolu, Ayasofya,
  Sultanahmet Camii (OSM 3B parçalarıyla: ana kubbe, yarım kubbeler, altı minare), At Meydanı.
  İki bölge z = 995,17'de birleşir; köprü sınırdan geçer ve sınır duvarı bu kenarda açıktır.
- **Kabataş–Dolmabahçe** (`istanbul_kabatas`), **Beşiktaş** (`istanbul_besiktas`), **Ortaköy** (`istanbul_ortakoy`) ve
  **Beylerbeyi** (`istanbul_beylerbeyi`): Boğaz kıyısı boyunca doğuya/kuzeye uzanan dört karo (Dolmabahçe Sarayı,
  Beşiktaş çarşısı, Ortaköy Camii, Beylerbeyi Sarayı; Kabataş karosunun doğu kenarında Üsküdar sahili).
- **15 Temmuz Şehitler Köprüsü**: Ortaköy ile Beylerbeyi arasında, OSM'deki köprü dış hattı ve kule izlerinden
  (way 403255158) `BosphorusBridge` (`scripts/world/builders/bosphorus_bridge.gd`) ile prosedürel kurulur: ≈1550 m tabliye (31,5 m genişlik,
  3+3 şerit, refüj, korkuluk), 165 m kuleler, parabolik ana kablolar, zikzak askılar, gece LED hatları; tabliye ortada
  deniz üstünde ≈68 m'dir (uçlarda eğim sıfır, en dik yer ≈%6,8). Üzerinde yürünür ve sürülür (çarpışma var).
  Dönüştürücü (`--grade-bridge`) köprü uçlarında araziyi tabliye genişliğinde düz bir yol yatağına (yarma/dolgu)
  çevirir; tabliye bu seviyeye basamaksız bağlanır.
  Oyunda Ortaköy veya Beylerbeyi yüklendiğinde bir kez kurulur ve kalır.

Boğaz'da deniz trafiği vardır (`SeaTraffic`, rotalar `data/istanbul/sea_routes.json`): Karaköy–Eminönü–Kadıköy
vapurları iskelelere yanaşır, kargo gemileri köprünün altından Boğaz boyunca geçer, motorbotlar ve balıkçı
tekneleri dolaşır. Kıyıda simit tezgâhları, çay bahçeleri ve balıkçı tekneleri; camilerde ayrıntılı minareler
(şerefe, külah, alem) bulunur. **F7** en yakın camilerden ezanı başlatır/durdurur; vakit gelince (oyun saati) ezan
kendiliğinden okunur (ses: Wikimedia Commons, CC0).

Arazi gerçek: Copernicus GLO-30 yükseklik modelinden 10 m ızgara (Galata ≈48 m, Taksim ≈79 m, Karaköy ≈3 m, deniz 0).
Sokaklar, kaldırımlar, rıhtım ve binalar yokuşu izler. Binalarda kiremit kırma çatılar, sokak cephelerinde cumba ve
demir korkuluklu balkonlar, çatı su depoları prosedürel olarak eklenir (veri değil, kural tabanlı).
Binalar kutu değildir: saçak kornişi, dükkân saçağı, köşe plastırları, çekme çatı katları, çatılarda çanak anten,
güneş enerjili su ısıtıcısı, baca ve TV anteni vardır. Dar sokaklarda karşılıklı çamaşır ipleri (rüzgârda sallanan
çamaşırlar), balkonlarda gönderde Türk bayrakları ve bazı cephelerde asılı büyük bayraklar bulunur (bayrak,
Türk Bayrağı Kanunu ölçüleriyle shader'da çizilir). Hepsi tohumlu kurallarla yerleşir, OSM verisi değildir.
**Cephe seti (Blender):** Sokağa bakan cepheler artık boyalı düz duvar değil, Blender'da üretilen gerçek 3B
modüllerden kurulur (`tools/blender/buildings/build_facade_kit.py` → `assets/models/buildings/facade_kit.glb`).
12 mimari üslup vardır: Levanten neoklasik, art nouveau, ahşap Osmanlı evi, 1960 apartmanı, 1980 apartmanı,
modern, taş han, tuğla, ofis, sıvalı sıra ev, neo-Osmanlı (sivri kemer + çini) ve brüt beton. Her üslubun zemin kat
(dükkân, kapı, pencere) ve üst kat (iki pencere tipi, balkon, cumba) modülleri vardır: girintili pencereler,
kasalar, denizlikler, söveler, kemerler, kepenkler, demir / cam / beton korkuluklu balkonlar, konsollar, klimalar.
Her binanın üslubu, rengi, sütun ritmi (pencere / balkon / cumba) ve kapı yeri tohumundan seçilir; bina gerçek
OSM planını ve yüksekliğini korur. Modüller MultiMesh ile 100 m'lik karolarda çizilir; uzakta (Görüş mesafesi
ayarına göre 150–260 m) aynı duvar shader'lı düz cepheye geçer, "Düşük" görüş ayarında set kapalıdır.
**Sürülebilir şehir:** Sokak ağı gerçek İstanbul planıdır ama araç yolları sürüş için genişletilmiştir. Her araç
yolu en az iki şerittir (ara sokak 7 m, cadde 8–9 m, ana cadde / bulvar 11–15 m ve 3–4 şerit, otoyol 15,5 m ve
4 şerit); tek yönlü ana caddeler 3 şeritlidir. Binalar yol kenarından en az 2,2 m (kaldırım payı) geri
çekilir; bunun için çok küçülen binalar kaldırılır. Asfaltta şerit çizgileri vardır: kesikli şerit ayırıcılar,
çift yönlü geniş yollarda çift düz orta çizgi, cadde ve üstü yollarda kenar çizgisi, 8 m ve daha geniş yolların
kavşaklarında yaya geçidi. Çizgiler dekal değil, asfalttan kesilmiş ayrı bir zemin katmanıdır (titreme yapmaz).
Binaların zemin katı sokak tarafındaki en yüksek zemine oturur; yokuşun alt tarafında kalan kısım taş kaide
olarak örülür (kaldırım artık dükkân camını kesmez). Dükkân tabelaları kaldırıldı.
Gece: en yakın lambalar gerçek (bir kısmı gölgeli) ışıktır; uzaktaki lambalar, duvar lambaları ve dükkân camları
zemine ışık havuzu düşürür (decal). Lambası haritada olmayan caddelere ~24 m'de bir cephe armatürü varsayılır.
**F6** havayı değiştirir: kuru → **yağmur** → yağmur sonrası (ıslak zemin, yavaşça kurur). Yağmurda kapalı gök,
pus, düşen damlalar (kamera çevresinde GPU parçacıkları), çatıya/tenteye/zemine çarpan damlanın **sıçraması**,
birikintilerde halkalar ve sentezlenmiş yağmur sesi vardır; zemin koyulaşır, parlar, ışıkları yansıtır
(`--rain=1` / `--wet=1` ile önizleme).

```
# DEM (repoda yok, 20 MB):
curl -o cop.tif https://copernicus-dem-30m.s3.amazonaws.com/Copernicus_DSM_COG_10_N41_00_E028_00_DEM/Copernicus_DSM_COG_10_N41_00_E028_00_DEM.tif
python3 tools/osm/osm_to_region.py data/osm/beyoglu_overpass.json data/regions/istanbul_beyoglu.json \
    --bbox 41.0205 28.968 41.0385 28.990 --id istanbul_beyoglu --name "Beyoğlu" --origin 41.0295 28.979 --dem cop.tif
python3 tools/osm/osm_to_region.py data/osm/sultanahmet_overpass.json data/regions/istanbul_sultanahmet.json \
    --bbox 41.0025 28.968 41.0205 28.990 --id istanbul_sultanahmet --name "Eminönü–Sultanahmet" --origin 41.0295 28.979 --dem cop.tif
# Doğudaki karolar iki DEM karosu ister (batıdan doğuya; dosya adında E028 / E029 olmalı):
curl -o N41E028.tif https://copernicus-dem-30m.s3.amazonaws.com/Copernicus_DSM_COG_10_N41_00_E028_00_DEM/Copernicus_DSM_COG_10_N41_00_E028_00_DEM.tif
curl -o N41E029.tif https://copernicus-dem-30m.s3.amazonaws.com/Copernicus_DSM_COG_10_N41_00_E029_00_DEM/Copernicus_DSM_COG_10_N41_00_E029_00_DEM.tif
python3 tools/osm/osm_to_region.py data/osm/ortakoy_overpass.json data/regions/istanbul_ortakoy.json \
    --bbox 41.0385 29.012 41.0565 29.034 --id istanbul_ortakoy --name "Ortaköy" --origin 41.0295 28.979 --dem N41E028.tif N41E029.tif \
    --grade-bridge data/osm/bosphorus_bridge.json
# (kabatas 41.0205 28.990 41.0385 29.012 · besiktas 41.0385 28.990 41.0565 29.012 · beylerbeyi 41.0385 29.034 41.0565 29.056;
#  --grade-bridge yalnızca köprü ucu olan ortakoy ve beylerbeyi için)
```
Dönüştürücü (shapely + mapbox_earcut + numpy/scipy/tifffile) OSM verisini oyun paketine çevirir: arazi ızgarası,
zemin katmanları, kaldırım kenarları, rıhtım, köprü tabliyeleri, bina tabanları + yükseklikleri + türleri, OSM 3B
bina parçaları (kubbe, soğan kubbe, minare), sokağa bakan cepheler, ağaçlar, lambalar, spawn'lar ve test noktaları.
Oyunda `scripts/world/regions/osm_region.gd` bunu 200 m'lik karolar hâlinde mesh + çarpışmaya çevirir (bölge başına ≈3–4 sn).
Bilinen sınırlar: DEM bir yüzey modeli olduğu için zemin yumuşatılarak tahmin edilir; kat etiketi olmayan binalar
tahmini 4–7 kat; harita çerçevesinin dışı deniz olarak görünür.
Veri: © OpenStreetMap contributors (ODbL); Copernicus DEM © DLR e.V. / © Airbus Defence and Space GmbH, provided under
COPERNICUS by the European Union and ESA.
Port Solano bölgeleri silinmedi; `world.json`'da `enabled: true` ve `start_region` ile geri açılabilir.

### Dünya ve bölge genişletme
Dünya, `data/regions/world.json` içinde tanımlı bölgelerden oluşur. Koordinat sistemi şöyledir: X doğu, Z güney (−Z kuzey).
Birim metredir ve Y yukarıdır.

| Bölge | Durum | Sınırlar (X / Z, m) |
|---|---|---|
| **istanbul_beyoglu – Beyoğlu–Galata–Karaköy (OpenStreetMap, 1:1)** | **Aktif — ana harita** | −923.7…923.7 / −995.2…995.2 |
| **istanbul_sultanahmet – Eminönü–Sultanahmet (OpenStreetMap, 1:1)** | **Aktif** | −923.7…923.7 / 995.2…2985.5 |
| **istanbul_kabatas – Kabataş–Dolmabahçe (OpenStreetMap, 1:1)** | **Aktif** | 923.7…2771.2 / −995.2…995.2 |
| **istanbul_besiktas – Beşiktaş (OpenStreetMap, 1:1)** | **Aktif** | 923.7…2771.2 / −2985.5…−995.2 |
| **istanbul_ortakoy – Ortaköy (OpenStreetMap, 1:1)** | **Aktif** | 2771.2…4618.7 / −2985.5…−995.2 |
| **istanbul_beylerbeyi – Beylerbeyi (OpenStreetMap, 1:1)** | **Aktif** | 4618.7…6466.2 / −2985.5…−995.2 |
| downtown_core – Solano Merkez | Kapalı (Port Solano) | −111…111 / −111…111 |
| commercial_east – Doğu Çarşı | Kapalı (Port Solano) | 111…399 / −111…111 |
| commercial_east_outer – Doğu Çarşı dış | Planlı | 399…471 / −111…111 |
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
# Otomatik oynanış testi (gerçek ana sahne, simüle girdi ve gerçek tuş olayları; 38 kontrol: araç tuşları, tuş çakışması dahil). Başarılıysa çıkış kodu 0:
godot --headless --path . -- --autotest --no-mouse-capture
# Silah sistemi testi (çekme, konum, nişan, ateş, tepme, doldurma, geçişler, değiştirme, NPC hasarı,
# kamera-nişangâh hizası + pompa, sürgü, dürbün, sürgü kilidi). Başarılıysa çıkış kodu 0:
godot --headless --path . -- --weapontest --no-mouse-capture --no-npcs
# NPC hasar testi (vuruş bölgeleri, çarpanlar, ölüm, yeniden doğma):
godot --headless --path . res://scenes/tests/npc_damage_test.tscn
# Ekran görüntüleriyle:
godot --path . -- --autotest --no-mouse-capture --shots=/tmp/shots
# Araç sürüş testi (sürüş yüksekliği, 0-100, fren mesafesi, geri vites; varsayılan sedan):
godot --headless --path . res://scenes/tests/vehicle_handling_test.tscn -- --vehicle=res://data/vehicles/vento_r.tres
# Viraj / devrilme testi (20–110 km/s, tam sol ve sağ direksiyon 4 sn; devrilirse çıkış kodu 1;
# --set=friction_slip:1.1 gibi değerlerle ayar denemesi yapılabilir):
godot --headless --path . res://scenes/tests/vehicle_handling_test.tscn -- --turn --vehicle=res://data/vehicles/sedan.tres
# Yeni araçların oyun içi ekran görüntüleri (çapraz, jant, kabin, akşam farlar, sürüş, kaput kamerası):
godot --path . -- --carshots=/tmp/cars --no-mouse-capture --no-npcs
# Karakterin oyun içi ekran görüntüleri (çapraz, arka, yüz, ayakkabı, koşu, nişan):
godot --path . -- --charshots=/tmp/char --no-mouse-capture --no-npcs
# Kadın karakteri Blender'da yeniden üretme (GLB + önizleme render'ları):
blender -b --factory-startup --python-exit-code 1 -P tools/blender/character/build_female.py -- --out assets/characters/solano_female/solano_female.glb --render /tmp/f --pose Idle
# Araç modellerini Blender'da yeniden üretme (render ve GLB):
blender -b --factory-startup --python-exit-code 1 -P tools/blender/cars/build_car.py -- --car terra_ev --out /tmp/terra_ev.glb
# Şehir önizleme kameraları (--only=..., --time=21.5 gece, --east Doğu Çarşı'yı da kur):
godot --path . res://scenes/tests/city_preview.tscn -- --out=/tmp/city
# Şehir QA: yol ağı bağlantısı, şeritler boş/kesintisiz, bina çakışması, kaldırımda yürünebilirlik:
godot --headless --path . res://scenes/tests/city_qa_test.tscn
# Boğaz köprüsü sürüş testi (ana sahne; Ortaköy/Beylerbeyi akışı, uç basamak profili, arabayla köprüyü geçme):
#   godot --path . -- --bridgetest --no-mouse-capture [--shots=DIR] [--reverse]
# ESC menüsü testi (duraklatma, donma, harita konumu, tıklama → GPS rotası, Q/E, tüm grafik ayarlarının motor
# durumuna etkisi, settings.cfg kaydet/yükle, ekran ayarı otomatik geri dönüş, varsayılanlar, kapanış):
#   godot --path . --resolution 1280x720 -- --menutest --no-mouse-capture --quality=2 [--shots=DIR]
# Bölge birleşimi (x=111'de yol yüzeyi kesintisiz):
godot --headless --path . res://scenes/tests/region_seam_test.tscn
# Performans ölçümü (draw call, primitive, bellek):
godot --path . res://scenes/tests/perf_benchmark.tscn -- --label=test --out=/tmp/perf.json
```

## Lisans
Kod: proje sahibine aittir. Harici asset'lerin hepsi CC0'dır; PART 4 araçları bu projede üretildi. Ayrıntılar
`documentation/asset_licenses/ASSETS.md` dosyasındadır.
