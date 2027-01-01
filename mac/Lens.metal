#include <metal_stdlib>
using namespace metal;

// All distances are in shell radii. The view is orthographic, +Y up, +Z toward camera.
// Colors are display-referred for an ordinary BGRA8Unorm layer.
struct Scene {
    float4 motion;   // seconds, yaw, pitch, text visibility
    float4 surface;  // viewport in pixels, lateral impulse, depth of die
    float4 accents;  // search, paint, view, team
    float4 extra;    // pack, snooze, command, cook
    float4 effects;  // road reflection, shake velocity (right, up), charge
    float2 wave;     // completion pulse power and progress
};

vertex float4 vertexMain(uint i [[vertex_id]]) {
    return float4(i == 1 ? 3.0f : -1.0f, i == 2 ? 3.0f : -1.0f, 0.0f, 1.0f);
}

float sq(float x) { return x*x; }
float band(float distance, float width) { return exp2(-sq(distance/width)); }
float coverage(float d, float w) { return 1.0f - smoothstep(-w,w,d); }
float2 twist(float2 p, float a) {
    float c=cos(a), s=sin(a);
    return float2(c*p.x-s*p.y, s*p.x+c*p.y);
}

// A large studio softbox, narrow edge cards and a broad satin bounce, all
// fixed in world space. The softboxes never spin with the ball.
float3 studio(float3 n) {
    float3 r=2.0f*n*n.z-float3(0,0,1);
    float3 key=normalize(float3(-0.64,0.75,-0.32));
    float3 side=normalize(float3(key.y,-key.x,0));
    float3 top=cross(key,side);
    float2 st=float2(dot(r,side),dot(r,top));
    float d=pow(abs(st.x/0.56f),5.5f)+pow(abs(st.y/0.225f),4.0f);
    float focus=smoothstep(0.38f,0.80f,dot(r,key));
    float keyLight=max(.0f,.782f-1.77f*sq(st.x+.05f)-1.32f*sq(st.y))
        *(0.81f*coverage(d-0.91f,0.175f)+0.26f*exp2(-d*.36f))*focus;
    keyLight+=.086f*focus*exp2(-sq(st.y/.39f)-sq(st.x/.57f));
    float edge=(band(n.z-.114f,.052f)+.28f*band(n.z-.098f,.17f))*smoothstep(0.36f,0.88f,n.x+0.21f*n.y);
    float back=band(n.z-0.099f,0.111f)*smoothstep(0.0f,0.88f, n.y-0.64f*n.x);
    float base=band(r.z+0.35f,0.25f)*smoothstep(0.52f,1.0f,-r.y-0.24f*r.x);
    return keyLight*float3(.956,.97,1.0) + edge*float3(.085,.27,.63)
         + back*float3(.25,.25,.28)+base*float3(.038,.036,.045);
}

float3 lacquer(float3 n, float3 lights) {
    float rim=pow(1.0f-n.z,3.0f);
    float up=dot(n, float3(-0.52,0.73,0.15));
    float3 diffuse=float3(.027,.024,.030) + float3(.094,.091,.108)*sq(saturate(up+.21f));
    diffuse += float3(.006,.008,.012)*smoothstep(.2f,1.0f,n.x-n.y);
    diffuse += float3(.18,.18,.20)*rim + .041f*band(n.z-.37f,.19f)*smoothstep(0.0f,.95f,n.y);
    return diffuse+lights;
}

// Glazed ivory roundel, solid black raised figure eight on the antipode.
float3 roundel(float2 p, float3 n, float3 lights, float w) {
    float outer=length(p);
    float2 q=p*float2(.890,1.0);
    float upper=length(q-float2(0,.155))-.179f;
    float lower=length(q+float2(0,.147))-.202f;
    float weld=max(0.067f-abs(upper-lower),0.0f);
    float d=min(upper,lower)-weld*weld/.268f;
    d=max(d, .076f-length(q-float2(0,.162)));
    d=max(d, .090f-length(q+float2(0,.149)));
    float3 ivory=float3(.965,.951,.907)*(.54f+.40f*n.z+.16f*n.y-.08f*n.x);
    float3 ink=mix(ivory,float3(.025,.022,.028),coverage(d,w));
    return ink+lights*.8f+.068f*band(outer-.481f,.007f);
}

