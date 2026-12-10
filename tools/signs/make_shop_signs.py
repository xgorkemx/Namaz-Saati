#!/usr/bin/env python3
"""Generate the Turkish shop-sign atlas used by osm_facade.gdshader.

Every shop bay of an OSM building draws one board from this atlas on its
sign band (0.65 m tall, ~3 m wide). The names are generic Turkish shop names
(trade + a common first/family name or place word); no real brand, chain or
existing business is depicted.

Fonts are the system fonts of a Debian/Ubuntu install (only rendered into the
PNG, not shipped):
  * Inter (SIL Open Font License 1.1)        fonts-inter
  * DejaVu Sans/Serif (Bitstream Vera licence, permissive) fonts-dejavu-core
  * Liberation Sans/Serif (SIL OFL 1.1)      fonts-liberation2

Usage:  python3 tools/signs/make_shop_signs.py [out.png]
Output: assets/textures/signs/shop_signs_tr.png, 2048x2048, 4 columns x 16
rows of 512x128 boards (index = row * 4 + column, 64 boards).
"""
import random
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

TILE_W, TILE_H = 512, 128
COLS, ROWS = 4, 16

FONTS = {
    "inter_black": "/usr/share/fonts/opentype/inter/Inter-Black.otf",
    "inter_bold": "/usr/share/fonts/opentype/inter/Inter-Bold.otf",
    "inter_xb": "/usr/share/fonts/opentype/inter/InterDisplay-ExtraBold.otf",
    "dejavu_bold": "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "dejavu_serif": "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf",
    "lib_sans": "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    "lib_serif": "/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf",
}

# style: (background, text, accent, font, sub-text colour)
STYLES = {
    "eczane": ((246, 244, 240), (200, 22, 30), (200, 22, 30), "inter_black", (90, 90, 90)),
    "red": ((186, 24, 27), (255, 255, 255), (250, 210, 60), "inter_black", (255, 226, 150)),
    "blue": ((22, 62, 140), (255, 255, 255), (250, 200, 40), "inter_xb", (220, 230, 255)),
    "green": ((24, 110, 52), (255, 255, 255), (250, 220, 70), "dejavu_bold", (230, 245, 200)),
    "yellow": ((250, 204, 30), (190, 20, 24), (30, 30, 30), "inter_black", (40, 40, 40)),
    "gold": ((18, 18, 20), (226, 182, 82), (226, 182, 82), "lib_serif", (200, 170, 110)),
    "cream": ((236, 226, 200), (96, 46, 24), (150, 30, 30), "dejavu_serif", (110, 70, 40)),
    "white_blue": ((248, 248, 248), (20, 70, 160), (20, 70, 160), "inter_xb", (80, 80, 90)),
    "black": ((24, 24, 26), (245, 245, 245), (200, 40, 40), "lib_sans", (190, 190, 190)),
    "orange": ((226, 110, 20), (255, 255, 255), (40, 40, 40), "inter_black", (255, 236, 210)),
    "maroon": ((110, 22, 34), (246, 230, 200), (210, 170, 90), "lib_serif", (230, 200, 160)),
    "teal": ((0, 118, 122), (255, 255, 255), (255, 255, 255), "inter_bold", (210, 240, 240)),
}

