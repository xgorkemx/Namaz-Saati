# Asset listesi ve lisanslar (Aşama 1 + Aşama 2)

Projedeki her harici dosya aşağıda listelenmiştir. Hepsi **CC0 1.0 (Public Domain)** lisanslıdır:
ücretsizdir, ticari kullanıma izin verir ve atıf zorunlu değildir (yine de aşağıda atıf yapılmıştır).
Hepsi indirildikten sonra Godot 4.7'de içe aktarılıp oyunda render edilerek test edilmiştir.

| Paket / Asset | Kaynak | Yazar | Lisans | Proje yolu | Godot uyumu |
|---|---|---|---|---|---|
| Downtown City MegaKit (cephe modülleri, yollar, kavşaklar, çatı, dekaller, prop'lar, hazır binalar) | https://quaternius.itch.io/downtown-city-megakit | Quaternius | CC0 1.0 | `assets/buildings/downtown_city_kit/` | glTF 2.0 — doğrudan içe aktarım. Vertex-color albedo kapatıldı, cam ve sahte iç mekân materyalleri `KitLibrary` içinde düzeltiliyor. |
| Universal Base Characters (Superhero_Male/Female, saç, kaş, sakal) | https://quaternius.itch.io/universal-base-characters | Quaternius | CC0 1.0 | `assets/characters/universal_base_characters/` | glTF 2.0 — UE uyumlu iskelet. Pakette eksik olan `*_png.png` doku URI'leri mevcut PNG'lere yönlendirildi; Godot (OpenGL) formatlı normal haritaları kullanıldı. |
| Modular Character Outfits – Fantasy (Standard): Male_Peasant kıyafeti ve modüler parçaları (kullanılmayan diğer kıyafetler repoya eklenmedi) | https://quaternius.itch.io/modular-character-outfits-fantasy | Quaternius | CC0 1.0 | `assets/characters/modular_outfits/` | glTF 2.0 — Universal Base Characters ile aynı iskelet. Oyuncu Male_Peasant'ı giyiyor. Fantastik renkler `outfit_recolor.gdshader` ile modern koyu tonlara çevriliyor (lacivert gömlek, koyu pantolon, koyu bot). |
| Universal Animation Library (Standard) | https://quaternius.itch.io/universal-animation-library | Quaternius | CC0 1.0 | `assets/animations/universal_animation_library/UAL1_Standard.glb` | GLB — aynı iskelet; animasyonlar yerinde (in-place), kod ile kök hareket yönetiliyor. |
| LowPoly Cars (Sedan, Taxi, Cop, SUV, SportsCar x2, NormalCar2) | https://quaternius.itch.io/lowpoly-cars | Quaternius | CC0 1.0 | `assets/vehicles/quaternius_cars/` | FBX — Godot 4 ufbx içe aktarıcısı. Gerçek ölçek (4.2 m sedan), tekerlekler ayrı mesh. |
| Concrete Road Barrier 02 | https://polyhaven.com/a/concrete_road_barrier_02 | Amal Kumar | CC0 1.0 | `assets/props/polyhaven/concrete_road_barrier_02/` | glTF 1k |
| Fire Hydrant | https://polyhaven.com/a/fire_hydrant | Gonçalo Felício | CC0 1.0 | `assets/props/polyhaven/fire_hydrant/` | glTF 1k |
| Metal Trash Can | https://polyhaven.com/a/metal_trash_can | GurJas Studios | CC0 1.0 | `assets/props/polyhaven/metal_trash_can/` | glTF 1k |
| Modular Street Seating | https://polyhaven.com/a/modular_street_seating | Stuart Attenborrow | CC0 1.0 | `assets/props/polyhaven/modular_street_seating/` | glTF 1k |
| Planter Box 01 | https://polyhaven.com/a/planter_box_01 | James Ray Cock | CC0 1.0 | `assets/props/polyhaven/planter_box_01/` | glTF 1k |
| Shrub 03 / Shrub 04 | https://polyhaven.com/a/shrub_03 , https://polyhaven.com/a/shrub_04 | Rico Cilliers | CC0 1.0 | `assets/props/polyhaven/shrub_0x/` | glTF 1k |
| Street Lamp 01 | https://polyhaven.com/a/street_lamp_01 | Josh Dean | CC0 1.0 | `assets/props/polyhaven/street_lamp_01/` | glTF 1k |
| Aerial Grass Rock (ufuk zemini dokusu) | https://polyhaven.com/a/aerial_grass_rock | Rob Tuytel | CC0 1.0 | `assets/textures/polyhaven/aerial_grass_rock/` | 2k JPG (diff / nor_gl / arm) |
| **Aşama 2:** Stylized Nature MegaKit (Standard) — 14 model: CommonTree_1-5, Bush_Common(+Flowers), Grass_Common_Short/Tall, Flower_3/4_Group, Plant_1, Fern_1, Rock_Medium_1 | https://quaternius.itch.io/stylized-nature-megakit | Quaternius | CC0 1.0 | `assets/vegetation/quaternius_nature/` | glTF 2.0 — ağaç başına ~3-6k üçgen, alfa-kesimli yaprak kartları. Yaprak materyalleri `VegetationLibrary` içinde ayarlanıyor. |
| **Aşama 2:** Asphalt 02 (otopark zemini) | https://polyhaven.com/a/asphalt_02 | Rob Tuytel | CC0 1.0 | `assets/textures/polyhaven/asphalt_02/` | 1k JPG (diff / nor_gl / arm), dünya-uzayı triplanar |
| **Aşama 2:** Concrete Pavers (meydan / park merkezi) | https://polyhaven.com/a/concrete_pavers | Amal Kumar | CC0 1.0 | `assets/textures/polyhaven/concrete_pavers/` | 1k JPG (diff / nor_gl / arm) |
| **Aşama 2:** Gravel Floor 02 (park yolları, ağaç çukurları) | https://polyhaven.com/a/gravel_floor_02 | Jenelle van Heerden, Dimitrios Savva | CC0 1.0 | `assets/textures/polyhaven/gravel_floor_02/` | 1k JPG (diff / nor_gl / arm) |
| **Aşama 2:** Leafy Grass (park çimi) | https://polyhaven.com/a/leafy_grass | Charlotte Baglioni | CC0 1.0 | `assets/textures/polyhaven/leafy_grass/` | 1k JPG (diff / nor_gl / arm) |

Her Poly Haven klasöründe API'den alınmış `license.json` (yazar, lisans, kaynak) bulunur.
Quaternius paketlerinin (kıyafet paketi dahil) orijinal lisans metinleri bu klasördeki `quaternius_*_LICENSE.txt` dosyalarındadır.

## Kod ile üretilen içerik (harici asset değil)
- **Motor / lastik / korna sesi:** `AudioStreamGenerator` ile prosedürel sentez (`vehicle_controller.gd`).
  Freesound API anahtarı gerektirdiği için Aşama 1'de ses dosyası indirilmedi.
- **Sahte iç mekân (interior mapping) shader'ı:** `assets/materials/shaders/fake_interior.gdshader` — orijinal.
- **Duman partikülleri, gökyüzü, sis:** Godot yerleşik ProceduralSky / GPUParticles3D.
- **Aşama 2 — koddan üretilen basit modeller** (`scripts/world/proc_pieces.gd`, PBR materyaller `MaterialLibrary`):
  trafik lambası direkleri ve sinyal kafaları (ışık döngüsü `traffic_signal_lens.gdshader`), dur çizgileri ve otopark çizgileri,
  ağaç çukuru ızgaraları, çeşme, tente, balkon, çatı su deposu, çatı teknik katı, anten direği, reklam panosu iskeleti.
  Ücretsiz şehir kitinde trafik lambası / tabela olmadığı ve uygun CC0 oyun modeli bulunamadığı için bunlar ilkel şekillerden
  (kutu, silindir) kuruldu — basit ama gerçek modeller; "placeholder" değil, ancak AAA detay seviyesinde de değil.
- **Reklam afişleri:** `CityAdverts` — UI düğümlerinden (gradyan + yazı) SubViewport ile tek seferlik render. Tüm markalar
  kurgusaldır (Solano Cola, Vista Mobil, Port Solano Bank, Nova Radyo, Koru Otel); gerçek marka kullanılmadı.
- **Türk dükkân tabelaları:** `assets/textures/signs/shop_signs_tr.png` (64 pano, 2048×2048) —
  `tools/signs/make_shop_signs.py` ile Pillow'da üretildi, orijinal. İsimler jenerik esnaf adlarıdır (meslek + yaygın
  ad/yer adı: "YILMAZ BAKKALİYE", "MERKEZ ECZANESİ"…); gerçek marka, zincir veya belirli bir işletme kullanılmadı.
  Eczane panolarındaki kırmızı "E" Türkiye'deki genel eczane işaretidir. Yazı tipleri yalnızca PNG'ye çizildi, repoya
  kopyalanmadı: Inter (SIL OFL 1.1), DejaVu Sans/Serif (Bitstream Vera lisansı), Liberation Sans/Serif (SIL OFL 1.1) —
  Debian paketleri `fonts-inter`, `fonts-dejavu-core`, `fonts-liberation2`.