// Rounded equilateral facet. Return signed distance and outward bevel direction.
float3 faceDistance(float2 p) {
    float2 q=float2(abs(p.x),p.y);
    float2 a=float2(.430f,.252f), b=float2(0,-.452f);
    float2 e=b-a;
    float2 edge=q-a-e*saturate(dot(q-a,e)/dot(e,e));
    float2 cap=q-float2(min(q.x,a.x),a.y);
    float2 v=dot(edge,edge)<dot(cap,cap) ? edge : cap;
    float s=max(q.y-a.y,dot(q-a,float2(-e.y,e.x)))>0.0f ? 1.0f : -1.0f;
    float l=length(v);
    return float3(s*l-.074f, v*(s/max(l,.00001f))*float2(sign(p.x),1));
}

// Two low-frequency currents crossing behind the port. The wave fronts compress
// the light near the circular boundary, without screenspace sparkles or noise.
float current(float2 p, float t) {
    float2 v=float2(6.1f*p.x+3.3f*p.y, 5.0f*p.y-4.8f*p.x);
    v+=float2(1.9f*sin(p.y*5.4f+t*.62f)-t*.54f, 1.4f*sin(p.x*7.1f-t*.42f)+t*.44f);
    return band(.61f*sin(v.x)+.39f*sin(v.y),.19f);
}

// Fold caustics from refracted waves in the curved shoulder of the vessel.
// Distances stay continuous through the polar seam since only the two
// Cartesian components of the radial unit vector are used.
float3 caustic(float2 radial, float r, float t, float footprint) {
    float2 v=radial;
    float z=(r-.576f)*9.0f;
    float p=11.1f*v.x-9.7f*v.y+2.1f*sin(v.y*7.0f+t*.51f)+t*.52f;
    float q=13.0f*v.y+7.0f*v.x-1.15f*sin(p*.51f+t*.32f)+t*.67f;
    float a=z-.19f*sin(p)-.14f*cos(q);
    float b=z+.23f*sin(7.0f*v.x-.51f*t)+.16f*sin(q-.58f*t);
    float pool1=.06f+.94f*sq(.5f+.5f*sin(v.y*14.0f-v.x*9.5f+2.1f*cos(t*.71f)));
    float pool2=.12f+.88f*sq(.5f+.5f*sin(v.x*18.8f+v.y*7.6f-t*.87f));
    float width=.044f+2.4f*footprint;
    float light=pool1*band(a,width)+pool2*band(b,width*.82f);
    float bloom=pool1*band(a,.169f)+pool2*band(b,.185f);
    float source=.042f+pow(saturate(v.x*.31f-v.y*.97f),.82f);
    float power=source*light*saturate(.068f/width);
    return float3(.008,.14,.67)*bloom*source+float3(.0,.38,.51)*power
         + float3(.29,.59,.79)*pow(saturate((power-.66f)*1.35f),2.2f);
}

float3 bubble(float2 q, float width, float px) {
    float2 v=q/width;
    float radius=length(v);
    float bright=band(length(v-float2(-.33f,.42f)),.295f);
    float edge=band(radius-.775f,.09f+.24f*px/width);
    return (float3(.34,.47,.83)*edge*(.48f-.27f*v.y)+bright)
         *saturate(width/(1.8f*px));
}

// A pair of curling wave fronts trails the moving shell. Air trapped in
// the current follows the spiral at different radii, behind the die.
float3 surge(float2 wet, float2 velocity, float t, float px) {
    float2 q=wet+.105f*velocity;
    float r=length(q);
    float2 curl=twist(q,4.6f*r-4.1f*t);
    float d=curl.y-.122f*sin(6.4f*r);
    float falloff=smoothstep(.045f,.32f,r);
    float foam=band(d,.011f+px)*falloff;
    float glow=band(d,.085f)+.44f*band(d+.115f,.038f);
    float3 mist=float3(.006,.16,.46)*glow+float3(.22,.61,.76)*foam;
    for(int i=0;i<5;++i) {
        float f=float(i);
        float orbit=.32f+.116f*sin(3.15f*t+f*2.4f);
        float angle=4.1f*t-4.6f*orbit+f*2.4f;
        float2 offset=q-orbit*float2(cos(angle),sin(angle));
        mist+=bubble(offset,.026f+.005f*f,px);
    }
    return mist;
}