# (main name, second line or "", style). Generic names only.
SIGNS = [
    ("YILMAZ BAKKALİYE", "TOPTAN & PERAKENDE", "blue"),
    ("MERKEZ ECZANESİ", "", "eczane"),
    ("LEZZET DÖNER", "PAKET SERVİSİMİZ VARDIR", "red"),
    ("ALTIN KUYUMCULUK", "22 AYAR • BİLEZİK • ÇEYREK", "gold"),
    ("ŞEN MANAV", "TAZE MEYVE SEBZE", "green"),
    ("KARDEŞLER KASAP", "DANA • KUZU • TAVUK", "red"),
    ("ÇINAR FIRINI", "SICAK EKMEK • SİMİT • POĞAÇA", "cream"),
    ("BERBER CEMAL", "SAÇ • SAKAL • TIRAŞ", "black"),
    ("AYDIN KIRTASİYE", "FOTOKOPİ • KIRTASİYE • OYUNCAK", "blue"),
    ("BÜFE 34", "TOST • AYRAN • GAZETE", "yellow"),
    ("ESNAF LOKANTASI", "EV YEMEKLERİ", "cream"),
    ("DOĞAN NALBURİYE", "HIRDAVAT • BOYA • ELEKTRİK", "orange"),
    ("NİL KUAFÖR", "BAYAN • GELİN BAŞI", "white_blue"),
    ("YENİ OPTİK", "GÖZLÜK • LENS", "white_blue"),
    ("GALATA ECZANESİ", "", "eczane"),
    ("KÖFTECİ HASAN USTA", "1968'DEN BERİ", "red"),
    ("UMUT TUHAFİYE", "İÇ GİYİM • ÇORAP • NAKIŞ", "teal"),
    ("TERZİ KEMAL", "TADİLAT • DİKİM", "cream"),
    ("ÖZLEM PASTANESİ", "PASTA • BÖREK • KURABİYE", "maroon"),
    ("ÇAY OCAĞI", "", "red"),
    ("KARADENİZ PİDE SALONU", "KIYMALI • KUŞBAŞILI", "green"),
    ("BOĞAZİÇİ DÖVİZ", "ALTIN • DÖVİZ", "gold"),
    ("ASLAN ŞARKÜTERİ", "PEYNİR • ZEYTİN • PASTIRMA", "maroon"),
    ("TEKEL BAYİİ", "", "yellow"),
    ("BAHARATÇI MEHMET", "BAHARAT • KURUYEMİŞ • AKTAR", "green"),
    ("ÇAĞLAR ELEKTRİK", "AYDINLATMA • TESİSAT", "blue"),
    ("MUHALLEBİCİ", "SÜTLÜ TATLILAR • TAVUK GÖĞSÜ", "cream"),
    ("SARRAF ARİF", "", "gold"),
    ("GÜL ÇİÇEKÇİLİK", "ÇELENK • BUKET • SAKSI", "teal"),
    ("TELEFONCU ALİ", "TAMİR • AKSESUAR • HAT", "black"),
    ("ANADOLU LOKANTASI", "", "maroon"),
    ("KÜLTÜR KİTABEVİ", "SAHAF • KİTAP • DERGİ", "cream"),
    ("ŞİFA ECZANESİ", "", "eczane"),
    ("HALI & KİLİM", "EL DOKUMASI", "maroon"),
    ("ÇİNİ SERAMİK", "HEDİYELİK EŞYA", "teal"),
    ("AYAKKABICI SELİM", "TAMİR • BOYA • KÖSELE", "black"),
    ("ZÜCCACİYE", "ÇEYİZ • MUTFAK • HEDİYELİK", "blue"),
    ("KONAK OTEL", "", "maroon"),
    ("SAATÇİ NURİ", "SAAT • PİL • KAYIŞ", "gold"),
    ("EMLAK OFİSİ", "SATILIK • KİRALIK", "orange"),
    ("TOST DÜNYASI", "AYRAN • ÇAY • KAHVE", "yellow"),
    ("BALIKÇI RIZA", "GÜNLÜK TAZE BALIK", "white_blue"),
    ("KAHVECİ", "TÜRK KAHVESİ", "maroon"),
    ("LOKUM & BAKLAVA", "", "cream"),
    ("ANAHTARCI", "ÇİLİNGİR • KİLİT", "orange"),
    ("FOTOĞRAFÇI", "VESİKALIK • BASKI", "black"),
    ("HUZUR MARKET", "7/24 AÇIK", "blue"),
    ("DÜRÜMCÜ ADANALI", "", "red"),
    ("PERDE & DÖŞEME", "", "teal"),
    ("BEREKET KURUYEMİŞ", "LEBLEBİ • FISTIK • ÇEKİRDEK", "yellow"),
    ("AKSU KONFEKSİYON", "", "white_blue"),
    ("İSKENDER SALONU", "TEREYAĞLI", "red"),
    ("MOBİLYA DÜNYASI", "", "orange"),
    ("TURŞUCU", "TURŞU SUYU VARDIR", "green"),
    ("BOSTAN SÜTÇÜSÜ", "SÜT • YOĞURT • KAYMAK", "white_blue"),
    ("SİMİTÇİ", "", "yellow"),
    ("HAYAT ECZANESİ", "", "eczane"),
    ("ÖZTÜRK OTO YEDEK", "", "black"),
    ("NAR KAFE", "", "maroon"),
    ("GÜVEN SİGORTA", "", "blue"),
    ("ÇAMLICA PASAJI", "", "cream"),
    ("İPEK HABERDAŞERİ", "DÜĞME • FERMUAR • İPLİK", "teal"),
    ("KAYA BÖREKÇİSİ", "SU BÖREĞİ • KOL BÖREĞİ", "orange"),
    ("YILDIZ KUAFÖR", "ERKEK • BAYAN", "black"),
]
assert len(SIGNS) == COLS * ROWS, len(SIGNS)


