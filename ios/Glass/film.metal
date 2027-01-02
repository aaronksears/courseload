// Design B's drawn backgrounds (Film.swift). film.metallib is made from this file with
//   bash mac/Resources/lens.sh
// and kept in the repo, so building the app doesn't need Apple's Metal tools.
#include <metal_stdlib>
using namespace metal;
#define mod(a, b) ((a) - (b) * floor((a) / (b)))

struct Spot { float4 at [[position]]; };
vertex Spot film_corner(uint i [[vertex_id]]) { return { float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1) }; }

// p runs from -0.5 to 0.5 up the window, and as far as the window is wide across it. t is in seconds.
struct Film {
    float t, amt, soft, dark, op;
    bool tall;
    float3 paper, c[5], g[8];

    float h1(float2 p){float3 q=fract(float3(p.xyx)*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
    float2 h2(float2 p){return float2(h1(p),h1(p+71.7));}
    float ns(float2 p){float2 i=floor(p),f=p-i,u=f*f*f*(f*(f*6.-15.)+10.);
     float2 e=float2(1,0);
#define G(o) dot(h2(i+o)*2.-1.,f-o)
     return .5+.72*mix(mix(G(e.yy),G(e.xy),u.x),mix(G(e.yx),G(e.xx),u.x),u.y);}
    float lum(float3 v){float3 l=mix(v/12.92,pow((v+.055)/1.055,float3(2.4)),step(.04045,v));return dot(l,float3(.2126,.7152,.0722));}
    // Prism: bright folds with their colors trailing off one side.
    float3 prism(float2 p){
     float3 k=mix(paper,mix(c[4],c[0],smoothstep(.3,.7,ns(p*.6+float2(2.,t*.01)))),dark>.5?.45:.62);if(dark>.5)k*=.8;
     for(int j=0;j<3;j++){float jf=float(j);
      float a=.50+.36*jf+.05*sin(t*.03+jf);float2 q=float2x2(float2(cos(a),-sin(a)),float2(sin(a),cos(a)))*(p-float2(-.50+.55*jf,.16-.2*jf));
      float bend=.62*(ns(float2(q.x*.8+jf*5.,t*.025))-.5)+.30*q.x*q.x*(mod(jf,2.)*2.-1.);
      float wide=mix(.13,.24,soft)*(.75+.7*ns(float2(q.x*1.2,jf))),x=(q.y-bend)/wide;
      float fade=smoothstep(.12,.6,ns(float2(q.x*.95+jf*9.,3.+t*.03)))*exp(-q.x*q.x*.45);
      // bright edge, then the colors trailing off one side of it, each melting into the next
      float3 hue=mix(c[2],c[1],smoothstep(.1,.9,x));hue=mix(hue,c[4],smoothstep(.8,1.8,x));hue=mix(hue,c[0],smoothstep(1.7,2.7,x));
      float cov=smoothstep(-.55,.35,x)*(1.-smoothstep(1.7,3.6,x))*fade;
      float core=exp(-pow(abs(x+.02)/mix(.16,.42,soft),2.))*fade;
      if(dark>.5)k=mix(k,hue*1.05,cov*.8)+(hue*1.2+.05)*core*.8;
      else k=mix(mix(k,hue,cov*.92),float3(1),core*.85);}
     return k;}
    // Glow: one light low on the page, and a lot of quiet.
    float3 glow(float2 p){
     float2 m=float2(.34+.07*sin(t*.031),-.62+.05*cos(t*.04));p+=.10*(float2(ns(p*.9+t*.012),ns(p*.9+6.-t*.01))-.5);
     float d=length((p-m)*float2(.62,1.)),w=mix(.75,1.25,soft);
     float a=exp(-pow(d/(.98*w),3.)),b=exp(-pow(d/(.62*w),2.6)),e=exp(-pow(d/(.36*w),2.));
     if(dark>.5)return paper*.8+c[0]*a*.85+mix(c[4],c[1],b)*b*1.1+(c[1]*1.6+.05)*e;
     float3 k=mix(paper,c[0],a*.95);k=mix(k,c[4],smoothstep(.05,.45,b));k=mix(k,c[1],smoothstep(.35,.85,b));return mix(k,mix(c[1],float3(1),.70),e);}
    // Map: thin height lines.
    float3 contours(float2 p){
     float f=ns(p*1.05+float2(t*.008,0.))+.42*(ns(p*2.1+float2(5.,-t*.010))-.5),v=f*15.,g=length(float2(dfdx(v),dfdy(v)))+1e-5;
     float d=abs(fract(v)-.5)/g,big=step(mod(floor(v),5.),.5),wd=mix(.55,1.6,soft)*(1.+.7*big);
     float ln=(1.-smoothstep(wd,wd+1.1,d))*smoothstep(.75,.25,g);
     float3 hue=mix(c[0],c[4],smoothstep(.32,.55,f));hue=mix(hue,c[1],smoothstep(.55,.78,f));
     float3 k=mix(paper,hue,dark>.5?.30:.34);if(dark>.5)return k*.75+hue*ln*(1.1+.6*big);
     return mix(k,hue*hue*.96,ln*(.62+.3*big));}
    // Two edges joined with a round corner.
    float smn(float a,float b,float k){float h=clamp(.5+.5*(b-a)/k,0.,1.);return mix(b,a,h)-k*h*(1.-h);}
    // The film colors from the outside of a shape to its middle. g: paper, halo, line, deep, ember, hot, core, far.
    float3 ramp(float x){float w=mix(.55,1.35,soft);
     float3 k=mix(g[0],g[1],smoothstep(-.20*w,-.035*w,x));k=mix(k,g[2],smoothstep(-.055*w,.030*w,x));k=mix(k,g[3],smoothstep(.015*w,.090*w,x));
     k=mix(k,g[4],smoothstep(.10,.22,x));k=mix(k,g[5],smoothstep(.17,.32,x));k=mix(k,g[6],smoothstep(.29,.52,x));return mix(k,g[7],smoothstep(.55,1.05,x));}
    // The same, inside out: color first, dark last.
    float3 rampIn(float x){float w=mix(.6,1.3,soft);
     float3 k=mix(g[0],g[1],smoothstep(-.26*w,-.04,x));k=mix(k,g[7],smoothstep(-.08*w,.12,x));k=mix(k,g[6],smoothstep(.08,.24,x));
     k=mix(k,g[5],smoothstep(.20,.38,x));k=mix(k,g[4],smoothstep(.36,.52,x));k=mix(k,g[2],smoothstep(.47,.62,x)*.85);return mix(k,g[3],smoothstep(.58,.80,x));}
    float3 edgeS(float2 p,float asp){
     if(tall)p.y=-p.y-.10;
     float a=p.x-asp*.085-.30*p.y+.05*sin(p.y*3.1+t*.05)-.02*sin(t*.037),b=p.y+.24-.07*sin(p.x*2.3+.6+t*.043)-.05*p.x;
     float d=smn(a,b*1.05,.46)+.05;d/=.55+1.25*ns(float2(p.x*1.15+t*.012,p.y*1.15-3.));return ramp(d);}
    float3 bend(float2 p,float asp){
     if(tall)p.y+=.16;
     float al=p.x*.80+p.y*.60,d=p.x*.60-p.y*.80-.13*asp-.02;
     d+=.115*sin(al*3.3+.5+t*.035)+.05*sin(al*1.6-t*.028);d/=.75+.9*ns(float2(al*1.2+t*.01,2.));return ramp(d);}
    float3 cove(float2 p,float asp){
     float a=-p.x-.02*asp+.05*sin(p.y*3.+t*.045)+.22*p.y,b=-p.y-.06+.05*sin(p.x*2.4+t*.038);
     float d=smn(a,b,.40)+.07;d/=.6+1.1*ns(float2(p.x*1.1+5.,p.y*1.1+t*.012));return ramp(d);}
    float3 rise(float2 p,float asp){
     float2 m=float2(.16*asp+.05*sin(t*.03),-1.30);float d=1.30+.03*sin(t*.041)-length((p-m)*float2(.80,1.));
     d+=.07*sin(p.x*1.7+t*.045)+.10*(ns(p*.8+t*.012)-.5);return ramp(d/(.6+1.1*ns(float2(p.x*1.1,4.+t*.012))));}
    float3 tide(float2 p,float asp){
     float d=-.13-p.y+.10*sin(p.x*2.7+.9+t*.045)+.035*sin(p.x*5.1-t*.033);
     d/=.62+.85*ns(float2(p.x*1.3+t*.012,9.));return ramp(d);}
    float3 dunes(float2 p,float asp){
     float a=-.02-p.y+.10*sin(p.x*1.9+2.2+t*.034)+.10*p.x,b=-.30-p.y+.12*sin(p.x*2.5-1.1-t*.03)-.16*p.x;
     float3 k=ramp(a/(.7+.6*ns(float2(p.x+t*.01,3.))));float w=mix(.55,1.35,soft);
     return mix(k,ramp(b/.8),smoothstep(-.055*w,-.005,b));}
    // One soft cloud.
    float bl(float2 p,float2 a,float2 r,float an){float2 d=p-a;float k=cos(an),n=sin(an);d=float2x2(float2(k,-n),float2(n,k))*d/r;float w=mix(.35,.85,soft);return 1.-smoothstep(1.-w,1.+w*.75,length(d));}
    float3 drift(float2 p,float asp){
     float2 q=p+.16*(float2(ns(p*1.1+t*.014),ns(p*1.1+7.-t*.012))-.5);float X=asp/1.6;float2 S=float2(X,1.);
#define O(i) .035*float2(sin(t*.05+float(i)*2.),cos(t*.042+float(i)*1.4))
     if(dark>.5){
      float3 k=g[3];
      k=mix(k,g[2]*.75,bl(q,float2(-.52,-.02)*S+O(1),float2(.50,.30),-.5));
      k=mix(k,mix(g[7],g[2],.45)*.72,bl(q,float2(-.20,-.50)*S+O(2),float2(.55,.22),.15)*.9);
      k=mix(k,g[7]*.80,bl(q,float2(.42,.42)*S+O(3),float2(.42,.26),-.35)*.95);
      k=mix(k,g[5],bl(q,float2(.74,.20)*S+O(4),float2(.36,.21),-.45));
      k=mix(k,g[6]*.96,bl(q,float2(.34,-.08)*S+O(5),float2(.46,.17),.42));
      k=mix(k,g[3],bl(q,float2(.72,-.42)*S+O(6),float2(.40,.27),.35));
      return mix(k,g[3],.80*smoothstep(-.05,.42,p.y-.55*p.x/X-.10));}
     float3 k=mix(g[1],g[0],smoothstep(-.25,.35,p.y-.25*p.x/X));
     k=mix(k,mix(g[7],g[1],.25),bl(q,float2(.36,.36)*S+O(1),float2(.62,.34),-.25)*.95);
     k=mix(k,g[6],bl(q,float2(.30,.02)*S+O(3),float2(.86,.26),.22));
     k=mix(k,g[5],bl(q,float2(.80,.12)*S+O(2),float2(.52,.30),-.35)*.97);
     k=mix(k,mix(g[2],g[7],.30),bl(q,float2(-.40,-.52)*S+O(4),float2(.86,.26),.10)*.92);
     k=mix(k,g[2],bl(q,float2(-.02,-.60)*S+O(6),float2(.62,.22),.16)*.9);
     k=mix(k,g[3],bl(q,float2(.62,-.60)*S+O(5),float2(.74,.27),.22));
     return k;}
    float3 ember(float2 p,float asp){
     float2 m=float2(.47*asp,-.56)+.03*float2(sin(t*.04),cos(t*.033));float2 q=p-m;q+=.10*(float2(ns(p*1.2+t*.012),ns(p*1.2+9.-t*.01))-.5);
     return rampIn((.80+.05*sin(atan2(q.y,q.x)*3.+t*.03)-length(q*float2(.78,1.)))*1.08);}
    float3 veil(float2 p,float asp){
     float h=ns(float2(p.y*1.1+t*.014,1.))-.5,x=p.x/asp;
     float d=x*1.05-.02+.34*h-.20*p.y+.05*sin(p.y*3.4+t*.04);
     return rampIn(d*1.35);}
    // Film grain, from about -1.2 to 1.2.
    float gs(float2 p){return (h1(p)+h1(p+17.3)+h1(p+41.9)-1.5)*.82;}
};

static Film film(constant float4 *u) {
    Film f; f.tall = u[0].x < u[0].y; f.t = u[0].z; f.amt = u[1].x; f.soft = u[1].y; f.dark = u[1].z; f.op = u[2].x; f.paper = u[3].xyz;
    for (int i = 0; i < 5; i++) f.c[i] = u[4 + i].xyz;
    for (int i = 0; i < 8; i++) f.g[i] = u[9 + i].xyz;
    return f;
}

// First the color, small, because everything here is soft.
fragment float4 film_paint(Spot in [[stage_in]], constant float4 *u [[buffer(0)]]) {
    Film f = film(u);
    float2 res = u[0].xy, p = float2(in.at.x - 0.5 * res.x, 0.5 * res.y - in.at.y) / res.y;
    int scene = int(u[0].w);
    float squeeze = f.tall ? res.y / res.x * 0.72 : 1, wide = res.x / res.y * squeeze;
    p *= squeeze;
    float3 k;
    if (scene < 9) {
        switch (scene) {
        case 0: k = f.edgeS(p, wide); break;
        case 1: k = f.bend(p, wide); break;
        case 2: k = f.cove(p, wide); break;
        case 3: k = f.rise(p, wide); break;
        case 4: k = f.tide(p, wide); break;
        case 5: k = f.dunes(p, wide); break;
        case 6: k = f.drift(p, wide); break;
        case 7: k = f.ember(p, wide); break;
        default: k = f.veil(p, wide);
        }
        k = clamp(mix(float3(dot(k, float3(0.3, 0.59, 0.11))), k, 0.35 + f.amt * 1.3), 0.0, 1.0);
        return float4(mix(f.g[0], k, f.op), 1);
    }
    k = scene == 9 ? f.glow(p) : scene == 10 ? f.prism(p) : f.contours(p);
    float gray = dot(k, float3(0.3, 0.59, 0.11));
    k = f.amt < 0.5 ? mix(mix(float3(gray), f.paper, 0.35), k, f.amt * 1.5 + 0.25) : mix(float3(gray), k, 1 + (f.amt - 0.5) * 0.9);
    k = max(k, 0.0);
    // The quietest words read at 4.5 to 1 anywhere on these three.
    if (f.dark < 0.5) {
        k = min(k, 1.0);
        for (int i = 0; i < 3; i++) { float l = f.lum(k); if (l < 0.545) k = mix(k, float3(1), clamp((0.545 - l) / (1 - l) * 1.1, 0.0, 1.0)); }
    } else {
        for (int i = 0; i < 3; i++) {
            float l = f.lum(k), most = 0.066;
            if (i == 0) k *= pow(most * (1 - exp(-13.5 * l)) / max(l, 1e-4), 1 / 2.2); else if (l > most) k *= pow(most / l, 1 / 2.2);
        }
    }
    return float4(mix(f.paper, k, f.op), 1);
}

// Then the full-size picture: the color stretched, with film grain, or just enough to hide steps in long gradients.
fragment float4 film_develop(Spot in [[stage_in]], constant float4 *u [[buffer(0)]], texture2d<float> small [[texture(0)]]) {
    constexpr sampler stretch(filter::linear, address::clamp_to_edge);
    Film f = film(u);
    float3 k = small.sample(stretch, in.at.xy / u[2].zw).rgb;
    float2 q = in.at.xy * u[2].y;
    if (int(u[0].w) > 8) return float4(k + (f.h1(floor(in.at.xy)) - 0.5) * 0.012, 1);
    float y = dot(k, float3(0.3, 0.59, 0.11)), fiber = f.ns(q * 0.11) - 0.5 + 0.6 * (f.ns(q * float2(0.03, 0.21)) - 0.5);
    return float4(k + f.gs(floor(q)) * u[1].w * 0.21 * (0.45 + 2.2 * y * (1 - y)) + fiber * u[1].w * 0.045, 1);
}

// The seasonal backgrounds (Sky.swift). u[4] on: top, bottom, two glows with their places, the moon, and points to pixels with the size.
static float ease(float u) { u = clamp(u, 0.0, 1.0); return 1 - u * u * (3 - 2 * u); }
fragment float4 sky_paint(Spot in [[stage_in]], constant float4 *u [[buffer(0)]]) {
    float2 p = in.at.xy, size = u[11].yz;
    bool dark = u[1].z > 0.5;
    float t = u[0].z;
    float3 k = mix(u[4].xyz, u[5].xyz, p.y / size.y);
    for (int i = 6; i < 10; i += 2) k = mix(k, u[i].xyz, u[i].w * ease(distance(p, u[i + 1].xy) / u[i + 1].z));
    float4 m = u[10];
    if (m.z > 0) {
        float d = distance(p, m.xy), r = m.z;
        k = mix(k, dark ? float3(1, 0.851, 0.627) : float3(1), (dark ? 0.333 : 0.667) * (1 - clamp((d / r - 0.6) / 3.4, 0.0, 1.0)));
        float face = clamp(distance(p, m.xy - 0.3 * r) / (r * 1.3), 0.0, 1.0);
        float3 moon = dark ? mix(float3(1, 0.953, 0.855), float3(0.973, 0.851, 0.659), face) : mix(float3(1), float3(0.953, 0.902, 0.949), face);
        k = mix(k, moon, smoothstep(r * 1.02, r * 0.95, d));
        // Mist drifting across it.
        for (int i = 0; i < 4; i++) {
            float w = size.x * (0.34 + 0.1 * i) / 1.4;
            float2 q = p - float2(size.x * (0.72 + 0.09 * i) + sin(t * 0.04 + i * 2) * 60 * u[11].x, m.y + r * (0.5 + i * 0.75));
            k = mix(k, dark ? float3(0.478, 0.345, 0.659) : float3(1), 0.30 * max(0.0, 1 - length(q / float2(w, w * 0.07))));
        }
    }
    return float4(mix(u[3].xyz, k, u[2].x), 1);
}

struct Lamp { float4 at [[position]]; float2 q; float3 color; float alpha, blur; float heart, dark; };
vertex Lamp lamp_corner(uint i [[vertex_id]], uint n [[instance_id]], constant float4 *u [[buffer(0)]], constant float4 *l [[buffer(1)]]) {
    float4 a = l[n * 2], b = l[n * 2 + 1];
    float2 q = float2(i & 1 ? 2 : -2, i & 2 ? 2 : -2), p = (a.xy + q * a.z) / u[11].yz * 2 - 1;
    return { float4(p.x, -p.y, 0, 1), q, b.xyz, a.w, b.w, u[3].w, u[1].z };
}
// How far a point is outside a heart about as big as a circle of radius 1. y runs down.
static float heart(float2 p) {
    p = float2(abs(p.x), 0.56 - p.y * 0.6) ; p.x *= 0.6;
    float2 a = p - float2(0.25, 0.75), b = p - float2(0, 1); float c = 0.5 * max(p.x + p.y, 0.0);
    return (p.y + p.x > 1 ? length(a) - 0.35355 : sqrt(min(dot(b, b), dot(p - c, p - c))) * sign(p.x - p.y)) / 0.6;
}
// One light far out of focus: an even disc, a slightly brighter rim, and light spilling past it.
fragment float4 lamp_paint(Lamp in [[stage_in]]) {
    float u = length(in.q), soft = in.blur, v;
    if (in.heart > 0.5) v = 0.95 * (1 - smoothstep(-soft * 0.9, soft * 0.9, heart(in.q)));
    else {
        float e = clamp((1 + soft - u) / (2 * soft), 0.0, 1.0);
        v = e * e * (3 - 2 * e) * (0.68 + 0.2 * exp(-pow((u - 0.9) / 0.12, 2)) * (1 - soft)) + (soft < 0.25 ? 0.14 : 0.2) * exp(-u * u * 1.6) * max(0.0, 1 - u / 2);
    }
    v = clamp(v, 0.0, 1.0) * in.alpha;
    return float4(in.color * v, in.dark > 0.5 ? 0 : v);
}
