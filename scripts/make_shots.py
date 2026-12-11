# Builds the App Store screenshots (2880x1800) from the raw panel captures in docs/screenshots/raw.
# Usage: python3 scripts/make_shots.py   (needs Pillow)
from PIL import Image, ImageDraw, ImageFilter, ImageFont
import os
W, H = 2880, 1800
ROOT = os.path.join(os.path.dirname(__file__), "..", "docs", "screenshots")
FONT = "/System/Library/Fonts/AppleSDGothicNeo.ttc"
ICON = os.path.join(os.path.dirname(__file__), "..", "MicControl", "Assets.xcassets", "AppIcon.appiconset", "icon_512.png")

COPY = {
    "ko": [("main", None, "마이크 소리,\n메뉴 막대에서 바로", "게인과 음소거, 실시간 레벨 미터까지\n한 곳에서 맞춰요"),
           ("unlinked", None, "왼쪽과 오른쪽을\n따로, 세밀하게", "스테레오 마이크의 채널마다\ndB 단위로 정확하게"),
           ("main", (455, 1035), "지연 없는\n직접 모니터", "내 목소리를 마이크 안에서\n헤드폰으로 바로 보내요")],
    "en-US": [("main", None, "Your mic,\nright in the menu bar", "Gain, mute and live levels,\nall in one place"),
              ("unlinked", None, "Left and right,\ndown to the decibel", "Fine-tune each channel\nof a stereo mic"),
              ("main", (455, 1035), "Hear yourself\nwith zero delay", "Direct monitoring happens\ninside the mic itself")],
}

def font(size, bold=True):
    return ImageFont.truetype(FONT, size, index=6 if bold else 0)  # 6 = Bold, 0 = Regular

def background():
    img = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(img)
    top, bot = (64, 132, 255), (24, 36, 104)
    for y in range(H):
        t = y / H
        d.line([(0, y), (W, y)], fill=tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3)))
    return img

def card(panel, height):
    panel = panel.convert("RGBA")
    scale = height / panel.height
    panel = panel.resize((int(panel.width * scale), height), Image.LANCZOS)
    mask = Image.new("L", panel.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, *panel.size], radius=48, fill=255)
    panel.putalpha(mask)
    return panel

for lang, shots in COPY.items():
    out = os.path.join(ROOT, "marketing", lang)
    os.makedirs(out, exist_ok=True)
    for n, (raw, crop, title, sub) in enumerate(shots, 1):
        panel = Image.open(os.path.join(ROOT, "raw", f"{lang}-{raw}.png"))
        panel = panel.crop((0, 70, panel.width, panel.height)) if crop is None else panel.crop((0, crop[0], panel.width, crop[1]))
        img = background()
        c = card(panel, 1520 if crop is None else 1000)
        x, y = W - c.width - 260, (H - c.height) // 2
        shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ImageDraw.Draw(shadow).rounded_rectangle([x, y + 30, x + c.width, y + c.height + 30], radius=48, fill=(0, 0, 0, 120))
        img = Image.alpha_composite(img.convert("RGBA"), shadow.filter(ImageFilter.GaussianBlur(40)))
        img.alpha_composite(c, (x, y))
        d = ImageDraw.Draw(img)
        icon = Image.open(ICON).convert("RGBA").resize((200, 200), Image.LANCZOS)
        img.alpha_composite(icon, (230, 470))
        d.multiline_text((260, 720), title, font=font(128), fill="white", spacing=28)
        d.multiline_text((264, 1080), sub, font=font(64, bold=False), fill=(220, 230, 255), spacing=22)
        name = ["01-menu-bar", "02-stereo", "03-direct-monitor"][n - 1]
        img.convert("RGB").save(os.path.join(out, f"{name}.png"))
        print(lang, name)