// A reflected ribbon bends around the submerged die. The broken centre
// line recedes with distance. Fade the markings before they get subpixel.
float3 nightRoad(float2 wet, float t, float px) {
    float y=-wet.y;
    float depth=saturate((y-.12f)/.47f);
    float turn=.021f*sin(t*.54f);
    float bend=.105f*sin(depth*5.7f+turn*8.0f)*depth;
    float x=wet.x+.395f-.207f*depth-bend+turn;
    float width=.025f+.111f*depth;
    float fade=smoothstep(.12f,.23f,y)*(1.0f-smoothstep(.50f,.61f,y));
    float side=band(abs(x)-width,.0045f+px);
    float line=band(x,.004f+.005f*depth+.7f*px);
    float stripe=.5f+.5f*cos(log2(1.0f+3.2f*depth)*14.4f-t*2.88f);
    float dashes=line*sq(stripe)*smoothstep(.15f,.46f,depth);
    float3 amber=float3(1.0f,.664f,.245f);
    float3 mist=float3(.185f,.48f,1.0f);
    float3 road=fade*(amber*(.78f*dashes+.145f*band(x,.045f))+
                     mist*(.34f*side+.17f*band(abs(x)-width,.025f)));
    float2 q=float2(abs(wet.x+.395f+turn)-.031f,wet.y+.129f+.011f*sin(t*.9f));
    float beams=band(length(q),.010f+.52f*px);
    float glow=band(length(q),.034f)+.18f*band(length(q),.11f);
    float haze=band(q.y,.005f+px)*band(q.x,.107f);
    return road+float3(1,.92,.73)*beams+amber*(.52f*glow+.275f*haze);
}

