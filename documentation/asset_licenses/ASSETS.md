# Asset listesi ve lisanslar (Aşama 1)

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

Her Poly Haven klasöründe API'den alınmış `license.json` (yazar, lisans, kaynak) bulunur.
Quaternius paketlerinin (kıyafet paketi dahil) orijinal lisans metinleri bu klasördeki `quaternius_*_LICENSE.txt` dosyalarındadır.

## Kod ile üretilen içerik (harici asset değil)
- **Motor / lastik / korna sesi:** `AudioStreamGenerator` ile prosedürel sentez (`vehicle_controller.gd`).
  Freesound API anahtarı gerektirdiği için Aşama 1'de ses dosyası indirilmedi.
- **Sahte iç mekân (interior mapping) shader'ı:** `assets/materials/shaders/fake_interior.gdshader` — orijinal.
- **Duman partikülleri, gökyüzü, sis:** Godot yerleşik ProceduralSky / GPUParticles3D.

## Denenip kullanılmayanlar
- **Mixamo:** Adobe hesabı ile giriş gerektiriyor; otomatik indirme yapılamadı. Yerine CC0 UAL kullanıldı.
- **Freesound:** API anahtarı gerekiyor; Aşama 2'de kullanıcı anahtar sağlarsa eklenebilir.
- **Quaternius Ultimate Modular Men Pack** (CC0, modern kıyafetler: günlük, takım elbise, işçi): https://quaternius.com/packs/ultimatemodularcharacters.html
  Paket yalnızca Google Drive'dan veriliyor ve indirme "Quota exceeded" hatası verdi. Bu yüzden şimdilik fantastik kıyafet paketi yeniden renklendirilerek kullanıldı.
  Drive erişimi açıldığında modern kıyafetlere geçilecek.
