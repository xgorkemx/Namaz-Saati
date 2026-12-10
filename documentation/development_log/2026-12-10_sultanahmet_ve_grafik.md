# 2026-12-10 — Yokuşlar, bina detayları, Eminönü–Sultanahmet ve grafik kalitesi

## İstek
1. Gerçek yükseklik ile yokuşlar, 2. cumba/balkon/kiremit çatılar, 3. haritayı Sultanahmet'e genişletme;
ardından "grafik, yansımalar, binaların görünümü, gölgelendirmeler en üst düzeye".

## Yapılanlar
- **Arazi:** Copernicus GLO-30 DEM (30 m, yüzey modeli) → düşük yüzdelik + Gauss filtresi ile zemin tahmini → 10 m
  ızgara. Zemin, kaldırım, rıhtım, bina tabanları, ağaç/lamba/spawn'lar araziye oturur.
- **Bina detayları:** OBB'ye uyan taban alanlarında kiremitli kırma çatı (`roof_tiles.gdshader`), sokağa bakan
  cephelerde cumba ve demir korkuluklu balkon (`balcony_railing.gdshader`), çatı su depoları. Kurallı/tohumlu — veri değil.
- **Eminönü–Sultanahmet** (`istanbul_sultanahmet`): aynı koordinat merkezi, Beyoğlu ile z = 995,17'de birleşir.
  Galata Köprüsü iki bölgeye bölünmüş tabliye olarak yalnız su üstünde kurulur. OSM S3DB parçaları (Ayasofya,
  Sultanahmet Camii, Yeni Cami kubbe/minareleri) çizilir. Dönüştürücü artık `building:part` ilişkilerini de okur ve
  boşlukları kapatır: altında parça olmayan kubbe en yakın alt parçanın tepesine iner, gövdesi haritalanmamış türbe
  kubbeleri yerden duvarla yükselir, yerde başlayan küçük alemler kubbenin üstüne taşınır. İlk denemede Sultanahmet
  Camii'nin ana kubbesi havada asılı bir disk ("UFO") gibi görünüyordu — bu düzeltmeyle giderildi.
- **Anıtsal cephe (kind 6):** S3DB parçaları apartman pencere ızgarası yerine kesme taş + seyrek yuvarlak kemerli pencere.
- **Grafik:**
  - `osm_facade.gdshader`: türev tabanlı teğet çerçeve (mesh'e teğet eklemeden), kabartma normali (sıva gürültüsü,
    taş derzleri, korniş, kat silmesi, pencere söveleri), 18 cm içeride cam + paralaks pervaz, pencere arkasında
    interior-mapping oda (Quaternius CC0 oda görselleri, mesafeye göre mip), Fresnel ile oda/yansıma karışımı,
    gece odaların bir kısmı yanar; dükkân vitrinlerinde de oda.
  - `roof_tiles.gdshader`: kiremit yuvarlak profili ve sıra basamağı normal olarak.
  - `sea_water.gdshader`: üç katmanlı kayan dalga normali, mesafeyle artan pürüzlülük, dalga yamacında saçılma rengi.
  - `GameSettings`: 5. seviye **Maksimum** (varsayılan): TAA + 4× MSAA, 16× anizotropi, Ultra SSAO/SSIL,
    SSR 128 adım, 500 m gölge, 16K atlas, PCSS (güneş açısal çapı 0,55°), bicubic glow, uzak DOF.
  - `EnvironmentController`: 512 gökyüzü radyansı, hacimsel sis ileri saçılımı (0,25), geniş bloom seviyeleri,
    biraz daha kontrast/doygunluk.

