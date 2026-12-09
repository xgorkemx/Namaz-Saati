# Geliştirme günlüğü — PART 3: araç kontrol tuşları güncellemesi (2026-12-09)

## İstenen
Araca binme / inme tuşu E yerine F olacak. Yeni araç kontrolleri:
W gaz · S fren / geri vites · A / D sola / sağa dön · Space el freni · F araca bin / in ·
C kamera değiştir · E farları aç / kapat · R motoru çalıştır / durdur.
Ekrandaki yazılar "F — Araca Bin" ve "F — Araçtan İn" olacak. Tuş çakışmaları kontrol edilecek, giriş ve çıkış test
edilecek, mevcut sistemler bozulmayacak.

## Öncesi (incelenen durum)
- `interact` eylemi F **ve E** tuşlarına bağlıydı; araca binme / inme bunu kullanıyordu.
- Farlar H tuşundaydı.
- **C ile araç kamerası değiştirme ve R ile motor çalıştırma / durdurma özelliği yoktu.** Motor her zaman çalışır
  kabul ediliyordu, araç kamerası tek bir takip görünümüydü. Bu iki özellik bu aşamada eklendi; yalnızca tuş
  atamak yetmezdi.
- İpucu yazıları "[F] Sedan aracına bin" ve "[F] Araçtan in" idi.

## Yapılanlar
- **Input Map** (`scripts/systems/input_setup.gd`):
  - `interact` kaldırıldı, yerine `vehicle_enter_exit` geldi: yalnız F ve gamepad Y. E artık binme / inmede kullanılmıyor.
  - `vehicle_headlights` → E (gamepad D-pad yukarı).
  - Yeni `vehicle_camera` → C (D-pad sağ).
  - Yeni `vehicle_engine` → R (D-pad aşağı).
  - W / S / A / D / Space / Q (korna) aynen kaldı.
- **Oyuncu** (`player_controller.gd`): binme ve inme `vehicle_enter_exit` ile. Araçtayken C kamera görünümünü
  değiştiriyor. İpucu yazıları tam olarak "F — Araca Bin" ve "F — Araçtan İn".
- **Motor** (`vehicle_controller.gd`):
  - `engine_on` durumu ve `set_engine()` eklendi. Binince motor kendiliğinden çalışıyor, inince duruyor, R ile açılıp
    kapanıyor.
  - Motor kapalıyken gaz ve geri vites yok; fren ve el freni çalışıyor.
  - Motor kapalıyken devir 0'a iniyor, vites N görünüyor, motor sesi susuyor. Çalıştırırken kısa marş sesi var.
  - Hasardan tamamen bozulan araç çalışmıyor; ekranda "Motor çalışmıyor — araç hasarlı" yazısı çıkıyor.
  - Motor durumu kayıt dosyasına yazılıyor.
- **Kamera** (`third_person_camera.gd`):
  - C ile sırayla yakın takip → uzak takip → kaput kamerası.
  - Kaput kamerası araca sabit, yol yönüne bakıyor. Fareyle bakılabiliyor, bırakınca öne dönüyor.
  - Seçilen görünüm bir sonraki binişte korunuyor.
- **Ekran bildirimleri:** R ile motoru açıp kapatınca "Motor: çalıştı / durdu", E ile "Farlar: açık / kapalı",
  C ile "Kamera: Yakın takip / Uzak takip / Kaput" yazısı çıkıyor.
- **Yardım paneli (F1) ve README:** araç tuşları yeni listeye göre güncellendi.

## Tuş çakışması analizi
| Tuş | Yayada | Araçta | Sonuç |
|---|---|---|---|
| F | araca bin | araçtan in | aynı eylem (`vehicle_enter_exit`) |
| E | — (yalnız silah çarkı açıkken çarkı döndürür; araçta çark açılamaz) | farlar | çakışma yok |
| C | çömel | kamera değiştir | bağlama göre ayrık: yaya işleyicisi araçta, araç işleyicisi yayada çalışmıyor |
| R | şarjör değiştir | motor | bağlama göre ayrık: savaş kontrolcüsü araçta girdi almıyor |
| Space | zıpla | el freni | bağlama göre ayrık (önceden de böyleydi) |
| W A S D | yürü | gaz / fren / direksiyon | bağlama göre ayrık (önceden de böyleydi) |
| Q | — (silah çarkında önceki silah) | korna | çakışma yok |

