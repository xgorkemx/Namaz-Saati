# Kadın oyuncu karakteri — Blender ile yeniden oluşturma

**İstek:** "karakteri kadın karakter olarak tekrardan blender ile oluştur detaylı şekilde"; ardından
"pantolondaki sarı çizgileri kaldır".

## Yaklaşım
- **Taban gövde:** Quaternius Universal Base Characters, `Superhero_Female_FullBody` (CC0). Seçilme nedeni:
  - Erkek karakterle ve Universal Animation Library ile aynı 65 kemikli iskeleti kullanıyor.
  - Bu yüzden oyunun animasyon ağacı, silah IK'si ve araç oturma pozları değişmeden çalışıyor.
- **Kıyafetler:** gövdenin bölgeleri kesilip yüzeyden dışarı alınarak üretildi.
  - Katman sırası: tişört 3.5 mm, kot 5.5 mm, ceket 8.5 mm.
  - Yumuşatma ve dışarı itme dönüşümlü uygulandı. Kumaş, girintilerin üzerinden köprü kuruyor (göğüs arası,
    bel çukuru) ve alttaki katman dışarı taşmıyor.
  - Etek uçları düz bir düzleme oturtuldu. Serbest kenarlardaki (V yaka, saç çizgisi) basamaklar düzeltildi.
- **Detaylar:**
  - Yüzeye ışın atarak yerleştirilen kabartma şeritler: fermuar, dikişler, bağcıklar.
  - Yüzeye yapışan yamalar: yakalar.
  - Ayrı parçalar: ayakkabı tabanı, toka, küpe, saat.
- **Deri ağırlıkları:** her parça en yakın gövde noktasının kemik ağırlıklarını alıyor (en fazla 4 kemik).
  Saç ve küpeler sadece Head kemiğine bağlı.
- **Oyuna entegrasyon:** `scenes/player/player.tscn` artık `solano_female.glb` kullanıyor.
  - Eski erkek kafa, saç ve sakal eklentileri ile kıyafet renklendirmesi kaldırıldı.
  - NPC'ler değişmedi.

## Doğrulama
- Oynanış testi: 38/38. Silah testi: OK.
- Oyun içi görüntüler (`--charshots`) `documentation/screenshots/character/` klasöründe: çapraz, arka, yüz,
  ayakkabı, koşu, tabanca nişanı.
- Blender QA (`blender-asset-qa`, game profili):
  - Uçuşan parça yok, ters yüz adası yok.
  - Saç tutamları birbirinin üzerine 0.25–0.9 mm aralıkla dizili. QA'nın 1 mm'lik z-fighting eşiğine
    takılıyorlar; oyunda (reversed-Z derinlik) titreme görülmedi.

## Kullanıcı düzeltmesi
- Pantolonun yanlarındaki sarı/turuncu yan dikiş çizgileri tamamen kaldırıldı.
- Cep, fermuar ve arka bel dikişleri kumaşla aynı tonda (koyu indigo) yapıldı. Artık çizgi olarak değil,
  yalnızca hafif kabartma olarak görünüyorlar.

- "Pantolonu biraz bollaştır": kot belde oturuyor; kalçadan aşağı gevşiyor ve dizden aşağı düz paçaya açılıyor.
  - Kumaş payı: bel 5.5 mm, uyluk 14 mm, baldır ve paça 30 mm'ye kadar.
  - Kumaş 9 tur yumuşatıldı, kas hatları artık görünmüyor.

## Bilinen sınırlamalar
- Saç, tutam tabanlı ve stilize bir model; gerçek tel tel saç değil.
- Sol kulak memesinin altında küçük, saç renginde bir parça görünüyor. Kaynağı henüz bulunamadı.
- GLB, taban paketin 2048² dokularını içinde taşıdığı için ~21 MB.