def fit_font(draw, text, path, max_w, max_h):
    size = max_h
    while size > 8:
        font = ImageFont.truetype(path, size)
        x0, y0, x1, y1 = draw.textbbox((0, 0), text, font=font)
        if x1 - x0 <= max_w and y1 - y0 <= max_h:
            return font, (x0, y0, x1, y1)
        size -= 2
    font = ImageFont.truetype(path, size)
    return font, draw.textbbox((0, 0), text, font=font)


def draw_centered(draw, text, font, bbox, cx, cy, fill):
    x0, y0, x1, y1 = bbox
    draw.text((cx - (x0 + x1) / 2, cy - (y0 + y1) / 2), text, font=font, fill=fill)


def make_board(name, sub, style, rng):
    bg, fg, accent, font_key, sub_col = STYLES[style]
    img = Image.new("RGB", (TILE_W, TILE_H), bg)
    d = ImageDraw.Draw(img)
    # Light-box gradient: brighter in the middle, as the tubes behind the panel.
    for y in range(TILE_H):
        k = 1.0 - 0.07 * abs(y - TILE_H * 0.45) / (TILE_H * 0.5)
        d.line([(0, y), (TILE_W, y)], fill=tuple(int(c * k) for c in bg))

    left = 22
    if style == "eczane":
        # The red "E" pharmacy mark.
        d.rectangle([14, 16, 110, 112], fill=accent)
        f, bb = fit_font(d, "E", FONTS["inter_black"], 70, 72)
        draw_centered(d, "E", f, bb, 62, 64, (255, 255, 255))
        left = 124
    elif style in ("red", "yellow", "orange") and rng.random() < 0.5:
        # Two accent stripes.
        d.rectangle([0, 10, TILE_W, 14], fill=accent)
        d.rectangle([0, TILE_H - 15, TILE_W, TILE_H - 11], fill=accent)
    elif style in ("white_blue", "cream", "teal"):
        d.rectangle([0, TILE_H - 16, TILE_W, TILE_H - 11], fill=accent)

    right = TILE_W - 22
    has_sub = bool(sub)
    main_h = 62 if has_sub else 78
    main_cy = 50 if has_sub else 64
    font, bb = fit_font(d, name, FONTS[font_key], right - left, main_h)
    cx = (left + right) / 2
    # Slight drop shadow on dark boards.
    if sum(bg) < 300:
        draw_centered(d, name, font, bb, cx + 2, main_cy + 2, tuple(int(c * 0.4) for c in bg))
    draw_centered(d, name, font, bb, cx, main_cy, fg)
    if has_sub:
        sf, sbb = fit_font(d, sub, FONTS["inter_bold"], right - left, 19)
        draw_centered(d, sub, sf, sbb, cx, 97, sub_col)

    # Aluminium frame and a little weathering.
    d.rectangle([0, 0, TILE_W - 1, TILE_H - 1], outline=(150, 152, 156), width=5)
    d.rectangle([5, 5, TILE_W - 6, TILE_H - 6], outline=(70, 72, 76), width=1)
    noise = Image.effect_noise((TILE_W, TILE_H), 18).convert("RGB")
    img = Image.blend(img, noise, 0.03)
    grime = Image.new("L", (TILE_W, TILE_H), 0)
    gd = ImageDraw.Draw(grime)
    for y in range(TILE_H - 30, TILE_H):
        gd.line([(0, y), (TILE_W, y)], fill=int(70 * (y - (TILE_H - 30)) / 30))
    grime = grime.filter(ImageFilter.GaussianBlur(3))
    img = Image.composite(Image.new("RGB", img.size, (40, 36, 30)), img, grime)
    return img


def main():
    root = Path(__file__).resolve().parents[2]
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "assets/textures/signs/shop_signs_tr.png"
    rng = random.Random(1453)
    atlas = Image.new("RGB", (TILE_W * COLS, TILE_H * ROWS), (40, 40, 40))
    for i, (name, sub, style) in enumerate(SIGNS):
        board = make_board(name, sub, style, rng)
        atlas.paste(board, ((i % COLS) * TILE_W, (i // COLS) * TILE_H))
    out.parent.mkdir(parents=True, exist_ok=True)
    atlas.save(out, optimize=True)
    print(f"wrote {out} ({len(SIGNS)} boards)")


if __name__ == "__main__":
    main()