Duman testi tüm Input Map'i tarıyor. Aynı bağlamda (yaya / araç) aynı tuşa bağlı iki eylem varsa veya sistem tuşu
(Esc, F1–F9, Tab, T, N, V) başka bir eylemle paylaşılıyorsa test başarısız oluyor. Sonuç: çakışma yok.

## Testler
Duman testi gerçek tuş olayları gönderiyor (F, E, C, R), yani yalnız eylemi değil Input Map eşlemesini de
sınıyor. `godot --headless --path . -- --autotest --no-mouse-capture` → **38/38 PASS** (önceki 21 kontrol + 17 yeni).

| Kontrol | Sonuç |
|---|---|
| `input_f_enters_exits` | binme / inme yalnız F'ye bağlı, eski `interact` yok |
| `input_e_only_headlights` | E yalnız farlara bağlı |
| `input_vehicle_keys` | W, S, A, D, Space, C, R doğru eylemlerde |
| `input_no_key_conflicts` | aynı bağlamda çakışma yok |
| `hint_enter_text` | oyuncu ve HUD yazısı "F — Araca Bin" |
| `e_does_not_enter` | araç yanında E'ye basınca binilmiyor |
| `enter_vehicle` | F ile biniliyor |
| `hint_exit_text` | HUD yazısı "F — Araçtan İn" |
| `engine_auto_start` | binince motor çalışıyor |
| `c_cycles_vehicle_camera` | C: uzak → kaput → yakın; kaput kamerası araç yerelinde (0, 1,32, 0,35); karakter çömelmiyor |
| `e_toggles_headlights` | E farları açıp kapatıyor, araçtan indirmiyor |
| `r_stops_engine` / `r_starts_engine` | R motoru durdurup çalıştırıyor |
| `no_drive_with_engine_off` | motor kapalıyken 1,5 s gazda hız 0,0 km/sa, devir 0 |
| `exit_vehicle` | E araçtan indirmiyor, F indiriyor |
| `engine_stops_on_exit` | inince motor duruyor |
| `c_crouches_on_foot` | yayada C hâlâ çömeltiyor |
| `hint_enter_again`, `reenter_and_exit_again` | ikinci kez F ile binme ve inme |

Mevcut sistemler: silah testi 17/17, NPC hasar testi 47/47. Araç sürüş testinde 0–100 km/sa 8,37 s, 120 km/sa'den
durma 3,96 s / 63,9 m, geri vites 32 km/sa.

Not: silah testindeki tabanca sürgü kilidi kontrolü, aynı anda render koşarken (CPU yükü) bir kez başarısız oldu.
Test sabit sayıda tetik basıyordu ve yük altında bir basış kaçınca şarjör boşalmıyordu. Test artık şarjör boşalana
kadar ateş ediyor. Silah kodunda değişiklik gerekmedi.

Not 2: duman testi xvfb altında (~1 FPS) render'lı koşunca tuş tabanlı 5 kontrol başarısız oldu, headless'ta
hepsi geçiyordu. Sebep test yardımcısıydı: tuş olayları kare başına bir kez işleniyor, yardımcı ise sadece fizik karesi
bekliyordu. Düşük FPS'te durum, olay işlenmeden okunuyordu. Yardımcı artık her basış ve bırakıştan sonra iki işlem
karesi bekliyor. Oyun kodunda değişiklik gerekmedi.

## Ekran görüntüleri
`documentation/screenshots/part3/`: kaput kamerası ("Kamera: Kaput" bildirimi ve "F — Araçtan İn" yazısıyla) ve araç yanında
"F — Araca Bin" ipucu. Render'lı (xvfb) duman testi de 38/38 geçti.

## Windows sürümü
`export_presets.cfg` eklendi (Windows Desktop, x86_64). Komut:
`godot --headless --path . --export-release "Windows Desktop" build/windows/PortSolano.exe`
→ `PortSolano.exe` (109 MB) + `PortSolano.pck` (309 MB). Godot 4.7.2 resmi export şablonları kullanıldı.
Windows exe bu Linux konteynerde çalıştırılamadı. Paket, Linux Godot ile `--main-pack PortSolano.pck` üzerinden
duman testine sokuldu: 38/38 geçti, yani pakette eksik sahne, script veya JSON yok. Gerçek Windows'ta ekran kartı ve
sürücüyle çalıştırma testi yapılmadı.
