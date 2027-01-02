package com.aaronksears.courseload.look

// From ios/Glass/film.metal by hand, for Skia (Android 13 and later, and Windows). Change both together.
// u[0]: width, height, seconds. u[1]: color, softness, dark, grain. u[2]: opacity, grain size, taller than wide, one pixel. u[3]: paper. u[4] on: five shapes. u[9] on: eight film colors.

private const val NOISE = """
float h1(float2 p){float3 q=fract(float3(p.xyx)*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
float2 h2(float2 p){return float2(h1(p),h1(p+71.7));}
float grad(float2 i,float2 f,float2 o){return dot(h2(i+o)*2.-1.,f-o);}
float ns(float2 p){float2 i=floor(p); float2 f=p-i; float2 w=f*f*f*(f*(f*6.-15.)+10.); float2 e=float2(1,0);
return .5+.72*mix(mix(grad(i,f,e.yy),grad(i,f,e.xy),w.x),mix(grad(i,f,e.yx),grad(i,f,e.xx),w.x),w.y);}
float lum(float3 v){float3 l=mix(v/12.92,pow((v+.055)/1.055,float3(2.4)),step(.04045,v));return dot(l,float3(.2126,.7152,.0722));}
"""
/** The film colors from the outside of a shape to its middle, and the same inside out. */
private const val EDGES = """
float smn(float a,float b,float k){float h=clamp(.5+.5*(b-a)/k,0.,1.);return mix(b,a,h)-k*h*(1.-h);}
float3 ramp(float x){float w=mix(.55,1.35,u[1].y);
float3 k=mix(u[9].xyz,u[10].xyz,smoothstep(-.20*w,-.035*w,x));k=mix(k,u[11].xyz,smoothstep(-.055*w,.030*w,x));k=mix(k,u[12].xyz,smoothstep(.015*w,.090*w,x));
k=mix(k,u[13].xyz,smoothstep(.10,.22,x));k=mix(k,u[14].xyz,smoothstep(.17,.32,x));k=mix(k,u[15].xyz,smoothstep(.29,.52,x));return mix(k,u[16].xyz,smoothstep(.55,1.05,x));}
"""
private const val INSIDE = """
float3 rampIn(float x){float w=mix(.6,1.3,u[1].y);
float3 k=mix(u[9].xyz,u[10].xyz,smoothstep(-.26*w,-.04,x));k=mix(k,u[16].xyz,smoothstep(-.08*w,.12,x));k=mix(k,u[15].xyz,smoothstep(.08,.24,x));
k=mix(k,u[14].xyz,smoothstep(.20,.38,x));k=mix(k,u[13].xyz,smoothstep(.36,.52,x));k=mix(k,u[11].xyz,smoothstep(.47,.62,x)*.85);return mix(k,u[12].xyz,smoothstep(.58,.80,x));}
"""
private val scenes = mapOf(
    Backdrop.EDGE to """
float3 edgeS(float2 p,float asp){
if(u[2].z>.5)p.y=-p.y-.10;
float a=p.x-asp*.085-.30*p.y+.05*sin(p.y*3.1+u[0].z*.05)-.02*sin(u[0].z*.037),b=p.y+.24-.07*sin(p.x*2.3+.6+u[0].z*.043)-.05*p.x;
float d=smn(a,b*1.05,.46)+.05;d/=.55+1.25*ns(float2(p.x*1.15+u[0].z*.012,p.y*1.15-3.));return ramp(d);}
float3 scene(float2 p,float wide){return edgeS(p,wide);}
""",
    Backdrop.BEND to """
float3 bend(float2 p,float asp){
if(u[2].z>.5)p.y+=.16;
float al=p.x*.80+p.y*.60,d=p.x*.60-p.y*.80-.13*asp-.02;
d+=.115*sin(al*3.3+.5+u[0].z*.035)+.05*sin(al*1.6-u[0].z*.028);d/=.75+.9*ns(float2(al*1.2+u[0].z*.01,2.));return ramp(d);}
float3 scene(float2 p,float wide){return bend(p,wide);}
""",
    Backdrop.COVE to """
float3 cove(float2 p,float asp){
float a=-p.x-.02*asp+.05*sin(p.y*3.+u[0].z*.045)+.22*p.y,b=-p.y-.06+.05*sin(p.x*2.4+u[0].z*.038);
float d=smn(a,b,.40)+.07;d/=.6+1.1*ns(float2(p.x*1.1+5.,p.y*1.1+u[0].z*.012));return ramp(d);}
float3 scene(float2 p,float wide){return cove(p,wide);}
""",
    Backdrop.RISE to """
float3 rise(float2 p,float asp){
float2 m=float2(.16*asp+.05*sin(u[0].z*.03),-1.30);float d=1.30+.03*sin(u[0].z*.041)-length((p-m)*float2(.80,1.));
d+=.07*sin(p.x*1.7+u[0].z*.045)+.10*(ns(p*.8+u[0].z*.012)-.5);return ramp(d/(.6+1.1*ns(float2(p.x*1.1,4.+u[0].z*.012))));}
float3 scene(float2 p,float wide){return rise(p,wide);}
""",
    Backdrop.SWELL to """
float3 tide(float2 p,float asp){
float d=-.13-p.y+.10*sin(p.x*2.7+.9+u[0].z*.045)+.035*sin(p.x*5.1-u[0].z*.033);
d/=.62+.85*ns(float2(p.x*1.3+u[0].z*.012,9.));return ramp(d);}
float3 scene(float2 p,float wide){return tide(p,wide);}
""",
    Backdrop.DUNES to """
float3 dunes(float2 p,float asp){
float a=-.02-p.y+.10*sin(p.x*1.9+2.2+u[0].z*.034)+.10*p.x,b=-.30-p.y+.12*sin(p.x*2.5-1.1-u[0].z*.03)-.16*p.x;
float3 k=ramp(a/(.7+.6*ns(float2(p.x+u[0].z*.01,3.))));float w=mix(.55,1.35,u[1].y);
return mix(k,ramp(b/.8),smoothstep(-.055*w,-.005,b));}
float3 scene(float2 p,float wide){return dunes(p,wide);}
""",
    Backdrop.DRIFT to """
float bl(float2 p,float2 a,float2 r,float an){float2 d=p-a;float k=cos(an),n=sin(an);d=float2x2(float2(k,-n),float2(n,k))*d/r;float w=mix(.35,.85,u[1].y);return 1.-smoothstep(1.-w,1.+w*.75,length(d));}
float2 sway(float i){return .035*float2(sin(u[0].z*.05+i*2.),cos(u[0].z*.042+i*1.4));}
float3 drift(float2 p,float asp){
float2 q=p+.16*(float2(ns(p*1.1+u[0].z*.014),ns(p*1.1+7.-u[0].z*.012))-.5);float X=asp/1.6;float2 S=float2(X,1.);
if(u[1].z>.5){
float3 k=u[12].xyz;
k=mix(k,u[11].xyz*.75,bl(q,float2(-.52,-.02)*S+sway(1.),float2(.50,.30),-.5));
k=mix(k,mix(u[16].xyz,u[11].xyz,.45)*.72,bl(q,float2(-.20,-.50)*S+sway(2.),float2(.55,.22),.15)*.9);
k=mix(k,u[16].xyz*.80,bl(q,float2(.42,.42)*S+sway(3.),float2(.42,.26),-.35)*.95);
k=mix(k,u[14].xyz,bl(q,float2(.74,.20)*S+sway(4.),float2(.36,.21),-.45));
k=mix(k,u[15].xyz*.96,bl(q,float2(.34,-.08)*S+sway(5.),float2(.46,.17),.42));
k=mix(k,u[12].xyz,bl(q,float2(.72,-.42)*S+sway(6.),float2(.40,.27),.35));
return mix(k,u[12].xyz,.80*smoothstep(-.05,.42,p.y-.55*p.x/X-.10));}
float3 k=mix(u[10].xyz,u[9].xyz,smoothstep(-.25,.35,p.y-.25*p.x/X));
k=mix(k,mix(u[16].xyz,u[10].xyz,.25),bl(q,float2(.36,.36)*S+sway(1.),float2(.62,.34),-.25)*.95);
k=mix(k,u[15].xyz,bl(q,float2(.30,.02)*S+sway(3.),float2(.86,.26),.22));
k=mix(k,u[14].xyz,bl(q,float2(.80,.12)*S+sway(2.),float2(.52,.30),-.35)*.97);
k=mix(k,mix(u[11].xyz,u[16].xyz,.30),bl(q,float2(-.40,-.52)*S+sway(4.),float2(.86,.26),.10)*.92);
k=mix(k,u[11].xyz,bl(q,float2(-.02,-.60)*S+sway(6.),float2(.62,.22),.16)*.9);
k=mix(k,u[12].xyz,bl(q,float2(.62,-.60)*S+sway(5.),float2(.74,.27),.22));
return k;}
float3 scene(float2 p,float wide){return drift(p,wide);}
""",
    Backdrop.FLARE to """
float3 ember(float2 p,float asp){
float2 m=float2(.47*asp,-.56)+.03*float2(sin(u[0].z*.04),cos(u[0].z*.033));float2 q=p-m;q+=.10*(float2(ns(p*1.2+u[0].z*.012),ns(p*1.2+9.-u[0].z*.01))-.5);
return rampIn((.80+.05*sin(atan(q.y,q.x)*3.+u[0].z*.03)-length(q*float2(.78,1.)))*1.08);}
float3 scene(float2 p,float wide){return ember(p,wide);}
""",
    Backdrop.VEIL to """
float3 veil(float2 p,float asp){
float h=ns(float2(p.y*1.1+u[0].z*.014,1.))-.5,x=p.x/asp;
float d=x*1.05-.02+.34*h-.20*p.y+.05*sin(p.y*3.4+u[0].z*.04);
return rampIn(d*1.35);}
float3 scene(float2 p,float wide){return veil(p,wide);}
""",
    Backdrop.GLOW to """
float3 glow(float2 p){
float2 m=float2(.34+.07*sin(u[0].z*.031),-.62+.05*cos(u[0].z*.04));p+=.10*(float2(ns(p*.9+u[0].z*.012),ns(p*.9+6.-u[0].z*.01))-.5);
float d=length((p-m)*float2(.62,1.)),w=mix(.75,1.25,u[1].y);
float a=exp(-pow(d/(.98*w),3.)),b=exp(-pow(d/(.62*w),2.6)),e=exp(-pow(d/(.36*w),2.));
if(u[1].z>.5)return u[3].xyz*.8+u[4].xyz*a*.85+mix(u[8].xyz,u[5].xyz,b)*b*1.1+(u[5].xyz*1.6+.05)*e;
float3 k=mix(u[3].xyz,u[4].xyz,a*.95);k=mix(k,u[8].xyz,smoothstep(.05,.45,b));k=mix(k,u[5].xyz,smoothstep(.35,.85,b));return mix(k,mix(u[5].xyz,float3(1),.70),e);}
float3 scene(float2 p,float wide){return glow(p);}
""",
    Backdrop.PRISM to """
float3 prism(float2 p){
float3 k=mix(u[3].xyz,mix(u[8].xyz,u[4].xyz,smoothstep(.3,.7,ns(p*.6+float2(2.,u[0].z*.01)))),u[1].z>.5?.45:.62);if(u[1].z>.5)k*=.8;
for(int j=0;j<3;j++){float jf=float(j);
float a=.50+.36*jf+.05*sin(u[0].z*.03+jf);float2 q=float2x2(float2(cos(a),-sin(a)),float2(sin(a),cos(a)))*(p-float2(-.50+.55*jf,.16-.2*jf));
float bend=.62*(ns(float2(q.x*.8+jf*5.,u[0].z*.025))-.5)+.30*q.x*q.x*(mod(jf,2.)*2.-1.);
float wide=mix(.13,.24,u[1].y)*(.75+.7*ns(float2(q.x*1.2,jf))),x=(q.y-bend)/wide;
float fade=smoothstep(.12,.6,ns(float2(q.x*.95+jf*9.,3.+u[0].z*.03)))*exp(-q.x*q.x*.45);
float3 hue=mix(u[6].xyz,u[5].xyz,smoothstep(.1,.9,x));hue=mix(hue,u[8].xyz,smoothstep(.8,1.8,x));hue=mix(hue,u[4].xyz,smoothstep(1.7,2.7,x));
float cov=smoothstep(-.55,.35,x)*(1.-smoothstep(1.7,3.6,x))*fade;
float core=exp(-pow(abs(x+.02)/mix(.16,.42,u[1].y),2.))*fade;
if(u[1].z>.5)k=mix(k,hue*1.05,cov*.8)+(hue*1.2+.05)*core*.8;
else k=mix(mix(k,hue,cov*.92),float3(1),core*.85);}
return k;}
float3 scene(float2 p,float wide){return prism(p);}
""",
    Backdrop.MAP to """
float height(float2 p){return ns(p*1.05+float2(u[0].z*.008,0.))+.42*(ns(p*2.1+float2(5.,-u[0].z*.010))-.5);}
float3 contours(float2 p){
float f=height(p); float v=f*15.; float g=length(float2(height(p+float2(u[2].w,0.))-f,height(p+float2(0.,u[2].w))-f))*15.+1e-5;
float d=abs(fract(v)-.5)/g,big=step(mod(floor(v),5.),.5),wd=mix(.55,1.6,u[1].y)*(1.+.7*big);
float ln=(1.-smoothstep(wd,wd+1.1,d))*(1.-smoothstep(.25,.75,g));
float3 hue=mix(u[4].xyz,u[8].xyz,smoothstep(.32,.55,f));hue=mix(hue,u[5].xyz,smoothstep(.55,.78,f));
float3 k=mix(u[3].xyz,hue,u[1].z>.5?.30:.34);if(u[1].z>.5)return k*.75+hue*ln*(1.1+.6*big);
return mix(k,hue*hue*.96,ln*(.62+.3*big));}
float3 scene(float2 p,float wide){return contours(p);}
""",
)

