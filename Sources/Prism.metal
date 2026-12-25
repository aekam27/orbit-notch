#include <metal_stdlib>
using namespace metal;

// No source texture. The only input is the display geometry and animation clock.
// The output is premultiplied BGRA for the transparent window over the desktop.
struct Frame {
    float4 panel;      // drawable in pixels, camera target in logical points
    float4 geometry;   // panel in points, cutout half-width, animation phase
    float4 gesture;    // scene, port location in logical points, seconds since trigger
};
vertex float4 fieldVertex(uint i [[vertex_id]]) {
    return float4(i == 1 ? 3.f : -1.f, i == 2 ? 3.f : -1.f, 0.f, 1.f);
}

constant float pi = 3.14159265f;
inline float sq(float x) { return x*x; }
inline float bell(float x) { return exp2(-1.44f*x*x); }
inline float disc(float2 d) { return exp2(-1.44f*dot(d,d)); }
inline float pulse(float t, float rise, float peak, float end) {
    return smoothstep(rise,peak,t) * (1.f-smoothstep(peak,end,t));
}
inline float hash(float x) {
    float v = fract(x*.1031f);
    v *= v+33.33f;
    return fract(v*(v+v));
}
inline float noise(float v) {
    float u = floor(v);
    return mix(hash(u),hash(u+1.f),smoothstep(0.f,1.f,v-u));
}
struct Light {
    float3 rgb;
    float shade;
};

// Small bright centre, soft optical bloom, and narrow diffraction spikes.
// The radiance is accumulated before being mapped to the screen.
inline float3 glint(float2 p,float3 c,float radius) {
    p /= radius;
    float d = dot(p,p);
    float lobe = 1.f / (1.f+d*.37f);
    float star = 1.f / (1.f+64.f*abs(p.x*p.y)+.052f*d);
    return c*(lobe*.72f + exp2(-d*0.044f)*.32f)
         + mix(c,float3(1),.67f) * (star*1.85f+2.6f*exp2(-d*3.3f));
}
inline float3 filament(float d,float3 tint,float thickness) {
    d = abs(d)/thickness;
    return tint*(.23f*exp2(-d*.093f)+.53f*exp2(-d*.39f))
         + mix(tint,float3(1),.63f)*1.85f*bell(d*.89f);
}

// The reflection runs along the rounded lip of the camera rather than
// terminating on an abstract point somewhere in the menu bar.
inline void catchLight(thread Light &l,float2 p,float cut,float3 c,float t,float peak,float energy,float clock) {
    if (t < peak-.18f || p.y>232.f || abs(p.x)>480.f) return;
    float r = 9.f;
    float2 q = float2(abs(p.x)-cut+r,p.y+r-1.5f);
    float rim = length(max(q,0.f))+min(max(q.x,q.y),0.f)-r;
    float s = pulse(t,peak-.15f,peak+.018f,1.f);
    float flash = bell((t-peak)*19.f);
    float a = smoothstep(peak-.057f,peak+.138f,t);
    float b = bell((abs(p.x)-a*(cut+9.f))/26.f);
    float stroke = (.34f+.60f*b+.12f*cos(11.f*clock)) * s;
    l.rgb += energy*(filament(rim,c,.93f)*stroke +
             c*disc(float2(p.x/159.f,p.y/63.f))*.57f*s +
             c*disc(float2(p.x/85.f,(p.y-2.f)/8.f))*.82f*s +
             mix(c,float3(1),.4f)*disc(float2(p.x/235.f,(p.y-3.f)/1.63f))*.77f*flash +
             glint(p-float2(0.f,3.f),c,8.f)*flash);
}