## Ölçümler / testler
- Bölge kurulum süresi: Beyoğlu ≈3,1 sn, Sultanahmet ≈4,2 sn (headless).
- Karşılaştırmalı ekran görüntüleri (llvmpipe, 30–60 kare bekleme):
  - SDFGI açıkken dar sokak ortalama parlaklığı 108 → 48'e düştü (sokaklar simsiyah, sekme ışığı neredeyse yok);
    SDFGI enerjisini artırmak düzeltmedi → varsayılan kapalı, `--sdfgi` ile açılabilir.
  - Otomatik pozlama açık manzarada doygunluğu 55 → 45'e düşürdü (soluk) → varsayılan kapalı, `--auto-exposure`.
  - Hacimsel sis ileri saçılımı 0,55 güneşe bakarken sahneyi sütlü yaptı → 0,25 ve yoğunluk 0,0022.
- Gece pencerelerindeki "kumlanma" eski bir hataydı: bina tohumu UV2'den enterpolasyonla geliyor, birkaç ulp
  oynuyor ve hash'ler (oda ışığı, perde, panjur, tabela rengi) piksel piksel değişiyordu. Tohum 1/1024'e
  yuvarlanınca pencereler ve tabela bantları temizlendi.
- Duman testi: yokuş arazide iki kontrol mutlak yükseklik bekliyordu (araç yere oturma, kaldırıma çıkma); artık
  zemine göre ölçülüyor.

## Bilinen sınırlar
- Bu kapsayıcıda GPU yok (llvmpipe, 1 FPS); gerçek kartta Maksimum'un FPS'i ölçülmedi. Yavaşsa F8 ile Ultra/Yüksek.
- DEM yüzey modelinden türetilmiş zemin sokak ölçeğinde birebir değil.
- Gece sokak zemini hâlâ karanlık: ışık havuzu kameraya en yakın 36 lambayı yakıyor.
- Uzaktan bakınca oda görseli ortalama bir tona karıştırılır; yakından (≈12 m altı) odanın kendisi görünür.
- SDFGI ve otomatik pozlama testte kötü sonuç verdiği için kapalı (yukarıda).

## Ekran görüntüleri (Maksimum, llvmpipe)
`documentation/screenshots/istanbul/10_…17_…png`: sokak + vitrin odaları, Galata/cumba camı, Karaköy denizi,
Beyoğlu havadan, gece İstiklal (yanan odalar), Ayasofya, Sultanahmet Camii, Galata Köprüsü.

## Türk dükkân tabelaları

- `tools/signs/make_shop_signs.py` 64 panoluk bir atlas üretir (4×16, her pano 512×128): bakkal, eczane (kırmızı "E"),
  döner, kuyumcu/sarraf (siyah-altın), manav, kasap, fırın, berber, kırtasiye, büfe, esnaf lokantası, nalbur…
  Renkler İstanbul esnaf tabelalarından esinli: kırmızı-beyaz, lacivert, yeşil, sarı-kırmızı, bordo, krem. Alüminyum
  çerçeve, ışıklı kutu degradesi ve alt kenarda kir. İsimler jenerik; gerçek marka yok.
- `osm_facade.gdshader`: dükkân bandı (2,95–3,6 m) her bölmede tohumdan bir pano seçer. Cephe `u` yönü taban
  poligonunun sarım yönüne göre soldan sağa ya da sağdan sola gidebildiği için yazı ayna görünüyordu; ekran-uzayı
  teğet çerçevesinden (`dot(T, cross(-N, B))`) yön bulunup panoya çevrilir. Mip seçimi `textureGrad` ile sürekli
  cephe koordinatlarından yapılır (bölme sınırındaki `fract` sıçraması bulanıklaştırmasın diye).
- Pano doku içe aktarımı: VRAM sıkıştırma (BPTC, yüksek kalite) + mipmap.
- Görüntüler: `screenshots/istanbul/18_turk_tabelalar_gunduz.png`, `19_turk_tabelalar_gece.png`.

## Binaların kutu görünümünü kırmak

Hepsi `osm_region.gd` içinde gerçek geometri (shader hilesi değil), tohumlu kurallarla:
- **Saçak kornişi** (her apartman/ticari bina, gövde > 6 m): taban poligonu gönyeli olarak dışa ötelenir
  (`_outline`); alt silme + 0,42 m çıkıntılı korona (alt yüz, ön yüz, duvara eğimli üst). Kırma çatılarda 0,26 m.
