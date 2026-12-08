"""Gox simgesi: siyah zemin, beyaz G.
Kullanım: python3 make_icons.py <android/app/src/main/res>
Aynı geometri lib/logo.dart içinde de kullanılıyor.
"""
import os
import sys

from PIL import Image, ImageDraw

REF = 1024          # tasarım referans boyutu
R = 0.30 * REF     # G yarıçapı
W = 0.12 * REF     # çizgi kalınlığı
K = 2              # süper örnekleme (pürüzsüz kenar)
DENS = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}


def draw_g(size, fg=(255, 255, 255, 255), bg=(0, 0, 0, 255)):
    n = size * K
    f = n / REF
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, n - 1, n - 1], radius=int(n * 0.22), fill=bg)
    c = n / 2
    r = R * f
    w = W * f
    box = [c - r - w / 2, c - r - w / 2, c + r + w / 2, c + r + w / 2]
    # 0°'den 330°'ye (saat yönünde): sağ üstte açıklık kalır
    d.arc(box, start=0, end=330, fill=fg, width=int(w))
    d.rectangle([c, c - w / 2, c + r + w / 2, c + w / 2], fill=fg)
    return img.resize((size, size), Image.LANCZOS)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "icon_preview"
    os.makedirs(out, exist_ok=True)
    draw_g(1024).save(os.path.join(out, "preview_1024.png"))
    for name, px in DENS.items():
        folder = os.path.join(out, f"mipmap-{name}")
        os.makedirs(folder, exist_ok=True)
        draw_g(px).save(os.path.join(folder, "ic_launcher.png"))
    print("Gox simgesi hazır:", out)


main()
