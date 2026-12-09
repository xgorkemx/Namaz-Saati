# Geliştirme günlüğü — PART 4: Blender ile yeni araçlar (2026-12-09)

## İstenen
Üç referans görsel geldi: kırmızı bir coupe, bir elektrikli SUV ve bir süper otomobil. İstek: "Blender kullanarak
arabaları yeniden tasarla, farklı farklı arabalar olsun, cam vs. her detayı ekle, görseldekiler gibi canlı araba."

## Yaklaşım
- Referanslar yalnızca **detay seviyesi** için ölçü olarak kullanıldı. Gerçek bir markanın adı, logosu, amblemi veya
  gövde tasarımı kopyalanmadı. Üç araç da kurgusal **Solano** markasının özgün tasarımı.
- Hazır model indirilmedi. Araçlar Blender 5.3'te Python ile, kodla üretildi (`tools/blender/cars/`). Böylece her
  parça ve her ölçü değiştirilebilir. Aynı komut aynı modeli yeniden üretir.
- Kurulu skill'ler kullanıldı:
  - `blender-asset-qa`: geometri kontrolü
  - `blender-export-pipelines`: Godot için GLB dışa aktarımı
  - `godot-gamedev`: araç kurulumu

## Araçlar

| | Solano Aurora GT | Solano Terra EV | Solano Vento R |
|---|---|---|---|
| Tip | Önden motorlu 2 kapı coupe | Elektrikli SUV, 4 kapı | Ortadan motorlu süper otomobil |
| Boy / dingil mesafesi | 4.62 m / 2.70 m | 4.90 m / 2.96 m | 4.45 m / 2.65 m |
| Boya | Kırmızı, vernikli | Petrol yeşili metalik, siyah "yüzen" tavan | Gümüş metalik |
| Jant | 5 çift kol, 20" | Türbin tipi, 21" | Y tipi 5 kol, 20" |
| Fren kaliperi | Sarı | Mavi | Kırmızı |
| İç döşeme vurgu rengi | Taba | Açık bej | Kırmızı |
| Çekiş / ağırlık | Arkadan itiş, 1620 kg | Dört çeker, 2250 kg | Dört çeker, 1520 kg |
| Üçgen sayısı | 112.964 | 128.099 | 132.079 |

Aracı belirleyen detaylar:
- **Aurora GT:**
  - Uzun motor kaputu
  - Yan çamurlukta hava çıkışı (solungaç)
  - Dörtlü egzoz ve karbon difüzör
  - Ince LED far; iki stop arasında ışık bandı
- **Terra EV:**
  - Gerçek kabartmalı ön ızgara: krom çerçeve ve dik krom çıtalar
  - Ortası kabarık motor kaputu, dik ve yüksek burun
  - Köşe farlarda iki projektör ve "]" biçimli gündüz farı
  - Tampon köşelerinde dikey krom bıçaklı hava girişleri ve LED sis farları
  - Arkada tam genişlik ışık bandı
  - Krom kemer çizgisi ve cam çerçevesi
  - Tavan rayları ve tavan spoyleri
  - Siyah çamurluk ve marşpiyel kaplamaları
  - Krom kapı kolları ve şarj kapağı
  - Önde ve arkada alüminyum koruma plakaları
- **Vento R:**
  - Kapıdan arkaya uzanan büyük yan hava girişi
  - Cam motor kapağı altında görünen motor: blok, emme manifoldu, emme boruları
  - Motor kapağında 10 panjur, arkada ızgaralı motor havalandırması
  - Oval çift egzoz
  - Ayaklı büyük arka kanat
  - Yan etek ve difüzör

## Her araçta olan detaylar
- **Camlar:**
  - Ön, arka ve yan camlar ayrı cam malzemesi; içerisi görünüyor.
  - Cam kenarlarında siyah serigrafi bandı var.
  - Cam çerçeveleri ve kemer çıtası var.
