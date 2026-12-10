# 2026-12-10 — ESC menüsü: harita, GPS ve grafik ayarları (PART 4, ilk aşama)

## İnceleme (değişiklikten önce)
- Eski duraklatma: `main.gd` "pause" eylemi (Esc / gamepad Start) → `get_tree().paused` + HUD'da basit bir
  karartma ve 5 düğme. `world_root`, oyuncu, kamera, silah ve araçlar zaten `PAUSABLE`; `main` `ALWAYS`.
  Ortam (gün saati, hava, ezan) `main`'in çocuğu olduğu için duraklatmada çalışmaya devam ediyordu.
- Grafik: `GameSettings` autoload'unda 5 ön ayar (F8), kayıt yoktu.
- Input Map: `InputSetup` autoload'u kodla kuruyor; duman testi "ui_" ile başlamayan eylemlerde tuş çakışması arıyor.

## Yapılanlar
- `scripts/ui/pause_menu/pause_menu.gd` — yeni menü (CanvasLayer 20, ALWAYS). Sekmeler HARİTA / GRAFİK / OYUN,
  büyük sekme başlıkları + kayan vurgu çizgisi, saydam koyu paneller, ince ayraçlar, açılış/kapanış ve sekme
  geçiş animasyonları, alt bilgi tuş ipuçları. Arka plan `menu_backdrop.gdshader`: duran oyun ekranı mip seviyeleriyle
  bulanıklaştırılıp karartılır. Arayüz 1600×900 için yerleşir ve pencere yüksekliğine göre ölçeklenir.
  Yazı tipi `SystemFont` (Segoe UI / Noto Sans / DejaVu Sans …, işletim sisteminden; dosya eklenmedi).
- `main.gd`: Esc menüyü açar/kapatır; menü açıkken diğer oyun tuşları yok sayılır, HUD ve silah HUD'u gizlenir,
  fare görünür olur; kapanınca fare tekrar yakalanır. Ortam düğümü `PAUSABLE` yapıldı (gün saati, yağmur, ezan
  durur). OYUN sekmesi eski eylemleri (`_on_pause_action`) kullanır. HUD'daki eski duraklatma katmanı kaldırıldı.
- `InputSetup`: `ui_menu_prev_tab` (Q/LB), `ui_menu_next_tab` (E/RB), `ui_map_center` (C), `ui_map_clear_waypoint`
  (Delete/Backspace/Y). "ui_" öneki: yalnız menüde okunur, oyun tuşlarıyla çakışma testine girmez.
- Harita: `tools/map/build_map.py` bölge paketlerinden 1 px = 1 m karolar (6 × ~1850×1990, BPTC + mipmap) ve
  `data/istanbul/map.json` (sınırlar, karolar, köprü, 176 ilgi noktası, yol grafiği) üretir.
  `map_view.gd` karoları dünya metresinde çizer (X sağ, Z aşağı = kuzey yukarı), oyuncu/araç konumu ve yönü
  gerçek düğümlerden her karede okunur. İkonlar kodla çizilen tutarlı vektör simgelerdir; lejant kategorileri açıp kapatır.
- GPS: `road_graph.gd` — OSM araç yollarından (`motorway … service`, yaya yolları hariç) kurulan grafik.
  Düğümler 0,5 m ızgarada birleştirildi; T-kavşakları (yol ucu başka yolun 2,5 m yakınında) bölündü; ölü uçlar 6 m
  içindeki başka bileşene bağlandı; köprü ekseni kenar olarak eklendi. A* (ikili yığın) ile rota; hedef başka bir
  bileşendeyse başlangıç bileşeninin hedefe en yakın düğümüne kadar yol + kesikli düz çizgi. 3465 düğüm / 4563 kenar,
  ana bileşen 2914 düğüm (tüm Avrupa yakası bölgeleri + köprü + Beylerbeyi otoyolu).
- Grafik sekmesi (`graphics_tab.gd`): bekleyen kopya üzerinde düzenleme, **Uygula**, **Değişiklikleri geri al**,
  **Varsayılanlara dön**; seçili ayarın açıklaması ve canlı renderer / pencere / 3B çözünürlük / FPS bilgisi.
  `GameSettings` artık ön ayarı tek tek ayarlara açar (doku, gölge, görüş, AA, anizotropi, render ölçeği, ortam ışığı,
  efekt) ve ekran ayarlarını (mod, çözünürlük, V-Sync, FPS sınırı) uygular; `user://settings.cfg` (ConfigFile).
  Ekran değişikliği 15 sn içinde onaylanmazsa geri alınır; onaylanana kadar dosyada eski ekran ayarı kalır.
  `--safe-graphics` güvenli varsayılanlara döner. Testler (`--autotest`, `--weapontest`, `--bridgetest`, `--menutest`)
  kayıtlı dosyayı okumaz.

## Test
`--menutest` (ana sahnede, gerçek girdi olaylarıyla): bkz. sonuç bölümü.

## Bilinen sınırlar
- Görev sistemi olmadığı için görev noktası gösterilmiyor (lejantta not var).
- Beylerbeyi iç sokakları harita alanında ana yol ağına bağlı değil (gerçek bağlantı harita dışında) — rota en yakın
  ulaşılabilir noktaya kadar, kalanı kesikli çizgi.
- Shader `TIME` kullanan animasyonlar (su, bayrak) duraklatmada akmaya devam eder.
- Çözünürlük seçimi yalnız pencereli modda geçerli; kenarlıksız ve tam ekran masaüstü çözünürlüğünü kullanır.
- OYUN sekmesindeki diğer bölümler (ses, kontrol ayarları) henüz yok.

## Düzeltme: araç virajda hemen devriliyordu
- Şikâyet: sağa veya sola dönerken araba hemen ters dönüyor.
- Yeniden üretme: `vehicle_handling_test --turn` (yeni mod) — dört aracın hepsi 35 km/s'te tam direksiyonda
  devrildi; ölçülen yanal ivme 20–57 m/s² (2–6 g).
- Kök neden: `friction_slip` 3.2–4.0. Godot'nun VehicleBody3D'si lastik itkisini tutuş × tekerlek yükü ile sınırlar,
  yani bu değer kabaca sürtünme katsayısıdır; gerçek asfaltın ~3 katı tutuş aracın devrilme eşiğini
  (iz genişliği / ağırlık merkezi yüksekliği ≈ 2 g) aşıyordu, araç kaymak yerine takla atıyordu.
  Deneme: yalnız sedanın tutuşu 1.1'e indirildiğinde 12 denemenin hiçbirinde devrilme olmadı (önce 7/12).
- Düzeltme: tutuş sedan 1.0, Aurora GT 1.15, Terra EV 0.95, Vento R 1.25; el freni arka tutuşu buna göre
  0.42–0.55 (eskiden normal tutuştan düşük olmak için 1.15–1.25 idi).
- Sonuç: 4 araç × 6 hız × 2 yön = 48 viraj denemesinde devrilme yok; yanal ivme 6–13 m/s², gövde yatışı 2–6°.
  Düz yolda hızlanma ve fren mesafesi değişmedi (sedan 0–100 8.37 s, 120'den fren 63.9 m — eskisiyle aynı).