// Distance is measured along a fixed port-to-camera axis in both directions.
// Unlike a time-scrambled lightning texture, every fork stays on the same
// conductor when the cable is removed. Only the pulse changes direction.
inline float crackle(float x) {
    return mix(hash(floor(x)),hash(floor(x)+1.f),fract(x))-.5f;
}
inline float spine(float u) {
    u=saturate(u);
    float drift = sin(pi*u);
    float lean = 94.f+49.f*sin(3.f*pi*u+.47f);
    float split = 79.f*crackle(u*10.4f+47.2f) + 50.f*crackle(u*19.1f+9.5f)
                + 25.f*crackle(u*43.7f+192.2f) + 11.f*crackle(u*101.6f+4.9f)
                + 4.6f*crackle(u*224.f+253.5f);
    return lean*drift + split*smoothstep(0.f,.11f,min(u,1.f-u));
}
// Light spreads over the glass in two rings at a contact. The smaller
// secondary ring has a slight delay. The surrounding rays travel outwards.
inline float3 contact(float2 v,float phase,float radius,float3 col) {
    if (phase<0.f || phase>=1.f) return 0.f;
    float u=1.f-powr(max(0.f,1.f-phase),2.5f);
    float d=length(v);
    float a=atan2(v.y,v.x);
    float r=radius*u;
    float ray=(.32f+.68f*noise(a*6.f+11.f));
    float w=(.44f+ray*.56f)*pulse(phase,0.f,.125f,1.f);
    float first=bell((d-r)/(1.2f+u*.4f));
    float echo=bell((d-r*.81f)/(1.f+u*.63f));
    float spark=smoothstep(.83f,.94f,noise(66.f*a+5.f))*bell((d-.56f*r)/(.16f*radius));
    float3 shine = col*(.28f*bell((d-r)/17.f)+.75f*echo+.64f*spark);
    shine+=mix(col,float3(1),.48f)*first;
    shine+=glint(v,col,10.f)*1.5f+col*disc(v/105.f)*.49f;
    return w*shine;
}

