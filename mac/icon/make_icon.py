#!/usr/bin/env python3
"""The DJ Mantra Mac icon, made ONCE on 11.12.2026 from Marko's picture of the turntable of the interface (colours sampled from
it). Marko: "icon will stay like this" even when the interface changes; and "without this position line at the top".
Output icon/icon_1024.png is committed and used by build.sh as it is; do not run again unless Marko asks for a new icon."""
from PIL import Image, ImageDraw, ImageFont
K=4; S=1024*K
def c(h): return ((h>>16)&255,(h>>8)&255,h&255)
NAVY=0x161C3B; RING=0x5F542B; LABEL=0xE4C55E
img=Image.new("RGBA",(S,S),(0,0,0,0))
mask=Image.new("L",(S,S),0); ImageDraw.Draw(mask).rounded_rectangle([100*K,100*K,924*K,924*K],radius=185*K,fill=255)
tile=Image.new("RGBA",(S,S),c(NAVY)+(255,))
img.paste(tile,(0,0),mask)
d=ImageDraw.Draw(img); cx=cy=S//2
def circle(r,**kw): d.ellipse([cx-r,cy-r,cx+r,cy+r],**kw)
R=int(375*K)                       # the platter fills the tile, as in the interface
disc=Image.new("RGBA",(S,S),(0,0,0,0)); dd=ImageDraw.Draw(disc)
for i in range(160):
    r=int(R*(1-i/160)); v=int(16+(31-16)*(1-i/160)**1.2)   # #101111 at the rim, #1e1e1f towards the middle
    dd.ellipse([cx-r,cy-r,cx+r,cy+r],fill=(v,v,v+1,255))
img.alpha_composite(disc)
gr=Image.new("RGBA",(S,S),(0,0,0,0)); gd=ImageDraw.Draw(gr)
for i in range(9):                                                                     # faint grooves (blended, not painted)
    rr=int(R*(0.36+0.07*i)); gd.ellipse([cx-rr,cy-rr,cx+rr,cy+rr],outline=(255,255,255,10),width=2*K)
img.alpha_composite(gr); d=ImageDraw.Draw(img)
circle(R,outline=c(RING)+(255,),width=int(R*0.028))                                   # the thin muted-gold ring
r=int(R*0.305); circle(r,fill=c(LABEL)+(255,))                                         # the centre label
# the letter A (black, heavy) and the folder glyph under it
font=None
for f in ["/System/Library/Fonts/SFNSRounded.ttf","/System/Library/Fonts/Helvetica.ttc","/System/Library/Fonts/SFNS.ttf"]:
    try: font=ImageFont.truetype(f,int(r*0.82)); break
    except Exception: pass
try: font.set_variation_by_name("Black")
except Exception: pass
d.text((cx,cy-r*0.20),"A",font=font,fill=(8,8,8,255),anchor="mm")
fw=r*0.50; fh=r*0.36; fy=cy+r*0.42; ink=(36,32,16,255); lw=int(r*0.06)
x0,x1,y0,y1=cx-fw/2,cx+fw/2,fy-fh/2,fy+fh/2
tab=fh*0.22
d.line([(x0,y1),(x0,y0),(x0+fw*0.38,y0),(x0+fw*0.48,y0+tab),(x1,y0+tab),(x1,y1),(x0,y1)],fill=ink,width=lw,joint="curve")
img.resize((1024,1024),Image.LANCZOS).save("icon/icon_1024.png")