## Denenip kullanılmayanlar
- **Poly Haven ağaçları (Aşama 2):** jacaranda_tree, island_tree_01/02, tree_small_02, searsia_lucida, quiver_tree_02 indirildi ve
  incelendi: ağaç başına 1–5 milyon üçgen (film/render asset'i). Şehirde yüzlerce ağaç için kullanılamaz; repoya eklenmedi.
  Yerine oyun için hazırlanmış Quaternius Stylized Nature MegaKit kullanıldı (daha stilize görünüm — bilinçli bir ödünleşim).
- **Poly Haven clean_asphalt:** indirildi, kullanılmadığı için repodan çıkarıldı.
- **Mixamo:** Adobe hesabı ile giriş gerektiriyor; otomatik indirme yapılamadı. Yerine CC0 UAL kullanıldı.
- **Freesound:** API anahtarı gerekiyor; Aşama 2'de kullanıcı anahtar sağlarsa eklenebilir.
- **Quaternius Ultimate Modular Men Pack** (CC0, modern kıyafetler: günlük, takım elbise, işçi): https://quaternius.com/packs/ultimatemodularcharacters.html
  Paket yalnızca Google Drive'dan veriliyor ve indirme "Quota exceeded" hatası verdi. Bu yüzden şimdilik fantastik kıyafet paketi yeniden renklendirilerek kullanıldı.
  Drive erişimi açıldığında modern kıyafetlere geçilecek.

## PART 2 — Silah sistemi asset'leri

| Asset | Kaynak | Yazar | Lisans | Proje yolu | Not |
|---|---|---|---|---|---|
| Ultimate Gun Pack (12 silah + susturucu) | https://opengameart.org/content/low-poly-guns-pack (itch: https://quaternius.itch.io/50-lowpoly-guns) | Quaternius | CC0 1.0 | `assets/weapons/quaternius_guns/` | FBX. Zip içinde lisans dosyası yok; lisans kaynak sayfasında CC0 olarak belirtiliyor (`quaternius_ultimate_gun_pack_LICENSE.txt`). Modeller gerçek ölçeğe getiriliyor, şarjör / sürgü / pompa / mekanizma parçaları bağlı mesh adalarına göre ayrılıp ayrı animasyonlu parça yapılıyor (`WeaponModelBuilder`). Düz renkli malzemeler PBR metal / polimer / ahşap ile değiştiriliyor (`WeaponMaterials`). |
| Blue Metal Plate (silah çeliği pürüzlülük + normal) | https://polyhaven.com/a/blue_metal_plate | Rob Tuytel | CC0 1.0 | `assets/textures/polyhaven/blue_metal_plate/` | 1k JPG, triplanar |
| Lacquered Cherry Wood (ahşap kundak) | https://polyhaven.com/a/lacquered_cherry_wood | Jenelle van Heerden, Rico Cilliers | CC0 1.0 | `assets/textures/polyhaven/lacquered_cherry_wood/` | 1k JPG, triplanar + clearcoat |
| The Free Firearm Sound Library (11 yakın + 5 uzak atış sesi) | https://opengameart.org/content/the-free-firearm-sound-library | Prepared SFX Library | CC0 1.0 | `assets/audio/weapons/shot_*.ogg`, `dist_*.ogg` | 96 kHz saha kayıtları; işleme ayrıntıları `assets/audio/weapons/SOURCES.md` |
| Gun Reload Sounds (şarjör, kurma, pompa) | https://opengameart.org/content/gun-reload-sounds | OpenGameArt yükleyicisi | CC0 1.0 | `assets/audio/weapons/mag_*.ogg`, `charging_handle.ogg`, `shotgun_pump.ogg` … | Kesilip normalize edildi (`SOURCES.md`) |

Koddan üretilenler (harici asset değil): susturuculu tabanca sesi (kayıttan türetildi), kovan / mermi
vızıltısı / isabet sesleri (numpy sentezi, CC0 olarak projeye bağışlandı), namlu alevi, duman, iz mermisi,
kovan modelleri, mermi deliği decal'ları (`WeaponFX`, prosedürel), şarjör olarak ayrı ada içermeyen
tabancaların kutu şarjörü, tüm silah animasyonları (kod ile yazılmış klipler + IK, `WeaponAnimLibrary`).

### PART 2 — Denenip kullanılmayanlar
- **UAL2 (Universal Animation Library 2):** indirildi; silah animasyonu içermiyor, repodan çıkarıldı.
  UAL1'deki `Pistol_*` klipleri tek elli ve tek kategoriye özgü olduğu için kullanılmadı; bunun yerine
  her kategori için kodla yazılmış klipler + iki kemikli IK + parmak pozları kullanıldı.
- **KayKit Character Animations:** chibi oranlı iskelet, bizim karakterle uyumsuz.
- **OGA "gunshot-sounds":** sayfada CC0 yazıyor ama paketin içindeki lisans CC-BY 3.0 — çelişkili olduğu için kullanılmadı.
- **Mixamo:** Adobe girişi gerektiriyor, otomatik indirilemedi. **Sketchfab:** indirme için hesap/API anahtarı gerekiyor.
- **Freesound:** API anahtarı gerekiyor; yerine CC0 OpenGameArt kütüphaneleri kullanıldı.
- **Kenney:** incelenen CC0 paketlerinde gerçekçi ateşli silah modeli bulunamadı (silah içerenler stilize/bilim-kurgu).

## PART 4 — Blender ile tasarlanan araçlar

| İçerik | Kaynak | Lisans | Proje yolu | Not |
|---|---|---|---|---|
| Solano Aurora GT, Terra EV, Vento R modelleri | Bu projede Python ile koddan üretildi (`tools/blender/cars/`) | Projenin kendi içeriği | `assets/vehicles/solano/*.glb` | Harici model, doku veya logo yok; yalnız düz PBR malzemeler. Gerçek marka adı, logo veya gövde tasarımı kopyalanmadı. Kullanıcının verdiği referans görseller yalnız detay seviyesine örnek olarak kullanıldı, projeye eklenmedi. |
| Stüdyo render'larının ortam ışığı (`city.exr`) | Blender ile birlikte gelir: `datafiles/studiolights/world/` (Poly Haven) | CC0 1.0 (aynı klasördeki `license.txt`) | — | Yalnız `documentation/screenshots/cars/render_*` görsellerinde kullanıldı; oyuna ve repoya eklenmedi. |

Kullanılan araçlar: Blender 5.3 (GPL; yalnız araç olarak kullanıldı, çıktılar projeye aittir) ve kurulu Blender
skill'leri (`blender-asset-qa` QA betiği, `blender-export-pipelines` GLB dışa aktarımı).

## Kadın oyuncu karakteri (Blender)

| İçerik | Kaynak | Lisans | Proje yolu | Not |
|---|---|---|---|---|
| Solano kadın oyuncu karakteri (ceket, tişört, kot, spor ayakkabı, saç, aksesuarlar) | Bu projede Python ile koddan üretildi (`tools/blender/character/build_female.py`) | Projenin kendi içeriği | `assets/characters/solano_female/solano_female.glb` | Çıplak taban gövde, yüz, gözler ve kaşlar Quaternius **Universal Base Characters** paketindeki `Superhero_Female_FullBody` modelinden (CC0 1.0, yukarıdaki satır). Kıyafetler, saç ve aksesuarlar bu gövdenin üzerine Blender'da kodla modellendi. GLB bu CC0 dokuları içinde taşır. |
| Kot, deri ve saç dokuları | Bu projede numpy ile üretildi (FFT gürültüsü) | Projenin kendi içeriği | `assets/characters/solano_female/textures/` | Kaynak PNG'ler; GLB'nin içine paketlenir. |

## İstanbul haritası — OpenStreetMap verisi (ODbL)

| Veri | Kaynak | Lisans | Proje yolu |
|---|---|---|---|
| Beyoğlu–Galata–Karaköy harita verisi (binalar, yollar, kıyı çizgisi, parklar, ağaç sıraları, yer adları). Kutu: 41.0205–41.0385 K, 28.968–28.990 D. Overpass API ile indirildi (maps.mail.ru aynası). | https://www.openstreetmap.org/ | **ODbL 1.0** — © OpenStreetMap contributors | Ham veri: `data/osm/beyoglu_overpass.json`; dönüştürülmüş bölge paketi: `data/regions/istanbul_beyoglu.json` |
| Eminönü–Sultanahmet harita verisi (Galata Köprüsü'nün güney yarısı, Yeni Cami, Ayasofya, Sultanahmet Camii ve OSM Simple 3D Buildings parçaları: kubbeler, minareler, yarım kubbeler). Kutu: 41.0025–41.0205 K, 28.968–28.990 D. | https://www.openstreetmap.org/ | **ODbL 1.0** — © OpenStreetMap contributors | Ham veri: `data/osm/sultanahmet_overpass.json`; bölge paketi: `data/regions/istanbul_sultanahmet.json` |
| Boğaz kıyısı harita verisi, dört karo: Kabataş (41.0205–41.0385 K, 28.990–29.012 D), Beşiktaş (41.0385–41.0565 K, 28.990–29.012 D), Ortaköy (41.0385–41.0565 K, 29.012–29.034 D), Beylerbeyi (41.0385–41.0565 K, 29.034–29.056 D). Overpass aynaları çalışmadığı için resmî OSM API 0.6 `map` çağrısıyla, her karo 4×4 alt kutuda indirilip birleştirildi (2026-12-10). | https://www.openstreetmap.org/ | **ODbL 1.0** — © OpenStreetMap contributors | Ham veri: `data/osm/{kabatas,besiktas,ortakoy,beylerbeyi}_overpass.json`; bölge paketleri: `data/regions/istanbul_{kabatas,besiktas,ortakoy,beylerbeyi}.json` |
| 15 Temmuz Şehitler Köprüsü geometrisi: köprü dış hattı (way 403255158, `man_made=bridge`, `bridge:structure=suspension`) ve kule taban izleri. Köprü modeli bu ölçülerden prosedürel üretilir (kule yüksekliği, kablo sehimi, askılar kural tabanlıdır). | https://www.openstreetmap.org/way/403255158 | **ODbL 1.0** — © OpenStreetMap contributors | `data/osm/bosphorus_bridge.json` → `scripts/world/builders/bosphorus_bridge.gd` |
| Oyun içi harita karoları ve GPS yol ağı (ESC menüsü). Yukarıdaki bölge paketlerinden ve ham OSM verisinden `tools/map/build_map.py` ile üretildi: 1 px = 1 m karolar (deniz, kara, park, kaldırım, yol, bina), ilgi noktaları (`amenity=police/hospital/fuel`, katlı/yeraltı otopark, market/AVM, `ferry_terminal`, adı olan turistik/tarihî yerler) ve araç yollarından çıkarılmış rota grafiği. İkonlar kodla çizilir, dış görsel yok. | https://www.openstreetmap.org/ | **ODbL 1.0** — © OpenStreetMap contributors (türetilmiş veri) | `assets/textures/map/*.png`, `data/istanbul/map.json` |

## İstanbul arazisi — Copernicus DEM GLO-30

| Veri | Kaynak | Lisans | Proje yolu |
|---|---|---|---|
| 30 m sayısal yükseklik modeli, pafta N41 E028 (`Copernicus_DSM_COG_10_N41_00_E028_00_DEM.tif`) | https://copernicus-dem-30m.s3.amazonaws.com/ (AWS Open Data, ESA) | Copernicus DEM lisansı — ücretsiz, ticari kullanım dahil; atıf zorunlu | Ham GeoTIFF repoda **yok** (20 MB; yukarıdaki adresten indirilir). Dönüştürücü 10 m'lik bir yükseklik ızgarası üretip bölge JSON'una (`terrain`) yazar. |
| 30 m sayısal yükseklik modeli, pafta N41 E029 (`Copernicus_DSM_COG_10_N41_00_E029_00_DEM.tif`) — Boğaz karoları 29.0° D'nin doğusuna taşar; dönüştürücü iki paftayı batıdan doğuya birleştirir | https://copernicus-dem-30m.s3.amazonaws.com/ (AWS Open Data, ESA) | Copernicus DEM lisansı — ücretsiz, ticari kullanım dahil; atıf zorunlu | Ham GeoTIFF repoda **yok** (9,5 MB). |

**Atıf:** "Copernicus DEM © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under
COPERNICUS by the European Union and ESA; all rights reserved." DEM bir yüzey modelidir (binalar dahil), bu yüzden
dönüştürücü düşük yüzdelik filtre + Gauss yumuşatması ile zemini tahmin eder; sonuç gerçek eğimleri (Galata ≈48 m,
Taksim ≈79 m, Karaköy ≈3 m) verir ama sokak ölçeğinde birebir değildir.

**Atıf zorunludur:** "© OpenStreetMap contributors" — https://www.openstreetmap.org/copyright.
Veri Open Database License (ODbL) 1.0 altındadır; türetilmiş veri tabanı (`istanbul_beyoglu.json`) da ODbL ile
paylaşılır. Oyunda üretilen görüntü (render) "Produced Work" sayılır ve yalnızca atıf gerektirir.

Dönüştürücü: `tools/osm/osm_to_region.py` (Python, shapely + mapbox_earcut). Haritadaki 3B geometri
(bina hacimleri, cephe deseni, kubbeler, minareler) bu veriden kod ile üretilir; harici 3B model kullanılmaz.
- Bina yüksekliği OSM `height` / `building:levels` etiketlerinden; etiket yoksa tohumlu 4–7 kat (Beyoğlu'nun tipik
  19. yy apartmanları) varsayılır — bu tahmindir, gerçek ölçüm değildir.
- Arazi Copernicus DEM'den gelir (aşağıdaki bölüm); bina tabanı taban alanının en alçak köşesine oturur.
- Cumba, balkon, kiremitli kırma çatı ve çatı su depoları gerçek veri değildir: sokağa bakan cephelere ve uygun
  taban alanlarına tohumlu kurallarla eklenir (`osm_region.gd`, `roof_tiles.gdshader`, `balcony_railing.gdshader`).
- Cephe: `assets/materials/shaders/osm_facade.gdshader` (orijinal, prosedürel).

## Ezan kaydı (ambiyans)

| Dosya | Kaynak | Yazar | Lisans |
|---|---|---|---|
| `assets/audio/ambient/ezan_cc0.ogg` | Wikimedia Commons — "File:Beautiful adhan.ogg" (https://commons.wikimedia.org/wiki/File:Beautiful_adhan.ogg) | Adam-synagda | CC0 1.0 (kamu malı) |

Değişiklik: mono'ya indirildi, Ogg Vorbis q4 olarak yeniden kodlandı (ffmpeg). Orijinal SHA-256:
`35fe06b08fe80505c550c33fed8a783fa9901ddc81ac884958b4be048f5b2a79`.