- **Dükkân saçağı:** dükkânlı binalarda tabelanın hemen üstünde 0,62 m beton saçak; diğerlerinde kat silmesi.
  Yokuşta alçak ucu bile toprağa gömülen kenarlar atlanır.
- **Köşe plastırları:** sokak cephelerinin iki ucunda (apartmanların ≈%45'i).
- **Çekme çatı katı:** düz çatıların ≈%35'inde (alan > 120 m², gövde > 11 m) 2 m içeri çekilmiş, cephe
  shader'lı bir kat; üstü kat ızgarasına hizalanır, böylece shader bir sıra pencere çizer. Çarpışması var.
- **Çatı kalabalığı:** çanak antenler (hepsi aynı yöne, güney-güneydoğu, ~40° yukarı), güneş enerjili su
  ısıtıcıları (güneye bakan panel + depo), bacalar, TV antenleri; kırma çatılarda mahyaya yakın bacalar.
- Beyoğlu: 5391 korniş, 512 çatı katı, 5944 çatı eşyası, 11 440 plastır. Görünür üçgen ≈550 bin → ≈1 milyon
  (gölgeler dahil); masaüstü GPU için sorun değil, düşük kalitede ileride LOD gerekebilir.

## Çamaşır ipleri ve Türk bayrakları

- **Karşılıklı ipler:** sokağa bakan cepheler bir ızgaraya konur; her cephe için karşısında 3,5–12 m uzakta,
  ters yönlü bir cephe aranır (başka bina, yanal kayma cephe yarısından küçük). Bulunursa 1–3 kat arası
  sarkık (parabol) ip gerilir. Beyoğlu: 3598 ip, 14 588 parça.
- **Pencere önü ipleri:** cepheden 0,5 m dışarıda iki demir kol arasında.
- **Çamaşırlar:** gömlek (kollu siluet), pantolon (iki paça), çarşaf, çizgili havlu, havlu, çorap; 12 renk.
  `cloth_line.gdshader`: ip etrafında rüzgârla sallanma, ince kumaş için arka ışık (güneş içinden geçer),
  çift yüzlü, gölge düşürür.
- **Türk bayrağı:** 2893 sayılı Türk Bayrağı Kanunu ölçüleri shader'da hesaplanır (G = en): boy 1,5 G,
  beyaz kol şeridi G/30, dış hilal dairesi Ø 0,5 G (merkezi şeritten 0,5 G), iç daire Ø 0,4 G ve 1/16 G
  kaydırılmış, yıldız dairesi Ø 0,25 G; iç dairenin yakın kenarı ile yıldız dairesinin yakın kenarı arası 1/3 G
  (yıldız merkezi 0,8208 G), bir köşesi göndere bakar. Kırmızı #E30A17. Kaynak: Wikipedia "Flag of Turkey"
  yapım tablosu; yıldız konumu oradaki 279/800 G ve 0,0154 G değerleriyle doğrulandı.
- **Balkon bayrakları** (776): pencereden 35° yukarı eğik gönder, altın tepelik; bayrak 8 şerit, dalgalanır.
- **Cephe bayrakları** (146): saçağın altından cepheye sarkıtılmış 2×3 veya 3×4,5 m bayrak; gönder tarafı
  izleyicinin solunda (cephe yönüne göre çevrilir).
- `city_preview.gd`: `--only=laundry` (fiziğe ışın atarak sokaktan açık görüşlü bir ip bulur) ve `--only=flag`.

## Gece sokak aydınlatması

- `CityLightPool`: gerçek zamanlı ışık sayısı kaliteye bağlı (16/32/48/64/72; önce sabit 36), yarıçap 170 m,
  mesafeyle sönme. En yakın sokak lambaları gölge düşürür (Yüksek 2, Ultra 4, Maksimum 6). Lamba enerjisi ve
  menzili artırıldı (önceden sokak zemini neredeyse hiç aydınlanmıyordu).
- `NightLightDecals` (yeni): her lamba ve duvar lambasının altında, dükkân camlarının önündeki kaldırımda ışık
  havuzu — radyal emisyon dokulu Decal. Işık hesabı yapmaz, `city_night` ile yanar, mesafeyle söner; gündüz düğüm
  tamamen gizlidir. Gerçek ışık yalnızca kameraya en yakın birkaç düzine lambaya yettiği için uzak sokaklar
  artık kapkara kalmıyor.
- OSM'de lambası olmayan caddeler (İstiklal dahil): her ~24 m'de, 15 m içinde lamba yoksa cepheye monteli
  armatür varsayılır (ışık noktası + havuz). Beyoğlu'nda 295 adet; veri değil, kural.
- `project.godot`: `max_clustered_elements` 2048 (ışık + decal kümeleri için).
- Bilinen sınır: decal ışığı yüzey rengini hesaba katmaz (eklenen parlaklık), yakın planda gerçek ışıklarla
  üst üste biner.

## Yağmur sonrası ıslak yollar

- `wet_ground.gdshader` (yeni): asfalt ve kaldırım taşları için dünya-uzayı düzlemsel PBR (Poly Haven seti,
  eski üç-düzlemli malzemeyle aynı doku/ölçek/renk; kuru hâlde görünüm değişmedi) + `city_wetness` global'i.
  Islakken: gözenekli kararma, düşük pürüzlülük (nem filmi), gürültü + doku boşluklarından su birikintileri
  (düz normal, ayna gibi pürüzsüz → SSR lambaları, tabelaları, pencereleri yansıtır), birikinti kenarında koyu
  nem halkası. Kururken önce birikintiler küçülür.
- `EnvironmentController.wetness` / `wetness_target`: **F6** ıslak ↔ kuru; ıslanma ~4 sn, kuruma ~40 sn.
  Önizleme/test için `--wet=0..1`.
- Kaldırımlarda daha az birikinti (yükseltilmiş taş), asfaltta tam.
- Bilinen sınırlar: yağmurun kendisi (damla, sıçrama, ıslak cephe/araç) yok — yalnızca "yağmur sonrası" zemin;
  bordür yüzleri ve köprü tabliyesi eski malzemede (kuru kalır). Yansımalar ekran-uzayıdır (SSR): ekranda
  olmayan şey yansımaz.

## Yağmur (damla + sıçrama)

- `scripts/environment/rain_effect.gd` (`RainEffect`): kamerayla gezen iki damla katmanı (geniş seyrek +
  kamera önünde yoğun), `assets/materials/shaders/rain_drops.gdshader` özel parçacık shader'ı.
  Hazır ParticleProcessMaterial'ın "temasta gizle" modu damlayı alt-yayıcıdan *önce* kapattığı için
  sıçrama hiç çıkmıyordu; özel shader önce sıçramayı yayar, sonra damlayı kapatır.
- Çarpışma: kamerayla taşınan `GPUParticlesCollisionHeightField3D` (4 m ızgaraya oturtulur, saniyede bir
  tazelenir). `follow_camera` yalnızca X/Z izlediği için DEM'de 60 m yükseklikteki sokaklarda çarpışma
  yoktu — elle taşınıyor. Damlalar çatı, tente ve zeminde durur, sıçrar.
- Zemin shader'ında yağmur halkaları (`city_rain`), kapalı gök/pus/bulut, gece ışıkta sıcak tonlu damlalar.
- Ses: AudioStreamGenerator ile süzülmüş gürültü + tıkırtı (dosya/asset yok).
- F6: kuru → yağmur → yağmur sonrası. Önizleme: `--rain=1 --slowmo=0.03` (yazılım render ~1 fps'te
  sıçramalar kareler arasında kaybolmasın diye zaman yavaşlatılır).
- Sınırlar: cepheler/araçlar ıslanmaz; sıçrama yalnız kamera çevresi ~9 m'de; damla yüksekliği alanı
  kapalı mekânda (balkon altı) yükseklik alanı tek kat olduğundan alt kat korunmaz; ses sentetiktir.