- **Işıklar:**
  - Far gövdesi, içinde ayrı ışık elemanları ve üstünde şeffaf far camı.
  - Stop lambaları ayrı kırmızı lens altında.
  - Sinyaller.
  - Oyunda farlar E ile açılınca far ve stop elemanları parlıyor.
- **Gövde:**
  - Kapı aralıkları, kapı kolları ve yan aynalar (ayna yüzeyi ayrı malzeme).
  - Izgara ve hava girişleri; içleri ızgaralı ve derin.
  - Plaka yuvası, içi boş egzoz çıkışları ve alt gövde.
  - Çamurluk içi (davlumbaz) kesik ve koyu renkli.
- **Tekerlek:**
  - Lastik diş olukları ve yanak.
  - Jant kolları, göbek, bijonlar ve göbek kapağı.
  - Delikli fren diski ve fren kaliperi.
- **İç mekân:**
  - Gösterge paneli, orta ekran ve gösterge ekranı.
  - Havalandırma ızgaraları.
  - Orta konsol ve vites kolu.
  - Üç kollu direksiyon.
  - Koltuklar (minder, sırt, baş dayanağı) ve arka koltuk (coupe ve SUV).

## Üretim hattı (Blender 5.3)
1. **Gövde:** Araç boyunca sıralanmış kesitler birleştirilir (loft) ve subdivision ile yumuşatılır. Malzemeler
   bölgeye göre otomatik atanır: boya, cam, çerçeve, tavan.
2. **Detaylar:** Işıklar, ızgaralar, kapı aralıkları, kollar ve plaka 2B çizim olarak tanımlanır, sonra gövde
   yüzeyine izdüşürülür (BVH ışın izdüşümü + kısıtlı Delaunay üçgenleme). Üst üste binen parçalar katmanlara ayrılır
   (1.8 mm aralık), böylece titreşim (z-fighting) olmaz.
3. **Çamurluk içi:** EXACT boolean ile tekerlek boşlukları kesilir.
4. **İç mekân:** Kabin için iç kabuk eklenir, iç mekân parçaları yerleştirilir.
5. **Tekerlekler:** Lastik, jant, disk ve kaliper ayrı nesne olarak üretilir. Adlar Godot ile sözleşmedir:
   `Wheel_FL/FR/RL/RR`, `Caliper_FL/…`, `Body`, `Root`.
6. **Son işlemler:** Aynı malzemeler birleştirilir, UV açılır (kutu izdüşümü), QA çalışır, Godot için GLB
   dışa aktarılır. Dosyalar `assets/vehicles/solano/*.glb`, her biri 3.3–4.0 MB ve 26–27 malzeme içerir.

Komutlar:
```bash
cd tools/blender/cars
# Model + .blend + stüdyo render:
blender -b --factory-startup --python-exit-code 1 -P build_car.py -- --car aurora_gt \
    --blend /tmp/aurora_gt.blend --render /tmp/aurora_gt --views front3q rear3q side top3q wheel \
    --res 1600 900 --samples 64
# Doğrudan GLB (yerleşik glTF dışa aktarımı):
blender -b --factory-startup --python-exit-code 1 -P build_car.py -- --car aurora_gt --out /tmp/aurora_gt.glb
```

Oyundaki GLB'ler `.blend` dosyasından `blender-export-pipelines` skill'inin `export_asset.py --preset godot`
betiğiyle dışa aktarıldı. Skill'ler yerelde `.claude/skills/` altında kurulu ve repoda değil. Skill olmadan
`build_car.py --out` kullanılabilir; temel glTF ayarları aynı: GLB, Y yukarı, `extras` açık.

## QA (`blender-asset-qa`, oyun profili)

| Kontrol | Aurora GT | Terra EV | Vento R |
|---|---|---|---|
| Zemin (en alt nokta) | 0.0 m | 0.0 m | 0.0 m |
| Havada kalan parça | 0 | 0 | 0 |
| Ters normal / içi dışa dönük kapalı parça | 0 | 0 | 0 |
| Titreşim yapabilecek çakışık üçgen çifti | 19 | 34 | 8 |

