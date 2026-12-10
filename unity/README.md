# Port Solano — Unity sürümü (aşama U0)

Godot projesinin Unity'ye taşınan sürümü. Unity 6.3 LTS (6000.3.30f1), yerleşik
(Built-in) çizim hattı. Sahne, prefab ya da elle yazılmış Unity YAML dosyası
yoktur: oyun çalışırken `Assets/Scripts/Game.cs` her şeyi koddan kurar ve
bölge verisini depo kökündeki `data/regions/` klasöründen alır (derleme
sırasında `Assets/StreamingAssets/regions/` içine kopyalanır).

## U0'da olanlar

- Beyoğlu — Galata — Karaköy bölgesi: gerçek yükseklikli arazi, asfalt, şerit
  çizgileri, kaldırım, yaya alanları, parklar, bordürler, rıhtım, deniz.
- 4.767 bina: taban izinden yükseltilmiş gövde + düz çatı; pencere ızgarası
  shader ile çizilir (`Assets/Resources/Shaders/CityLit.shader`).
- Yürüyen karakter (şimdilik kapsül): varsayılan yürüme, Shift koşu, Alt hafif
  koşu, Boşluk zıplama; fare ile dönen takip kamerası; Esc menüsü.

## U0'da olmayanlar (sonraki aşamalar)

Blender cephe seti (balkon, cumba, kemer), kırma çatılar, kubbeler ve
minareler, köprüler, ağaçlar ve sokak lambaları, gece/gündüz, karakter modeli
ve animasyonları, araçlar, silahlar, harita, diğer beş bölge, ses.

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
Linux derlemesi yazılım çizicide çalıştırılıp denendi: bölge 0,8 sn'de
yükleniyor, karakter zeminde duruyor ve yürüyor, ekran görüntüleri alındı
(`PortSolano.x86_64 --shots <klasör>`). Windows `.exe` bu ortamda
çalıştırılamadı; GitHub Actions (GameCI) derlemesi de gizli değerler
eklenmediği için henüz hiç çalışmadı.

Harita verisi: © OpenStreetMap katkıcıları (ODbL). Arazi: Copernicus GLO-30.