inline Light charge(float2 p,float2 port,float cut,float t,bool incoming) {
    Light l={float3(0),0.f};
    // Mirror into a left-side port space, even for right-side USB-C.
    float signX=port.x>0.f ? -1.f:1.f;
    p.x*=signX;
    port.x*=signX;
    float span=length(port);
    float2 axis=-port/span;
    float2 norm=float2(axis.y,-axis.x);
    float u=dot(p-port,axis)/span;
    float z=dot(p-port,norm);
    float flow=incoming ? u:1.f-u;
    float launch=saturate((t-.052f)/.52f);
    float lead=launch*.73f+smoothstep(0.f,1.f,launch)*.27f;
    float head=incoming ? lead : 1.f-lead;
    float2 front=port*(1.f-head)+norm*spine(head);
    float progress=lead-flow;
    float width=1.f-smoothstep(.63f,.985f,t);
    float3 aqua=incoming ? float3(.036f,1.f,.68f):float3(1.f,.42f,.053f);
    float3 azure=incoming ? float3(.025f,.345f,1.f):float3(.34f,.06f,1.f);
    float3 hue=incoming ? float3(.25f,.063f,1.f):float3(1.f,.05f,.38f);
    float3 pearl=incoming ? float3(.58f,1.f,.97f):float3(1.f,.83f,.58f);
    float3 base=mix(azure,aqua,smoothstep(.12f,.90f,flow));
    float3 core=mix(base,pearl,.45f);
    float3 accent=mix(hue,azure,smoothstep(.21f,.92f,flow));

    if (u>-.17f && u<1.17f && z> -335.f && z < 469.f) {
        float d=z-spine(u);
        float inside=smoothstep(-.002f,.002f,u)*(1.f-smoothstep(.998f,1.002f,u));
        float tail=smoothstep(.35f,.88f,t);
        float live=smoothstep(-.002f,.003f,progress)*smoothstep(tail-.19f,tail+.015f,flow);
        float wave=smoothstep(.041f,.18f,t)*(1.f-smoothstep(.63f,.91f,t))*inside;
        float corePulse=bell((progress-.033f)/.108f)+.41f*bell((progress-.26f)/.048f);
        float ignite=smoothstep(.021f,.102f,t)*(1.f-smoothstep(.545f,.92f,t));
        float strength=inside*live*ignite;
        float pulseEnergy=.86f+.33f*corePulse+.12f*sin(40.f*u-36.f*t);
        // Blue-violet diffusion, a hot opal core and three thin return arcs.
        float smoothline = z-sin(pi*u)*(94.f+49.f*sin(3.f*pi*u+.47f));
        float soft = smoothstep(-.103f,.035f,progress)*smoothstep(-.125f,.027f,min(u,1.f-u))
                   * smoothstep(tail-.23f,tail+.026f,flow)*ignite;
        float coat=bell(smoothline/63.f)+.46f*bell(smoothline/112.f);
        float3 line=filament(d,core,1.74f)*1.5f+base*.71f*bell(d/6.5f);
        l.rgb+=soft*(accent*(.31f*coat+.27f*bell(mix(smoothline,d,.53f)/23.f))+
                     aqua*bell(d/12.f)*corePulse*.56f);
        line+=base*.23f*bell(d/11.f);
        float wrap=smoothstep(0.f,.10f,progress)*smoothstep(.0f,.17f,min(u,1.f-u));
        float under=smoothline;
        for (int i=0;i<3;++i) {
            float k=float(i);
            float wind=sin((u*21.f+k*2.11f)+.91f*sin(u*32.f));
            float spread=wrap*(21.f+14.f*k+26.f*sq(sin(8.f*u+2.f)));
            float diff=mix(d,under,.62f+.18f*k)-wind*spread;
            float3 color=mix(accent,core,k*.43f);
            line+=color*wrap*(1.20f*bell(diff/1.25f)+.19f*bell(diff/4.f)+.087f*bell(diff/12.f));
        }
        l.rgb+=strength*line*pulseEnergy;
        l.shade+=soft*.135f*coat;
        // Branches share a root with the central arc, and light only as
        // the charge passes them. The fork lengths differ on the two sides.
        if (abs(d)<198.f) {
            for (int j=0;j<2;++j) {
                float offset=.007f+float(j)*.078f;
                float cell=floor((u-offset)*6.f);
                float r=(cell+.29f)/6.f+offset;
                float nd=u-r;
                if (r<=.03f || r>=.968f || nd<0.f || nd>.133f) continue;
                float s=hash(341.f+cell+j*20.f);
                float v=nd/(.044f+.088f*s);
                float side=j==0 ? 1.f:-1.f;
                float branch=z-spine(r)-side*(v*(44.f+99.f*hash(cell+56.f+13.f*j))+
                        sin(v*12.f)*8.f+crackle(v*15.f+45.f+cell)*17.f*min(1.f,v*8.f));
                float life=lead-(incoming?r:1.f-r);
                float fade=pulse(life,.0f,.056f,.39f)*(1.f-smoothstep(.58f,1.f,v));
                float drawn=1.f-smoothstep(life*10.f-.16f,life*10.f+.04f,v);
                float3 ray=mix(core,accent,.70f*saturate(v));
                l.rgb+=wave*fade*drawn*(2.3f*ray*bell(branch/1.56f)+.63f*accent*bell(branch/7.f));
            }
        }
        // A spray of fine, short-lived sparks slips off the trailing edge.
        for (int j=0;j<3;++j) {
            float k=float(j);
            float b=u*38.f+.35f*k;
            float cell=floor(b)+17.f*k;
            float seed=hash(cell+73.f);
            float life=progress-.016f;
            float age=saturate(life/.32f);
            float2 local=float2((fract(b)-.2f-.6f*seed)*span/38.f,
                          under-(hash(cell+7.f)-.5f)*(51.f+223.f*age));
            float twinkle=bell((life-.13f)/.12f)*(1.f-smoothstep(.355f,.49f,abs(fract(b)-.5f)));
            l.rgb+=mix(core,hue,seed)*disc(local/float2(2.4f+seed*3.53f,.97f+seed))*3.1f*
                   twinkle*wave*width*smoothstep(0.f,.036f,life);
        }
    }

    float flash=smoothstep(.013f,.119f,t)*(1.f-smoothstep(.52f,.715f,t));
    float2 delta=p-front;
    float3 peak=mix(azure,aqua,lead);
    float3 star=glint(delta,peak,11.f)*1.58f;
    star+=peak*(.38f*disc(delta/116.f)+.66f*disc(delta/46.f));
    star+=pearl*(disc(delta/float2(124.f,1.55f))+.56f*disc(delta/float2(2.f,68.f)));
    l.rgb+=star*flash;
    l.shade+=flash*.16f*disc(delta/94.f);
    float arrival=.572f;
    l.rgb+=contact(incoming ? p-port:p,t/.328f,136.f,azure);
    l.rgb+=contact(incoming ? p:p-port,(t-arrival+.04f)/.456f,191.f,aqua);
    if (incoming) catchLight(l,p,cut,aqua,t,arrival,1.13f,t*1.3f);
    else {
        float2 notch=float2(abs(p.x)-cut+9.f,p.y+7.5f);
        float rim=length(max(notch,0.f))+min(max(notch.x,notch.y),0.f)-9.f;
        l.rgb+=filament(rim,azure,1.16f)*pulse(t,.0f,.063f,.298f);
    }
    return l;
}


