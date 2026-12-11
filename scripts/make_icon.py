# Draws the 1024 px app icon. Usage: python3 scripts/make_icon.py icon_1024.png (needs Pillow)
import sys, math
from PIL import Image, ImageDraw, ImageFilter
S=4; N=1024*S
def s(v): return int(v*S)
img=Image.new("RGBA",(N,N),(0,0,0,0))
# shadow
sh=Image.new("RGBA",(N,N),(0,0,0,0)); d=ImageDraw.Draw(sh)
d.rounded_rectangle([s(100),s(112),s(924),s(936)],radius=s(185),fill=(0,0,0,110))
sh=sh.filter(ImageFilter.GaussianBlur(s(14))); img.alpha_composite(sh)
# gradient squircle
grad=Image.new("RGBA",(N,N)); gd=ImageDraw.Draw(grad)
top=(64,132,255); bot=(24,36,104)
for y in range(N):
    t=y/N; gd.line([(0,y),(N,y)],fill=tuple(int(top[i]+(bot[i]-top[i])*t) for i in range(3))+(255,))
mask=Image.new("L",(N,N),0); ImageDraw.Draw(mask).rounded_rectangle([s(100),s(100),s(924),s(924)],radius=s(185),fill=255)
img.paste(grad,(0,0),mask)
d=ImageDraw.Draw(img)
cx=512
# level arc (gauge) around mic
R=300; box=[s(cx-R),s(470-R),s(cx+R),s(470+R)]
ov=Image.new("RGBA",(N,N),(0,0,0,0)); od=ImageDraw.Draw(ov)
od.arc(box,start=135,end=405,fill=(255,255,255,55),width=s(34))
_rr=R-17
for _a in (135,405):
    _x=cx+_rr*math.cos(math.radians(_a)); _y=470+_rr*math.sin(math.radians(_a))
    od.ellipse([s(_x-17),s(_y-17),s(_x+17),s(_y+17)],fill=(255,255,255,55))
img.alpha_composite(ov); d=ImageDraw.Draw(img)
d.arc(box,start=135,end=300,fill=(120,230,255,255),width=s(34))
# round caps
import math
for a,c in [(135,(120,230,255,255)),(300,(120,230,255,255)),(405,(255,255,255,45))]:
    x=cx+R*math.cos(math.radians(a))-0; y=470+R*math.sin(math.radians(a))
    # inner radius center line
    rr=R-17; x=cx+rr*math.cos(math.radians(a)); y=470+rr*math.sin(math.radians(a))
    if a!=405: d.ellipse([s(x-17),s(y-17),s(x+17),s(y+17)],fill=c)
# mic capsule
W=210;H=330;top_y=300
d.rounded_rectangle([s(cx-W/2),s(top_y),s(cx+W/2),s(top_y+H)],radius=s(W/2),fill=(255,255,255,255))
# grille slits
for i in range(5):
    y=top_y+70+i*38; w=W*0.52
    d.rounded_rectangle([s(cx-w/2),s(y),s(cx+w/2),s(y+14)],radius=s(7),fill=(70,120,230,255))
# yoke
yk=[cx-150,top_y+120,cx+150,top_y+H+70]
d.arc([s(v) for v in yk],start=0,end=180,fill=(255,255,255,255),width=s(30))
for _x in (yk[0]+15, yk[2]-15):
    _y=(yk[1]+yk[3])/2
    d.ellipse([s(_x-15),s(_y-15),s(_x+15),s(_y+15)],fill=(255,255,255,255))
# stem and base
d.rounded_rectangle([s(cx-15),s(top_y+H+60),s(cx+15),s(780)],radius=s(10),fill=(255,255,255,255))
d.rounded_rectangle([s(cx-130),s(768),s(cx+130),s(804)],radius=s(18),fill=(255,255,255,255))
img=img.resize((1024,1024),Image.LANCZOS)
img.save(sys.argv[1])
