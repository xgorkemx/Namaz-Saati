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