// Light paths inside the aperture. The glints live at the acrylic surface
// (glass), particles behind it use refracted coordinates (wet). Color the
// die before its inscription, so even the brightest streaks can't erase it.
void illumination(thread float3& ink, thread float3& mineral, float2 glass,
                  float2 wet, float r, float edge, float px, constant Scene& scene) {
    float t=scene.motion.x;
    float4 a=scene.accents, b=scene.extra;
    float wall=band(r-.54f,.095f), lower=smoothstep(-.05f,.52f,-glass.y);
    if(scene.effects.x>.001f) {
        float3 road=nightRoad(wet,t,px);
        ink+=scene.effects.x*road;
        mineral+=scene.effects.x*(road*.18f*band(edge,.034f)
                    +float3(.125f,.03f,.015f)*lower*band(edge,.055f));
    }
    if(a.x>.001f) {
        // Fan of light tracing the lower bezel as the search changes bearing.
        float2 v=twist(glass,1.31f*sin(1.36f*t));
        float d=(v.x+.105f*v.y)/max(.3f,.81f-v.y);
        float fan=(.17f*band(d,.26f)+.44f*band(d,.082f)+.26f*band(d,.019f+px))
                *(1.0f-smoothstep(-.49f,.32f,v.y));
        ink+=a.x*float3(.025,.94,.81)*(fan+wall*(.29f+.38f*band(d,.31f)));
        mineral+=a.x*float3(0,.18,.01)*(.50f+band(edge,.052f)+fan);
    }
    if(a.y>.001f) {
        // Two folds of violet dye roll over one another at different depths.
        float2 u=twist(wet,2.7f*r+.48f*sin(.83f*t)+1.2f*wet.x);
        float k=sin(u.x*11.6f+t+sin(9.0f*u.y+.62f*t));
        float h=u.y+.105f*k+.08f*sin(11.0f*u.x-t*.57f);
        float wisp=band(h-.22f,.082f)+.38f*band(h-.31f,.014f+px);
        ink+=a.y*(float3(.34,.012,.66)*(.12f+wall+band(h+.2f,.14f))+
                  float3(.67,.12,.52)*wisp*(.46f+.54f*lower+.41f*wall));
        mineral+=a.y*float3(.42,.048,.03)*(.36f+.44f*wall+.52f*band(edge,.07f)+.22f*k);
    }
    if(a.z>.001f) {
        // A second sharp internal reflection comes into focus.
        float caustic=dot(glass,float2(.86,.51))-.28f*sin(1.67f*t);
        float ring=band(r-.563f,.009f+px);
        float strength=.12f+.73f*band(caustic,.174f);
        ink+=a.z*float3(.66,.80,1.0)*strength*(ring+.34f*wall);
        mineral+=a.z*float3(.17,.21,.13)*(.76f*band(caustic,.071f)+.26f*band(caustic-.11f,.016f)+.26f);
    }
    if(a.w>.001f) {
        // Three co-orbiting points. Phase offsets make a single smooth orbit.
        float3 lights=0;
        for(int i=0;i<3;++i) {
            float phase=t*.92f+float(i)*2.0943951f;
            float2 u=wet-.499f*float2(cos(phase),sin(phase));
            float3 tone=i==0?float3(.07,.90,1):i==1?float3(.92,.36,1):float3(.50,.72,1);
            lights+=tone*(.43f*band(length(u),.095f)+.88f*band(length(u),.030f+px*.46f));
        }
        ink+=a.w*(lights+float3(.045,.073,.22)*wall);
        mineral+=a.w*.37f*lights;
    }
    if(b.x>.001f) {
        // An inward pressure wave contracts toward the central triangle.
        float wave=.5f+.5f*cos((r+.015f*sin(wet.x*11+t))*35.0f+3.4f*t);
        float ring=sq(sq(wave));
        ink+=b.x*float3(.26,.22,.76)*(.09f+.79f*ring+.13f*wall);
        mineral+=b.x*float3(.12,.022,-.10)*(.58f+.85f*ring);
    }
    if(b.y>.001f) {
        float2 moon=wet-float2(-.35f+.011f*sin(.8f*t),-.22f+.041f*sin(t*.61f));
        float crescent=coverage(length(moon)-.081f,px)*smoothstep(.065f-px,.065f+px,
                          length(moon-float2(.037f,.031f)));
        ink*=1.0f-.48f*b.y;
        ink+=b.y*(float3(.52,.66,1)*(crescent*.87f+.39f*band(length(moon),.114f))
                  +bubble(moon+float2(.105f,-.14f),.028f,px)
                  +bubble(moon+float2(.13f,-.222f),.014f,px));
        mineral=mix(mineral,mineral*float3(.72,.86,.56)+float3(.023,.021,.074),b.y);
    }
    if(b.z>.001f) {
        // A narrow aqua reading sweep catches both walls and the facet bevel.
        float x=glass.x-.54f*sin(1.65f*t);
        float d=glass.y+.178f+.107f*sin(.86f*t)+.50f*glass.x*glass.x;
        float line=band(d,.009f+px)+.41f*band(d,.08f);
        float scan=(.21f+.88f*band(x,.19f))*line;
        ink+=b.z*float3(.04,.93,.89)*(scan+.26f*wall*lower);
        mineral+=b.z*float3(.04,.29,-.08)*(.18f+scan+.25f*band(edge,.032f));
    }
    if(b.w>.001f) {
        float heat=.68f+.18f*sin(16.0f*wet.x+t*1.84f)+.14f*sin(10.0f*glass.y-t);
        float3 amber=float3(1,.56,.118);
        ink*=1.0f-b.w*lower*.78f;
        ink+=b.w*amber*lower*(.29f+heat*wall+.49f*band(r-.561f,.018f));
        mineral+=b.w*float3(.63,.19,-.29)*lower*heat;
        for(int i=0;i<5;++i) {
            float f=float(i);
            float age=fract(t*(.32f+.018f*f)+.39f*f);
            float2 source=float2((i%2==0?1.0f:-1.0f)*(.199f+.055f*f+.07f*age)
                             +.02f*sin(t*2.1f+f),-.505f+.67f*age);
            float2 delta=wet-source;
            float fade=sin(3.1415927f*age);
            float3 foam=bubble(delta,.018f+.019f*age,px);
            ink+=b.w*fade*(foam.bgr+.36f*amber*band(length(delta),.056f));
        }
    }
}