// Tiny motes in a moving sheet of glass. Each stripe of the sheet draws
// only its own particle, with independent depth, twinkle and motion blur.
inline float3 motes(float2 p, float mid, float radius, float time, float amount, float3 tint, float stretch) {
    float3 col = 0;
    if (amount<.005f || abs(p.x)>radius || radius<60.f) return col;
    for (int i=0;i<3;++i) {
        float f = float(i);
        float slot = p.x/radius*(29.f+f*6.f);
        float n = floor(slot)+128.f+108.f*f;
        float v = hash(n+11.f);
        float x = (fract(slot)-.18f-.61f*v)*radius/(29.f+f*6.f);
        float y = p.y-mid + (hash(n+17.f)-.35f)*stretch + time*(.6f+v);
        float g = hash(n+15.f);
        float twinkle = .2f+.8f*sq(sin(6.f*v+time*.014f));
        float d = .53f+g*1.36f;
        float2 r = float2(x,y);
        float lum = disc(r/float2(d,d*(1.3f+abs(time)*.013f)))*1.6f + .22f*disc(r/(d*3.f));
        col += mix(tint,float3(1),v)*lum*twinkle*(1.f-smoothstep(.23f,.47f,abs(fract(slot)-.5f)));
    }
    return col*amount*(1.f-smoothstep(.78f,1.f,abs(p.x)/radius));
}

