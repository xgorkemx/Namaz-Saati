# 2026-12-10 — İstanbul haritası: Beyoğlu–Galata–Karaköy (OpenStreetMap)

İstek: "Haritayı İstanbul haritasına çevir, birebir olsun." Tüm şehri birebir yapmak mümkün olmadığından
ilk bölge olarak Beyoğlu–Galata–Karaköy seçildi (≈1,85 × 1,99 km, gerçek ölçek).

## Yapılanlar
- **Veri:** Overpass API (maps.mail.ru aynası) ile kutu 41.0205–41.0385 K / 28.968–28.990 D indirildi:
  44 330 düğüm, 7 837 yol/alan, 5 548 bina. `data/osm/beyoglu_overpass.json` (ODbL, © OpenStreetMap contributors).
- **Dönüştürücü** `tools/osm/osm_to_region.py`: projeksiyon (X doğu, Z güney), kıyı çizgisinden kara/deniz,
  araç yolları ve yaya yolları genişliklerine göre tamponlanıp birleştirildi, kaldırım = kara − asfalt (12 cm),
  katmanlar earcut ile üçgenlendi; binalar (tür, yükseklik, ad), ağaçlar, 1 223 direk lamba + 830 duvar lambası,
  24 araç spawn'ı (ilki 110 m düz şeritte), oyuncu spawn'ı (Galata Kulesi yanı, en açık yöne bakar), duman testi
  için test noktaları (kaldırım basamağı, koşu düzlüğü, harita kenarı). Çalışma süresi ≈3 sn.
- **Godot** `scripts/world/regions/osm_region.gd`: 200 m karolarla zemin/kaldırım kenarı/rıhtım mesh + concave
  çarpışma, ekstrüde binalar, `osm_facade.gdshader` (kat pencereleri, perde/panjur, dükkân vitrini + tabela, korniş,
  taş örgü, gece ışıkları), 39 cami kubbesi + 44 minare, Galata Kulesi külahı, ağaçlar, lambalar, deniz.
  Bölge ≈2 sn'de kuruluyor; 5 499 bina, ~197–333 bin üçgen/kare, 170–770 draw call.
- `world.json`: `istanbul_beyoglu` etkin ve `start_region`; Port Solano bölgeleri kapalı (silinmedi).
- Testler: duman testi bölgenin `test_anchors` noktalarını kullanıyor; **38/38 geçti**. Yumruk kontrolü yazılım
  render'ında (~1–2 FPS) tek karede bitebildiği için tetiklenme sayacıyla da kabul ediliyor.

## Bilinen sınırlar (dürüst durum)
- Arazi düz; Beyoğlu'nun gerçek yokuşları (Galata–Karaköy arası ~50 m) yok.
- Kat sayısı etiketi olmayan binalar tahmini 4–7 kat; cepheler prosedürel (gerçek bina cepheleri değil),
  cumba / balkon / çatı detayı yok, çatılar düz.
- Harita çerçevesinin dışı deniz; karşı kıyılar (Eminönü, Üsküdar) yok. Çok yüksekten bakınca ufukta
  kamera mesafesinin ötesi gri bant olarak görünüyor.
- Trafik / yaya yapay zekâsı yok (önceki aşamalardaki gibi park hâlinde araçlar).

Görüntüler: `documentation/screenshots/istanbul/`.