float3 lens(float3 hit, float3 eye, float3 normal, float3 lights, constant Scene& scene,
            texture2d<float> mask, float px) {
    float t=scene.motion.x;
    float tilt=scene.surface.z, depth=scene.surface.w;
    float radial=length(hit.xy);
    float2 direction=hit.xy/max(.0001f,radial);
    float w=px/max(normal.z,.16f);
    float3 bowl=lacquer(normal,lights);
    float metal=dot(direction,float2(-.61,.79));
    float3 rimLight=float3(.77,.855,1.0);
    float3 trim=float3(.016,.019,.037) + .07f*max(0.0f,metal);
    trim+=rimLight*band(radial-.686f,.007f)*(.064f+.69f*pow(saturate(metal),6.0f));
    trim+=rimLight*band(radial-.649f,.006f)*(.085f+.49f*sq(saturate(-metal)));
    trim+=rimLight*band(radial-.639f,.006f)*(.04f+.235f*sq(saturate(metal)));
    bowl=mix(bowl,trim,coverage(radial-.701f,w));
    if (radial>.634f+w) return bowl;

    // Refract the orthographic incident ray at the curved acrylic dome.
    // Trace it through absorbing liquid to the plane of the floating die.
    float3 ray=refract(-eye,hit,1.0f/1.39f);
    float plane=.672f-.216f*depth;
    float travel=(hit.z-plane)/max(-ray.z, .075f);
    float2 wet=hit.xy+ray.xy*travel;
    float2 p=wet-float2(tilt*.042f, -.095f*depth+.004f*sin(t*1.21f));
    p=twist(p,-tilt*.117f-.009f*sin(.95f*t));
    float shake=scene.effects.w;
    float2 velocity=scene.effects.yz;
    if (shake>.001f) {
        // The die lags behind the glass and rocks around its submerged centre.
        p+=shake*(.143f*velocity+float2(.021f*sin(t*11),.048f*cos(t*13)));
        p=twist(p,shake*(.34f*velocity.x-.19f*velocity.y+.18f*sin(12*t)));
    }
    p*=1.0f+depth*.10f;
    p*=1.0f-scene.accents.z*(.064f+.030f*sin(1.67f*t));
    float3 facet=faceDistance(p);
    float amount=coverage(facet.x,px+.065f*depth) * (1.0f-smoothstep(.03f,1.0f,depth));
    float alignment=smoothstep(.09f,.67f,eye.z);
    alignment*=exp2(-1.3f*max(0.0f,travel-.40f));
    float phase=current(wet,t);
    float grazing=pow(1.0f-normal.z,2.6f);
    float bend=dot(direction,float2(-.63f,.78f));
    float wall=band(radial-.563f,.068f);
    // A fully opaque die hides the liquid behind it.
    float3 ink=0;
    if (amount*alignment<1.0f) {
        ink=float3(.002,.008,.057) + float3(.006,.023,.088)*sq(radial/.64f);
        ink+=float3(.01,.065,.26)*wall*(.23f+phase*.68f)*(.62f-.38f*bend);
        ink+=float3(.0,.145,.47)*band(radial-.617f,.008f)*sq(saturate(-bend+.15f));
        ink+=float3(.004,.012,.19)*band(facet.x,.092f)*(1.0f-depth);
        if (radial>.32f) ink+=caustic(direction,radial,t,px);
        float2 drift=float2(.011f*sin(t*.74f)+tilt*.07f,.026f*cos(.58f*t)-depth*.015f);
        ink+=bubble(wet-float2(.393f,-.199f)-drift,.021f,px);
        ink+=bubble(wet-float2(.331f,-.274f)-drift*.79f,.011f,px);
    }

    float3 mineral=mix(float3(.013,.010,.61),float3(.012,.057,.94),saturate(.38f-p.y+.4f*p.x));
    float bevel=saturate(.46f+dot(facet.yz,float2(-.52f,.70f)));
    mineral+=float3(.012,.091,.26)*phase*band(facet.x,.083f);
    mineral+=float3(.02,.05,.23)*band(facet.x+.020f,.024f);
    mineral+=float3(.12,.31,.17)*(.27f+.73f*bevel)*band(facet.x+.008f,.005f);
    mineral+=float3(.085,.40,.25)*bevel*band(facet.x+.010f,.008f)*band(sin(t*.6f+p.x*9.0f),.25f);
    illumination(ink,mineral,hit.xy,wet,radial,facet.x,px,scene);
    if (shake>.001f) {
        float crest=saturate(.42f-.58f*dot(direction,velocity));
        ink+=shake*(surge(wet,velocity,t,px)+float3(.03,.49,.86)*wall*crest);
        mineral+=shake*float3(.11,.56,.38)*(.34f+band(facet.x,.048f));
    }

    // Explicit LOD keeps lettering stable at small sizes and oblique angles.
    constexpr sampler fonts(coord::normalized,address::clamp_to_zero,filter::linear,mip_filter::linear);
    float2 uv=(p-float2(0,.037f))*float2(1.0f,-1.0f)/float2(.725f,.453125f)+.5f;
    float lod=max(0.0f,log2(px*512.0f/.668f)+depth*2.65f-.17f);
    float letters=mask.sample(fonts,uv,level(lod)).r;
    float light=mask.sample(fonts,uv,level(lod+2.1f)).r;
    mineral+=float3(.18,.22,.15)*light*scene.motion.w;
    mineral=mix(mineral,float3(.94,1.0,1.0),scene.motion.w*saturate(letters*1.08f));
    float3 water=mix(ink,mineral,amount*alignment);
    water*=1.0f-.60f*smoothstep(.57f,.64f,radial);
    // The outer acrylic cap and the inner lens reflect the same strip light
    // at different curvatures. It fades toward the thin lip of the lens.
    float2 g=hit.xy+.24f*eye.xy;
    float s=length((g+float2(.016f,.065f))*float2(.84f,1.0f));
    float reflection=band(s-.603f,.076f)*smoothstep(.35f,.66f,s);
    reflection*=smoothstep(.24f,.28f,g.y)*band(g.x+.309f,.25f);
    reflection*=smoothstep(.489f,.504f,s)*coverage(radial-.603f,.011f);
    water+=lights*.47f + float3(.17,.26,.45)*grazing;
    water+=rimLight*band(radial-.606f,.006f)*sq(saturate(bend))*.32f;
    water+=reflection*float3(.83,.87,1.0);
    water=mix(water,bowl,.70f*(1.0f-smoothstep(-.29f,.19f,eye.z)));
    return mix(bowl,water,coverage(radial-.633f,w));
}

