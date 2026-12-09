# Geliştirme günlüğü — PART 2: silah sistemi ve savaş animasyonları (2026-12-09)

## Süreç notu
Önce mevcut sistemler incelendi:
- `PlayerController` (yaya / araç durumları)
- `CharacterAnimator` (kodla kurulan AnimationTree, UAL1 klipleri)
- `ThirdPersonCamera` (yaw / pitch, spring arm)
- `InputSetup`, `main.gd`
- Karakter iskeleti (UE uyumlu kemikler, el eksenleri)

Silah sistemi bunların üzerine eklendi. Mevcut davranışlar korundu: duman testi 21/21, şehir QA ve NPC testi geçiyor.

İstenen 6 rol paralel ajanlarla çalıştırıldı:
- Silah Model Uzmanı ve Silah Animasyon Uzmanı: ana oturum
- Savaş Programcısı ve Karakter Animasyon Mühendisi: ana oturum
- Silah Ses Mühendisi: ayrı ajan, tamamladı
- VFX: ayrı ajan
- NPC hasarı: ayrı ajan
- Savaş arayüzü: ayrı ajan
- QA ve Performans: ana oturum

VFX, NPC ve arayüz ajanları hesabın 5 saatlik kullanım sınırına takıldı. O ana kadar yazdıkları kod çalışır durumdaydı
(havuzlu efektler, vuruş bölgeleri / sağlık / NPC davranışı, nişangâh / çark / mühimmat paneli). Ana oturumda incelendi,
entegre edildi ve testlerle doğrulandı. Eksik kalan stres testleri ve görsel kontroller ana oturumdaki testlerle yapıldı.

## Asset araştırması (indirilen / kullanılmayan)
- **Silah modelleri:** Quaternius Ultimate Gun Pack (OpenGameArt, CC0). 12 silah ve susturucu indirildi ve kullanıldı.
  itch.io 429 hatası verdiği için OpenGameArt aynası kullanıldı.
- **Sesler:** The Free Firearm Sound Library ve Gun Reload Sounds (OpenGameArt, CC0).
  "gunshot-sounds" paketinin içindeki lisans CC-BY olduğu için kullanılmadı.
- **Dokular:** Poly Haven blue_metal_plate (çelik) ve lacquered_cherry_wood (kundak), CC0.
- **Animasyon:**
  - UAL2 silah animasyonu içermiyor (indirildi, silindi).
  - KayKit iskeleti uyumsuz.
  - Mixamo için Adobe girişi gerekiyor.
  - Bu yüzden kategoriye özel animasyonlar kodla yazıldı: AnimationPlayer klipleri + IK + prosedürel pozlar.
- **Sketchfab / Freesound:** hesap veya API anahtarı gerektiriyor; indirilmedi.

## Yapılanlar
1. **Veri odaklı silahlar** (`WeaponData`, `data/weapons/*.tres`): 5 kategori, 12 silah.
   Her silahın kendi modeli, sesleri, kılıf yeri, ateş modu, hasar / menzil / düşüş, sapma, geri tepme,
   nişan FOV'u, dürbünü ve mekanizma türü var (sürgü / pompa / kurma kolu / sürgü mekanizması).
2. **Model işleme** (`WeaponModelBuilder`, `WeaponMaterials`):
   - FBX gerçek uzunluğa ölçekleniyor ve kabza orijine taşınıyor.
   - Bağlı mesh adaları ölçülen kutulara göre şarjör / mekanizma parçalarına ayrılıyor.
   - Şarjörü ayrı ada olmayan tabancalara kabza içine kutu şarjör üretiliyor.
   - Düz renk malzemeler yerine triplanar PBR uygulanıyor: çelik (pürüzlülük + normal), noktalı polimer, vernikli ahşap, cam.
3. **Silah rig'i** (`WeaponRig` + 3 `SkeletonModifier3D` + 2 `TwoBoneIK3D`). İskelet modifier sırası:
   - `AimSpine`: gövdeyi ve başı nişana çevirir. Uzun silahlarda omuz yan durur. Atışta omuz geri tepme tepkisi verir.
   - `WeaponPose`: o anki omuz konumlarını okuyup silahı yerleştirir. Uzun silahlarda dipçik omuz cebine, tabancada kollar
     ileri gider. Namlu nişan noktasına bakar.
   - `ArmIK_R` / `ArmIK_L`: kolları çözer. Destek eli uzanamıyorsa el korkuluğu boyunca geri kayar.
   - `HandPose`: el yönünü ayarlar ve parmakları kavrama pozuna büker.

   Pozlar ağırlıkla karışır: hazır (alçak), nişan, koşu taşıması; ayrıca kılıf yayı, geri tepme yayı,
   dönüş salınımı ve isabet sarsıntısı.