**Kabul edilen bulgular (bilinen kusurlar):**
- **Çakışık üçgen çiftleri:** Çoğu çamurluk içi boolean kesiğinin taban hizasındaki dikişinde, aracın altında
  kalıyor ve oyunda görünmüyor. Kalanlar far çevresindeki birkaç milimetrelik kenar örtüşmeleri.
- **"UV örtüşmesi" uyarısı:** Kutu izdüşümü UV. Araçlarda doku (texture) yok, yalnız düz PBR malzeme var.
  Doku pişirilmeyeceği için sorun değil.
- **N-gon ve çift köşe uyarıları:** Godot içe aktarırken üçgenliyor, sonucu etkilemiyor.

Geliştirme sırasında QA'nın bulduğu ve düzeltilen hatalar:
- Sıfır uzunluklu kenarlar
- Kendi üstüne katlanan yamalar
- Gövdeye gömülü ya da gövdeden 2 mm'den fazla ayrık kalan parçalar
- Ters normaller
- Tekerlek kesiğinin çamurluğu kesmesi
- Birbirini kesen çizgiler

## Godot entegrasyonu
- **`VehicleSpec` yeni alanları:**
  - `rear_left_wheel`, `rear_right_wheel`: dört ayrı tekerlek
  - `caliper_prefix`
  - `detailed_materials`
  - `paint`
  - Koltuk ve kapı ofsetleri
  - Far yüksekliği ve aralığı
  - Araca özel kaput kamerası
  - Eski sedan aynen çalışıyor: tek arka aks mesh'i ve eski malzemeler.
- **Tekerlek ve kaliper:** Her tekerlek kendi `VehicleWheel3D`'sinde dönüyor. Kaliperler tekerlekle dönmüyor ama
  süspansiyonla iniyor-kalkıyor ve direksiyonla dönüyor.
- **Malzemeler (`_setup_detailed_materials`):**
  - Boya: clear coat (vernik).
  - Cam: yarı saydam koyu renk; içerisi görünüyor.
  - Far camı şeffaf, stop camı yarı saydam kırmızı.
  - Far ve stop elemanları farlara bağlı parlıyor.
  - Krom ve ayna yüzeyleri ayna gibi.
  - Jantlar: sokakta yansıma probu olmadığı için tam metalik jant siyah görünüyordu. Rengin bir kısmı dağınık ışık
    olarak bırakıldı.
- **Kaput kamerası:** C ile geçilen kaput görünümü her aracın kendi yüksekliğinde.
- **Park yerleri:** Başlangıç noktasının hemen yanında, caddenin doğu kaldırımı boyunca: Aurora GT, Terra EV,
  Vento R. Sedan eski yerinde. İlk denemede yeni araçlar sedanın önüne konmuştu. Duman testinde sedan onlara
  çarptı ve 3 kontrol başarısız oldu. Araçlar karşı kaldırıma taşındı.

## Sürüş testleri
`godot --headless --path . res://scenes/tests/vehicle_handling_test.tscn -- --vehicle=res://data/vehicles/<araç>.tres`

| Araç | Sürüş yüksekliği hatası | 0–100 km/s | 12 sn sonra hız | Durma süresi / mesafesi | Geri vites |
|---|---|---|---|---|---|
| Aurora GT | 0.004 m | 5.20 sn | 160 km/s | 4.77 sn / 103.7 m | 34 km/s |
| Terra EV | −0.002 m | 5.48 sn | 165 km/s | 5.65 sn / 126.7 m | 34 km/s |
| Vento R | 0.001 m | 3.92 sn | 198 km/s | 4.26 sn / 114.4 m | 34 km/s |