private const val START = """
half4 main(float2 at){
float2 p=float2(at.x-.5*u[0].x,.5*u[0].y-at.y)/u[0].y; float squeeze=u[2].z>.5?u[0].y/u[0].x*.72:1.; p*=squeeze;
float3 k=scene(p,u[0].x/u[0].y*squeeze); float gray=dot(k,float3(.3,.59,.11));
"""
/** Strong color, real black and grain. */
private const val FILM = START + """
k=clamp(mix(float3(gray),k,.35+u[1].x*1.3),0.,1.); k=mix(u[9].xyz,k,u[2].x);
float2 q=at*u[2].y; float y=dot(k,float3(.3,.59,.11)); float fiber=ns(q*.11)-.5+.6*(ns(q*float2(.03,.21))-.5); float2 c=floor(q);
float grain=(h1(c)+h1(c+17.3)+h1(c+41.9)-1.5)*.82;
return half4(half3(k+grain*u[1].w*.21*(.45+2.2*y*(1.-y))+fiber*u[1].w*.045),1.);}
"""
/** The paler three. The quietest words read at 4.5 to 1 anywhere on them. */
private const val PALE = START + """
k=u[1].x<.5?mix(mix(float3(gray),u[3].xyz,.35),k,u[1].x*1.5+.25):mix(float3(gray),k,1.+(u[1].x-.5)*.9); k=max(k,0.);
if(u[1].z<.5){k=min(k,1.); for(int i=0;i<3;i++){float l=lum(k); if(l<.545)k=mix(k,float3(1.),clamp((.545-l)/(1.-l)*1.1,0.,1.));}}
else{for(int i=0;i<3;i++){float l=lum(k); if(i==0)k*=pow(.066*(1.-exp(-13.5*l))/max(l,1e-4),1./2.2); else if(l>.066)k*=pow(.066/l,1./2.2);}}
return half4(half3(mix(u[3].xyz,k,u[2].x)+(h1(floor(at))-.5)*.012),1.);}
"""
/** An evening sky: two colors, two glows, and sometimes a moon with mist across it. u[4] on: top, bottom, each glow and its place, the moon, and points to pixels with the size. */
private const val SKY = """
float ease(float v){v=clamp(v,0.,1.);return 1.-v*v*(3.-2.*v);}
half4 main(float2 p){
float2 size=u[11].yz; float dark=u[1].z; float3 k=mix(u[4].xyz,u[5].xyz,p.y/size.y);
k=mix(k,u[6].xyz,u[6].w*ease(distance(p,u[7].xy)/u[7].z)); k=mix(k,u[8].xyz,u[8].w*ease(distance(p,u[9].xy)/u[9].z));
float4 m=u[10];
if(m.z>0.){float d=distance(p,m.xy); float r=m.z;
k=mix(k,dark>.5?float3(1.,.851,.627):float3(1.),(dark>.5?.333:.667)*(1.-clamp((d/r-.6)/3.4,0.,1.)));
float face=clamp(distance(p,m.xy-.3*r)/(r*1.3),0.,1.);
float3 moon=dark>.5?mix(float3(1.,.953,.855),float3(.973,.851,.659),face):mix(float3(1.),float3(.953,.902,.949),face);
k=mix(k,moon,1.-smoothstep(r*.95,r*1.02,d));
for(int i=0;i<4;i++){float n=float(i); float w=size.x*(.34+.1*n)/1.4;
float2 q=p-float2(size.x*(.72+.09*n)+sin(u[0].z*.04+n*2.)*60.*u[11].x,m.y+r*(.5+n*.75));
k=mix(k,dark>.5?float3(.478,.345,.659):float3(1.),.30*max(0.,1.-length(q/float2(w,w*.07))));}}
return half4(half3(mix(u[3].xyz,k,u[2].x)+(h1(floor(p))-.5)*.012),1.);}
"""

/** The program that draws a background. */
internal fun source(b: Backdrop) = "uniform float4 u[17];\n" + NOISE + if (b.sky != null) SKY else (when (b) { Backdrop.FLARE, Backdrop.VEIL -> INSIDE; Backdrop.GLOW, Backdrop.PRISM, Backdrop.MAP -> ""; else -> EDGES }) + scenes.getValue(b) + if (b.film) FILM else PALE
