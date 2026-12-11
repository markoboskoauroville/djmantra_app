#!/usr/bin/env python3
"""The DJ Mantra Mac icon, made ONCE on 11.12.2026 from the turntable of the interface (Marko: "icon will stay like this" even
when the interface changes). Output icon/icon_1024.png is committed and used by build.sh as it is; do not run this again
unless Marko asks for a new icon."""
from PIL import Image, ImageDraw, ImageFont
import math
K=4; S=1024*K
def c(h): return ((h>>16)&255,(h>>8)&255,h&255)
img=Image.new("RGBA",(S,S),(0,0,0,0))
tile=Image.new("RGBA",(S,S),(0,0,0,0)); g=ImageDraw.Draw(tile)
for y in range(S):
    t=y/S; col=tuple(int(a+(b-a)*t) for a,b in zip(c(0x151C3D),c(0x0B1026)))
    g.line([(0,y),(S,y)],fill=col+(255,))
mask=Image.new("L",(S,S),0); ImageDraw.Draw(mask).rounded_rectangle([100*K,100*K,924*K,924*K],radius=185*K,fill=255)
img.paste(tile,(0,0),mask)
d=ImageDraw.Draw(img); cx=cy=S//2
def circle(r,**kw): d.ellipse([cx-r,cy-r,cx+r,cy+r],**kw)
R=330*K
disc=Image.new("RGBA",(S,S),(0,0,0,0)); dd=ImageDraw.Draw(disc)
for i in range(120):
    r=int(R*(1-i/120)); v=int(14+(44-14)*(1-i/120)**1.4)
    dd.ellipse([cx-r,cy-r,cx+r,cy+r],fill=(v,v,v+2,255))
img.alpha_composite(disc)
for i in range(6): circle(int(R*(0.52+0.07*i)),outline=(255,255,255,14),width=2*K)
circle(R,outline=c(0xFFD54A)+(255,),width=20*K)
r=int(R*0.62); circle(r,fill=c(0xFFD54A)+(255,))
a=math.radians(-18)
d.line([(cx+math.sin(a)*R*0.78,cy-math.cos(a)*R*0.78),(cx+math.sin(a)*R*0.92,cy-math.cos(a)*R*0.92)],fill=(255,255,255,235),width=10*K)
for f in ["/System/Library/Fonts/SFNSRounded.ttf","/System/Library/Fonts/Helvetica.ttc","/System/Library/Fonts/SFNS.ttf"]:
    try: font=ImageFont.truetype(f,int(r*1.15)); break
    except Exception: font=None
try: font.set_variation_by_name("Black")
except Exception: pass
d.text((cx,cy+r*0.04),"A",font=font,fill=(11,16,38,255),anchor="mm")
img.resize((1024,1024),Image.LANCZOS).save("icon/icon_1024.png")
