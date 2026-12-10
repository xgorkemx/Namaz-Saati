# Port Solano — Unity sürümü (aşama U2)

Godot projesinin Unity'ye taşınan sürümü. Unity 6.3 LTS (6000.3.30f1), yerleşik
(Built-in) çizim hattı. Sahne, prefab ya da elle yazılmış Unity YAML dosyası
yoktur: oyun çalışırken `Assets/Scripts/Game.cs` her şeyi koddan kurar.
Derleme betiği (`Assets/Editor/BuildScript.cs`) bölge verisini depo kökündeki
`data/regions/` klasöründen `Assets/StreamingAssets/regions/` içine, modelleri
de `assets/` klasöründen `Assets/Resources/Imported/` içine kopyalar (ikisi de
depoya eklenmez). glTF/GLB dosyalarını `com.unity.cloud.gltfast` paketi içe
aktarır.

## U1'de olanlar

- Beyoğlu — Galata — Karaköy bölgesi: gerçek yükseklikli arazi, asfalt, şerit
  çizgileri, kaldırım, yaya alanları, parklar, bordürler, rıhtım, deniz,
  köprüler (tabliye, kaldırım, korkuluk, ayaklar).
- Binalar: sokağa bakan duvarlarda Blender cephe seti (kemerli pencereler,
  balkonlar, cumbalar, panjurlar, dükkân vitrinleri; GPU örneklemesiyle
  çizilir, `KitRenderer.cs` + `FacadeKit.shader`), arka ve yan duvarlarda
  perdeli/kayıtlı pencere ızgarası (`CityLit.shader`).
- Bina ayrıntıları (`BuildingDetails.cs`): çatı hizasında profilli saçak
  (korniş), zemin kat üstünde dükkân saçağı ya da kat silmesi, geri çekilmiş
  çatı katları, çatılarda çanak anten, güneş enerjili su ısıtıcı, baca, TV
  anteni ve su deposu; kiremit desenli kırma çatılar ve bacaları; duvarlarda
  sıva lekeleri ve yağmur izleri.
- Camiler (kubbe, kasnak, alem, minareler), Galata Kulesi'nin külahı.
- Sokak ağaçları ve sokak lambaları (hazır modeller).
- Karakter modeli (Blender'da yapılan kadın karakter) ve Universal Animation
  Library animasyonları: bekleme, yürüme, hafif koşu, koşu, havada
  (`CharacterAnimator.cs`). Varsayılan yürüme, Shift koşu, Alt hafif koşu,
  Boşluk zıplama; fare ile dönen takip kamerası; Esc menüsü.

## U2'de eklenenler: araçlar

- Üç otomobil modeli (Blender'da yapılan Aurora GT, Terra EV, Vento R) bölge
  verisindeki 24 park noktasına ve başlangıcın yanına yerleştirilir; altı
  boya renginden biri seçilir (`VehicleSystem.cs`).
- Sürüş fiziği Unity `WheelCollider` ile (`VehicleController.cs`): Godot
  sürümündeki araç tanımları (`data/vehicles/*.tres`, `VehicleSpec.cs` okur),
  vites kutusu ve tork eğrisi, patinaj önleme, hıza duyarlı direksiyon, el
  freni, viraj demirleri, hava direnci.
- F ile binme/inme (araç 4 m/sn'den yavaşken inilir), sürücü koltuğunda
  oturma animasyonu, aracın arkasına geçen kamera, farlar (H), fren lambası,
  devrilen aracı düzeltme (R); ekranda hız, vites ve devir.

## Henüz olmayanlar (sonraki aşamalar)

Silahlar ve ayarlar menüsü (U3), gece/gündüz, isimli dükkân tabelaları,
çamaşır ipleri ve bayraklar, harita, diğer beş bölge, ses (motor ve lastik
sesi dahil), araç hasarı, binme/inme animasyonları, araç ve yaya trafiği.
Godot sürümündeki sedan modeli FBX olduğu için aktarılmadı; onun park
noktalarına diğer üç modelden biri konur.

## Derleme (bilgisayara Unity Editor kurmadan)

`.github/workflows/unity-windows.yml` her gönderimde GameCI ile Windows `.exe`
üretir ve Actions sekmesinde `PortSolano-Windows` adıyla indirilebilir bir zip
bırakır. Bunun için depoda üç gizli değer (secret) gerekir:

1. Bir bilgisayara **Unity Hub** kurulur (Editor kurmak gerekmez), Unity
   hesabıyla giriş yapılır, *Preferences > Licenses > Add > Get a free personal
   license* seçilir.
2. Oluşan lisans dosyası: `C:\ProgramData\Unity\Unity_lic.ulf`
3. GitHub'da depo > *Settings > Secrets and variables > Actions > New
   repository secret*:
   - `UNITY_LICENSE`: `.ulf` dosyasının tüm içeriği
   - `UNITY_EMAIL`: Unity hesabının e-postası
   - `UNITY_PASSWORD`: Unity hesabının parolası

Gizli değerler yoksa iş akışı derlemeyi atlar ve uyarı yazar.

## Unity Editor ile açmak (isteğe bağlı)

`unity/` klasörünü Unity Hub'dan açın; menüden *Port Solano > Bolge verisini
kopyala*, ardından herhangi bir boş sahnede Play. *Port Solano > Windows icin
derle* depo kökünde `build/StandaloneWindows64/PortSolano.exe` üretir.

## Durum

Unity 6000.3.30f1 ile Windows ve Linux için derlendi (0 hata, 0 uyarı).
Linux derlemesi yazılım çizicide çalıştırılıp ekran görüntüleriyle denendi
(`PortSolano.x86_64 --shots <klasör>`): cephe seti, çatılar, bina
ayrıntıları, camiler, köprü, ağaçlar ve yürüyen karakter görüntülerde
doğrulandı; bölge 2,5 sn'de yükleniyor. Ölçümler ve denenmeyenler:
`documentation/development_log/2026-12-10_unity_u1.md`.

Windows `.exe` bu ortamda çalıştırılamadı ve gerçek ekran kartında kare hızı
ölçülmedi. GitHub Actions (GameCI) derlemesi gizli değerler eklenmediği için
henüz hiç çalışmadı.

Harita verisi: © OpenStreetMap katkıcıları (ODbL). Arazi: Copernicus GLO-30.
Modeller: Poly Haven (CC0), Quaternius (CC0). Ayrıntı: `documentation/asset_licenses/ASSETS.md`.
