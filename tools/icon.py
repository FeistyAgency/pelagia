import sys,subprocess,os
from PIL import Image,ImageDraw,ImageFilter
s=Image.open(sys.argv[1]).convert("RGB"); n=min(s.size); s=s.crop((0,s.height-n,n,s.height)).resize((824*2,824*2),Image.LANCZOS)
m=Image.new("L",s.size,0); ImageDraw.Draw(m).rounded_rectangle((0,0,s.width-1,s.height-1),370,fill=255)
c=Image.new("RGBA",(2048,2048),(0,0,0,0)); sh=Image.new("L",c.size,0); sh.paste(m.point(lambda v:int(v*.32)),(200,220)); c.putalpha(sh.filter(ImageFilter.GaussianBlur(22))); c.paste(s,(200,200),m); c=c.resize((1024,1024),Image.LANCZOS)
d=sys.argv[2]+"/AppIcon.iconset"; os.makedirs(d,exist_ok=True)
for z in (16,32,128,256,512):
    c.resize((z,z),Image.LANCZOS).save(f"{d}/icon_{z}x{z}.png"); c.resize((2*z,2*z),Image.LANCZOS).save(f"{d}/icon_{z}x{z}@2x.png")
subprocess.check_call(["iconutil","-c","icns",d,"-o",sys.argv[3]])