4. **Klipler** (`WeaponAnimLibrary`, AnimationPlayer, 1 s normalize, silahın süresine ölçeklenir):
   - draw / holster (bacak, göğüs, sırt kılıfı)
   - Tabanca ve tüfek için tam ve boş şarjörlü doldurma
   - shell_start / insert / end, pump, bolt, charge

   Metod izleri mühimmat aktarımını ve mekanik sesleri tam anına bağlar.
   Tabancada boş şarjörlü doldurmada eski şarjör fiziksel olarak düşer ve sürgü açık kilitli kalır.
5. **Savaş kontrolcüsü** (`CombatController`):
   - Durum makinesi: silahsız, çekiyor, hazır, dolduruyor, mekanizma, kılıfa koyuyor. Aynı anda tek klip çalışır;
     değiştirme kuyruğa alınır. Pompalıda tetik fişek doldurmayı keser.
   - Atış modları yarı / tam otomatik / seri, B ile değişir.
   - Sapma: kalça / nişan, hareket, çömelme, havada, bloom.
   - Sürekli ateşte artan geri tepme.
   - Kalçadan ateşte silah önce kalkar ve 1,6 s savaş duruşunda kalır.
   - Boş şarjörde otomatik doldurma ve kuru tetik sesi.
   - NPC'leri alarma geçirir; susturucuda yarıçap küçüktür.
6. **Balistik:**
   - Hitscan; pompalıda 8 saçma.
   - Keskin nişancıda yerçekimli fiziksel mermi, her fizik adımında ışın taraması.
   - İnce yüzeyleri delme: kalınlık ölçümü, hasar azalır.
   - Mesafeye göre hasar düşüşü; kafa ve uzuv çarpanları.
   - Rigid body itme, araçlara `take_hit`.
7. **Kamera:**
   - Nişanda 1,75 m mesafe, 0,78 m sağ omuz ofseti, silaha özgü FOV.
   - X ile omuz değişimi.
   - Hassasiyet zoom'a göre ölçeklenir.
   - Geri tepmede kamera anında kalkar, 90 ms sonra kendiliğinden döner. Oyuncu aşağı çekerse o kadarı geri alınmış sayılır.
   - Dürbünde kamera göz hizasına gider; karakter gizlenir, dürbün kaplaması görünür.
