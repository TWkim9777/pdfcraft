import sys
from PIL import Image, ImageDraw, ImageFont
FONT="/usr/share/fonts/opentype/inter/Inter-ExtraBold.otf"
RED=(206,17,38,255); OUT=(150,150,150,255); PAGE=(255,255,255,255); FOLD=(225,225,225,255); LINE=(205,205,205,255)

def draw(S, detail):
    k=4; N=S*k; u=N/1024.0
    im=Image.new("RGBA",(N,N),(0,0,0,0)); d=ImageDraw.Draw(im)
    L,T,R,B=int(200*u),int(70*u),int(830*u),int(954*u); f=int(200*u)
    ow=max(int((26 if detail else 40)*u),k)
    # shadow
    sh=Image.new("RGBA",(N,N),(0,0,0,0)); sd=ImageDraw.Draw(sh)
    o=int(18*u); sd.polygon([(L+o,T+o),(R-f+o,T+o),(R+o,T+f+o),(R+o,B+o),(L+o,B+o)],fill=(0,0,0,45))
    im=Image.alpha_composite(im,sh); d=ImageDraw.Draw(im)
    poly=[(L,T),(R-f,T),(R,T+f),(R,B),(L,B)]
    d.polygon(poly,fill=PAGE); d.line(poly+[poly[0]],fill=OUT,width=ow,joint="curve")
    d.polygon([(R-f,T),(R-f,T+f),(R,T+f)],fill=FOLD); d.line([(R-f,T),(R-f,T+f),(R,T+f)],fill=OUT,width=ow,joint="curve")
    if detail:
        for i,y in enumerate((270,350,430)):
            x2=600 if i!=2 else 520
            d.rounded_rectangle([int(300*u),int((y-16)*u),int(x2*u),int((y+16)*u)],radius=int(16*u),fill=LINE)
    bl,bt,br,bb=int(110*u),int(540*u),int(770*u),int(830*u)
    if not detail: bt,bb=int(470*u),int(840*u)
    d.rounded_rectangle([bl,bt,br,bb],radius=int(46*u),fill=RED)
    if S>=32:
        # fit text
        target_h=(bb-bt)*0.62; size=int(target_h*1.3)
        while True:
            fn=ImageFont.truetype(FONT,size); bx=d.textbbox((0,0),"PDF",font=fn)
            if bx[3]-bx[1]<=target_h and bx[2]-bx[0]<=(br-bl)*0.82: break
            size-=2
        w,h=bx[2]-bx[0],bx[3]-bx[1]
        d.text(((bl+br)/2-w/2-bx[0],(bt+bb)/2-h/2-bx[1]),"PDF",font=fn,fill=(255,255,255,255))
    else:
        # tiny: white bar hint
        d.rounded_rectangle([int(230*u),int(620*u),int(650*u),int(690*u)],radius=int(30*u),fill=(255,255,255,255))
    return im.resize((S,S),Image.LANCZOS)

def render(S): return draw(S, S>=48)

if __name__=="__main__":
    out=sys.argv[1]
    import os
    os.makedirs(out,exist_ok=True)
    sizes=[16,20,24,32,40,48,64,128,256,512,1024]
    imgs={s:render(s) for s in sizes}
    for s,im in imgs.items(): im.save(f"{out}/icon-{s}.png")
    ico=[16,20,24,32,40,48,64,128,256]
    imgs[256].save(f"{out}/pdfcraft.ico",format="ICO",sizes=[(s,s) for s in ico],append_images=[imgs[s] for s in ico if s!=256])
    # preview sheet
    sheet=Image.new("RGBA",(1500,560),(240,240,240,255)); x=10
    for s in [16,24,32,48,64,128,256]:
        sheet.alpha_composite(imgs[s],(x,10)); x+=s+20
    dk=Image.new("RGBA",(1500,280),(40,40,40,255)); x=10
    for s in [16,24,32,48,64,128,256]:
        dk.alpha_composite(imgs[s],(x,10)); x+=s+20
    sheet.alpha_composite(dk,(0,280)); sheet.save(f"{out}/preview.png")
