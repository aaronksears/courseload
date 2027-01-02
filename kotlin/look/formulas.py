# Cuts the STIX Two fonts (SIL Open Font License, from any Mac) down to what formulas use.
# python3 kotlin/look/formulas.py "$PWD" <a venv with fonttools>
import re,subprocess,sys,pathlib,tempfile
T=tempfile.mkdtemp()
root,venv=sys.argv[1:3]; src='/System/Library/Fonts/Supplemental/'; out=root+'/kotlin/look/fonts/'
kt=pathlib.Path(root+'/kotlin/core/src/main/kotlin/com/aaronksears/courseload/core/MathText.kt').read_text()
chars={c for c in kt if ord(c)>126}|{chr(c) for c in range(32,127)}|{chr(c) for c in range(0xA1,0x180)}|{chr(0x1D434+i) for i in range(52)}|{chr(c) for c in range(0x391,0x3CA)}
def cut(f,to,c): subprocess.run([venv+'/bin/pyftsubset',f,'--unicodes='+','.join('U+%X'%ord(x) for x in sorted(c)),'--layout-features=kern','--no-hinting',f'--output-file={out}{to}'],check=True)
cut(src+'STIXTwoMath.otf','math0.otf',chars)
subprocess.run([venv+'/bin/fonttools','varLib.instancer',src+'STIXTwoText.ttf','wght=700','-o',T+'/stix-bold.ttf'],check=True,capture_output=True)
cut(T+'/stix-bold.ttf','math1.ttf',{c for c in chars if ord(c)<0x400})
ofl=pathlib.Path(out+'Inter-LICENSE.txt').read_text().split('\n',1)[1]
pathlib.Path(out+'STIXTwo-LICENSE.txt').write_text('Copyright 2001-2021 The STIX Fonts Project Authors (https://github.com/stipub/stixfonts)\n'+ofl)