8. **Oyuncu entegrasyonu:**
   - Nişanda üst gövde nişana bakar, bacaklar ±70° içinde hareket yönüne döner.
   - Geri yürürken yürüme ve koşu klipleri ters oynar (BlendSpace1D'ye ters yönlü noktalar eklendi).
   - Nişanda 2,1 m/s hız sınırı; nişan ve ateş sprinti engeller.
   - Silahlıyken sol tık ateş eder, silahsızken yumruk atar.
   - Araca binerken silah kaldırılır. Oyuncuya `HealthComponent` eklendi; vurulunca isabet tepkisi verir.
9. **Arayüz / FX / ses:**
   - Arayüz: nişangâh (sapmaya göre açılır, isabet ve öldürme işareti, engel işareti), mühimmat paneli, dürbün ve
     silah çarkı (Tab basılı; yavaş çekim; istatistik kartı).
   - Efektler: havuzlu namlu alevi ve ışığı, duman, iz mermisi, kovan, yüzeye göre isabet ve mermi deliği.
   - Ses: yakın ve uzak atış sesi geçişi, ortam yankısı, mekanik sesler.

## Karşılaşılan hatalar ve çözümler
- **Kemik pozu okuma:** Skeleton3D modifier sonuçlarını kare sonunda geri alıyor. `_process` içinde okunan kemik pozu
  IK öncesi pozu veriyordu. Çözüm: silah pozu, omurga ile IK arasındaki `WeaponPoseModifier` içinde hesaplanıyor; gecikme yok.
  Test de el hatasını `modification_processed` sinyalinde ölçüyor.
- **Duman testinde yumruk kontrolü:** xvfb altında yaklaşık 1 FPS'te başarısız oluyordu. AnimationTree isteği bir sonraki
  idle adımında uyguluyor. Kontrol artık iki işlem karesi bekliyor. Headless koşuda 21/21.
- **Kalçadan ilk atış:** silah kalkmadan tetiklenen yarı otomatik atış kayboluyordu. Çözüm: atış 0,35 s kuyruğa alınıp
  silah kalkınca ateşleniyor.
- **Pompalı / sürgü testi:** pompa klibi 0,08 s gecikmeyle başlıyor. Test anlık bakıyordu, beklemeli hale getirildi.
- **NPC testi:** vurulan NPC kaçtığı için kafa atışı gövdeye geliyordu. Testte NPC hareketi durduruluyor.
- **İlk performans ölçümü:** atış sırasında işlem süresi 13 ms görünüyordu. Ölçüm silah çekildikten hemen sonra
  başladığı için ilk mesh / ses yükleme ısınmasını kapsıyordu. Isınmadan sonra fark yok (aşağıda).
- **Düşük FPS'te silahın ters dönmesi:** ekran görüntülerinde tüfek nişan yerine sola dönük görünüyordu. Headless'ta
  `--fixed-fps 10/3/1` ile yeniden üretildi: geri tepme ve sallanma yayları kare başına sabit 2 alt adımla entegre
  ediliyordu. Uzun karelerde (≥ 0,1 s) bu entegrasyon ıraksıyor ve silah dönüyordu, yani oyundaki takılmalarda da
  görülebilirdi. Çözüm: yaylar sabit 1/240 s alt adımlarla entegre ediliyor, delta 0,1 s ile sınırlı. 60 / 10 / 3 / 1 FPS'te
  namlu artık aynı yöne bakıyor. Regresyon kontrolü `x_low_fps_spring_stability` eklendi.

## Test sonuçları (headless, gerçek ana sahne)
`godot --headless --path . -- --weapontest --no-mouse-capture` → **17/17 PASS**

| # | Kontrol | Sonuç |
|---|---|---|
| 1 | Silah çekme | durum idle, holster_t = 0 |
| 2 | Silah konumu | sağ / sol bilek IK hatası 0,000 m; silah göğse 0,29 m |
| 3 | Nişan | aim 1,0; FOV 55 (silah verisi); namlu–hedef nokta çarpımı 1,0000 |
| 4 | Ateş | şarjör 15 → 14, `fired` sinyali |
| 5 | Geri tepme | 1,30° kalkış, 1 s sonra 0,00° artık |
| 6 | Doldurma | şarjör dolu, yedek mühimmat tam doğru azaldı |
| 7 | Geçişler | doldururken ateş yok; kılıfa koyarken doldurma reddedildi; kare başı silah sıçraması ≤ 0,14 m |
| 8 | Değiştirme | tabanca → tüfek "switching" durumundan geçerek |
| 9 | NPC hasarı | gövde 100 → 68, kafa vuruşu (headshot işareti), öldürme |
| 10 | Kamera / nişangâh hizası | namludan çıkan mermi nişangâh noktasına 0,000 m, ekranda 0,0 px |
| + | Pompalı pompa ve fişek fişek doldurma, keskin nişancı dürbünü + sürgü + fiziksel mermi, tabanca sürgü kilidi + otomatik doldurma, düşük FPS'te yay kararlılığı, kılıfa koyma | PASS |

Diğer testler: duman testi 21/21, NPC hasar testi 47/47, şehir QA 0 hata.

## Performans (headless, bu konteyner CPU'su, 6 NPC'li sahne)
| Durum | İşlem süresi | Fizik süresi |
|---|---|---|
| Silahsız | 3,0–5,5 ms | 4,8–6,8 ms |
| Silahlı + nişan (IK, modifier'lar, kamera ışınları) | 4,8–7,7 ms | 5,7–7,4 ms |
| Tam otomatik ateş (efekt, ses, ışın, tepme) | 4,2–5,8 ms | 6,1–7,9 ms |

Silah sisteminin kare başı maliyeti ölçüm gürültüsü içinde kalıyor. Kontrolcü tek başına ~0,1–0,3 ms
(geçici ölçümle doğrulandı). Efektler havuzlu olduğu için atış başına düğüm oluşturulmuyor.
Bu konteynerde GPU yok (lavapipe), bu yüzden GPU kare süresi ölçülemedi.

## Ekran görüntüleri
`documentation/screenshots/part2/` içindeki 14 kare oyunun kendisinden çekildi (xvfb + yazılımsal render,
`--weaponshots=DIR`; yalnızca son kareler için `--shots-tail`). Kareler 02–11 tam koşudan, 12–15 `--shots-tail` koşusundan.
Keskin nişancı hazır ve tüfekle koşu kareleri önden/yandan çekildi; arkadan bakınca silah gövdenin önünde kalıp görünmüyordu.
GPU olmadığı için render ~1 FPS; bu yüzden ateş kareleri ağır çekimle yakalandı. Namlu alevi çok kısa sürdüğü için
otomatik ateş karesinde (05) alev değil, kovan görünüyor; tabanca ateş karesinde (03) duman ve kovan var.

## Bilinen sınırlamalar
- Animasyonlar elle çizilmiş mocap değil; kod ile yazılmış klip, IK ve prosedürel poz. Hareketler doğru ve kesintisiz,
  ama AAA mocap kadar organik değil.
- UAL'de yan adım klibi yok. Yan yürüyüş, bacakların ±70° dönmesi ve gövde bükülmesiyle çözüldü.
- NPC'ler henüz karşılık vermiyor; oyuncu sağlığı hasar alabiliyor ama şimdilik dokunulmaz (Part 3).
- Mühimmat toplama ve silah satın alma yok; başlangıçta tüm silahlar envanterde.
- Silah modelleri low-poly CC0 modeller; PBR malzeme ve doku ile iyileştirildi ama yüksek poligonlu AAA modeller değil.