float4 shade(float2 xy, float px, float3x3 frame, constant Scene& scene, texture2d<float> mask) {
    float r=length(xy);
    float a=coverage(r-1.0f,.58f*px);
    if(a<=0) return 0.0f;
    float3 n=normalize(float3(xy,sqrt(saturate(1.0f-dot(xy,xy)))));
    float3 local=n*frame;
    float3 lights=studio(n);
    float3 col=lacquer(n,lights);
    if(local.z>.655f) {
        col=lens(local,float3(frame[0].z,frame[1].z,frame[2].z),n,lights,scene,mask,px);
    } else if(local.z<-.82f) {
        float w=px/max(n.z,.16f);
        col=mix(col,roundel(local.xy,n,lights,w),coverage(length(local.xy)-.49f,w));
    }
    return float4(saturate(col)*a,a);
}

// The black shell and its highlights never move relative to the camera.
// Bake them once per drawable size, on the exact same subpixel grid.
constant float2 jitter[4]={ float2(-.375,.125), float2(.125,.375),
                            float2(.375,-.125), float2(-.125,-.375) };

fragment float4 shellMain(float4 coord [[position]], constant float2& size [[buffer(0)]]) {
    float px=1.0f/(.455f*min(size.x,size.y));
    float2 xy=(coord.xy-size*.5f)*float2(px,-px);
    float4 sum=0.0f;
    for(int i=0;i<4;++i) {
        float2 q=xy+px*jitter[i];
        float a=coverage(length(q)-1.0f,.29f*px);
        float3 n=normalize(float3(q,sqrt(saturate(1.0f-dot(q,q)))));
        sum+=float4(saturate(lacquer(n,studio(n)))*a,a);
    }
    return sum*.25f;
}