## Regresyon testleri
| Test | Sonuç |
|---|---|
| Oynanış duman testi (`--autotest`) | 38/38 PASS |
| Silah sistemi testi (`--weapontest`) | 17/17 PASS |
| NPC hasar testi | 47/47 PASS |
| Şehir QA | 0 hata |

Yeni ekran görüntüsü aracı `--carshots=DIR` oyunun kendisini açıyor. Her aracın önden ve arkadan çapraz, jant ve
kabin görüntüsünü, akşam far görüntüsünü ve Aurora GT ile sürüş görüntülerini (takip ve kaput kamerası) alıyor:
`godot --path . -- --carshots=/tmp/cars --no-mouse-capture --no-npcs`

## Güncelleme: Terra EV'nin önü yeniden tasarlandı
Kullanıcı geri bildirimi: SUV'nin önü düz duruyordu. Gönderilen fotoğraftaki SUV gibi derinlikli bir ön yüz istendi.
Fotoğraftaki aracın logosu ve ışık imzası kopyalanmadı. Yalnız genel oranlar örnek alındı: dik ön yüz, büyük ızgara,
ince farlar, şekilli tampon.
- **Gövde:** burun yükseltildi ve dikleştirildi; ön köşeler genişletildi. Kaputun ortasına kabarık bir panel eklendi
  (`hood_dome` eğrisi): kenarlarında iki keskin kırım çizgisi var.
- **Izgara gerçek 3B parça:** koyu taban, 2.4 cm yükseklikte krom çerçeve, 2 cm öne çıkan 18 dik krom çıta. Önceki
  ayrıntılar yüzeye yapışık ince katmanlardı; bunlar yandan bakınca da derinlik veriyor. Yeni yardımcılar:
  `car_lib.blade_along`, `designs.grille_3d`, `designs.blade_on_surface`.
- **Farlar:** köşelerde, iki projektör mercekli (krom halka + ışık). Gündüz farı iki ince bıçağın dış uçta
  birleşmesiyle "]" biçiminde.
- **Tampon:** köşelerde yatay ızgaralı dikey hava girişleri, LED sis farları ve dikey krom bıçaklar. Altta ızgaralı
  geniş hava girişi ve krom alt çıta. Plaka aşağı alındı. Eski tam genişlik ön ışık bandı kaldırıldı.
- **QA:** havada kalan parça 0. Çakışık üçgen çifti 34'ten 24'e indi: çoğu çamurluk içi dikişi, 3'ü far halkası
  kenarı, 3'ü stop kenarı. Gizli arka arkaya yüz çifti 18'den 2'ye indi.
- Sürüş testi değişmedi: sürüş yüksekliği −0.002 m.

## Ekran görüntüleri
`documentation/screenshots/cars/`:
- `render_*`: Blender Cycles stüdyo render'ları
- `oyun_*`: Godot oyun içi görüntüler

## Lisans
- Araçların modelleri, malzemeleri ve üretim kodu bu projede yazıldı; harici model kullanılmadı.
- Stüdyo render'larındaki ortam ışığı Blender ile birlikte gelen `city.exr` HDRI'ıdır. Bu Poly Haven kaynaklı ve
  CC0'dır (Blender'ın `datafiles/studiolights/world/license.txt` dosyası). Yalnızca render'larda kullanıldı;
  oyuna eklenmedi.

## Bilinen sınırlamalar
- Kapılar, kaput ve bagaj açılmıyor. Çarpışmada gövde bükülmüyor; mevcut hasar sistemi duman ve motor arızası
  olarak çalışıyor.
- Doku yok: plakalar düz, logo ve yazı yok. Bu bilinçli bir tercih, çünkü gerçek marka kullanılmıyor.
- Godot görüntüsü Cycles render'ından daha sade. Gerçek zamanlı yansıma ve şeffaflık sınırlı, sokakta yansıma
  probu yok.
- Gösterge paneli ve koltuklar basit formlar. Gösterge ekranlarında içerik yok, yalnız parlayan yüzey var.