// An opening screen catches the light like the rim of a sun. A flowing
// curtain passes through this rim. Its fine rays project towards the hinge.
inline Light openLid(float2 p,float h,float cut,float t,float clock) {
    Light l = {float3(0),0};
    float x = p.x/756.f;
    float xx = abs(x);
    float lift = smoothstep(.0f,.793f,t);
    float fold = smoothstep(.421f,.813f,t);
    float width = 1.23f*(1.f-fold);
    float curtain = pulse(t,.0f,.37f,.82f);
    float show = smoothstep(0.f,.119f,t)*(1.f-smoothstep(.753f,.848f,t));
    float mask = 1.f-smoothstep(width-.183f,width,xx);
    float mid = (1.f-lift)*(h+45.f);
    float u = x/max(.36f,width);
    float oscillation = 35.f*sin(4.7f*x+6.1f*t)+18.f*sin(10.f*x-8.2f*t+1.5f);
    float summit = mid+curtain*(oscillation+u*u*mix(116.f,193.f,fold));
    float d = p.y-summit;
    float3 coral = float3(1.f,.176f,.067f);
    float3 peach = float3(1.f,.51f,.092f);
    float3 rose = float3(1.f,.094f,.37f);
    float3 violet = float3(.4f,.12f,1.f);
    float3 teal = float3(.028f,.96f,.74f);
    float3 blue = float3(.025f,.34f,1.f);
    float3 pearl = float3(1.f,.92f,.61f);
    float3 landing = peach;
    if (show>0.f && mask>0.f) {
        float window = show*mask;
        float3 col = 0;
        float alt = .5f+.5f*cos(6.f*x-4.8f*t);
        float3 color = mix(mix(blue,teal,smoothstep(-.98f,-.35f,x+sin(6.f*t)*.19f)),
                           mix(violet,rose,.57f*alt),smoothstep(-.45f,.61f,x));
        float3 hot = mix(coral,peach,smoothstep(.53f,1.f,alt));
        float3 rim = mix(rose,peach,.5f+.5f*sin(3.8f*x+3.3f*t+.34f));
        rim = mix(rim,landing,fold);
        float ripple = 52.f*sin(3.4f*x+7.5f*t)*cos(5.6f*x-4.f*t);
        float span = (54.f+ripple+21.f*cos(7.4f*x-3.6f*t))*curtain;

        // Thin streamers refract through one another at the wave crest.
        for (int i=0;i<9;i++) {
            float f=float(i)*.125f;
            float z = (f-.32f)*span*1.66f+
                       (f-.32f)*curtain*66.f*sin(8.2f*x+4.2f*f-5.8f*t);
            float dist = d-z;
            float3 hue = mix(hot,color,smoothstep(.18f,.72f,f));
            float weight = (i==0 || i==8) ? .86f : .21f;
            col += hue*curtain*(weight*bell(dist/1.31f)+.115f*bell(dist/12.f)+.035f*bell(dist/41.f));
        }
        // Layered vertical ripples give the trailing edge a translucent sheen.
        float ray = (x/(1.f+.00038f*d)+.026f*sin(8.f*x-4.f*t+.003f*d))*38.f-t*3.5f;
        float striation = noise(ray)*.49f + noise(ray*3.48f)*.31f + noise(ray*11.15f)*.20f;
        float slope = (.5f+.5f*alt)*sq(striation+.24f);
        float curtains = bell((d-27.f)/(92.f+184.f*slope))*smoothstep(-59.f,31.f,d);
        col += color*curtains*(slope+.22f)*curtain*.81f;
        col += color*bell((d-97.f)/168.f)*.21f*curtain;
        col += hot*(.32f*bell(d/96.f)+.16f*bell((d+28.f)/206.f))*curtain;
        col += filament(d,rim,1.85f)*1.17f;
        col += pearl*bell(d/5.f)*.36f;
        float seed = .68f*sin(7.8f*t+.57f)*(1.f-fold);
        float2 spot = float2(756.f*(x-seed),d);
        col += glint(spot,pearl,11.f)*.94f;
        col += peach*disc(spot/float2(239.f,22.f))*.55f;
        col += glint(float2(756.f*(xx-width+.090f),d),color,8.f)*fold;
        col += motes(p,summit,width*756.f,t*149.f-58.f,curtain,pearl,283.f);
        l.shade += window*(.12f*bell((d+8.f)/87.f)+.094f*curtains);
        l.rgb += col*window;
    }
    catchLight(l,p,cut,landing,t,.797f,1.07f,clock);
    return l;
}

fragment half4 prismFragment(float4 pos [[position]],constant Frame &frame [[buffer(0)]]) {
    float2 panel = frame.geometry.xy;
    float scale = 1512.f/panel.x;
    float2 p = (pos.xy/frame.panel.xy*panel-frame.panel.zw)*scale;
    float h = (panel.y-frame.panel.w)*scale;
    float cut = frame.geometry.z*scale;
    float t = frame.geometry.w;
    int kind = int(frame.gesture.x);
    float clock = frame.gesture.w;
    Light l;
    if (kind==0) l=openLid(p,h,cut,t,clock);
    else l=charge(p,(frame.gesture.yz-frame.panel.zw)*scale,cut,t,kind==1);
    float env = smoothstep(0.f,.027f,t)*(1.f-smoothstep(.926f,1.f,t));
    float3 rgb=1.f-exp2(-1.55f*max(l.rgb,0.f));
    float opacity=max(rgb.x,max(rgb.y,rgb.z));
    float a = opacity+(1.f-opacity)*saturate(l.shade);
    return half4(float4(rgb,a)*env);
}