// The completion wave leaves the window and catches the lip of the shell.
float3 completionLight(float2 xy, float r, float px, float2 wave) {
    float u=wave.y;
    float d=r-(.476f+.535f*u);
    float reflection=.81f+.19f*xy.x-.13f*xy.y;
    float halo=band(d,.162f);
    float ring=band(d,.035f+px*.52f);
    float glass=band(r-.603f,.079f);
    float lip=band(r-.971f,.024f+px*.40f);
    float wake=band(r-.842f,.215f);
    // Keep the lettering and the printed 8 clear at every intensity.
    return wave.x*reflection*smoothstep(.41f,.56f,r)*(float3(.025f,.264f,.80f)*(.58f*halo+
           .63f*glass*(1.-.50f*u)+.39f*wake+.97f*lip*u)
          +float3(.20f,.51f,.89f)*(.68f*ring+.28f*lip));
}

fragment float4 fragmentMain(float4 coord [[position]], constant Scene& scene [[buffer(0)]],
                             texture2d<float> mask [[texture(0)]],
                             texture2d<float> shell [[texture(1)]]) {
    float2 size=scene.surface.xy;
    float px=1.0f/(.455f*min(size.x,size.y));
    float2 xy=(coord.xy-size*.5f)*float2(px,-px);
    if(dot(xy,xy)>sq(1.0f+px)) return 0.0f;
    float yaw=scene.motion.y, pitch=scene.motion.z;
    float c=cos(yaw),s=sin(yaw),cp=cos(pitch),sp=sin(pitch);
    float3x3 frame=float3x3(float3(c,0,-s),float3(-s*sp,cp,-c*sp),float3(s*cp,sp,c*cp));

    // Bound local.z over the whole pixel, including the curved silhouette.
    // Any sample near either moving face still receives full four-sample shading.
    float radius=length(xy), margin=px*.4f;
    float z0=sqrt(saturate(1.0f-sq(radius+margin)));
    float z1=sqrt(saturate(1.0f-sq(radius-margin)));
    float2 limits=frame[2].z*float2(z0,z1)+dot(xy,frame[2].xy);
    float4 color;
    if(max(limits.x,limits.y)<.655f-px && min(limits.x,limits.y)>-.82f+px) {
        color=shell.read(uint2(coord.xy));
    } else {
        float4 sum=0.0f;
        for(int i=0;i<4;++i) sum+=shade(xy+px*jitter[i],px*.5f,frame,scene,mask);
        color=sum*.25f;
    }
    if (scene.wave.x>.0001f) {
        color.rgb=min(float3(color.a),color.rgb+color.a*completionLight(xy,radius,px,scene.wave));
    }
    // Catch a moving blue edge light even when the port faces away.
    if(scene.effects.w>.001f) {
        float phase=scene.motion.x*4.1f;
        float sweep=dot(xy,float2(cos(phase),sin(phase)));
        float intensity=saturate(.36f+.48f*sweep-.63f*dot(xy,scene.effects.yz));
        float edge=band(radius-.977f,.015f+px*.36f)+.46f*band(radius-.951f,.072f);
        color.rgb+=color.a*scene.effects.w*intensity*edge*float3(.06,.47,.87);
    }
    return color;
}
