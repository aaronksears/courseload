// Design B's lens: what a glass thumb shows of the words under it.
// lens.metallib is made from this file with  bash mac/Resources/lens.sh  and kept in the repo,
// so building the app doesn't need Apple's Metal tools.
#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// c: the capsule's middle. b: half its size. inside = 0 draws everything but the capsule, 1 only what's in it.
[[ stitchable ]] half4 lens(float2 p, SwiftUI::Layer layer, float2 c, float2 b, float magnify, float bend, float inside) {
    float r = b.y;
    float2 v = p - c, off = v - float2(clamp(v.x, -(b.x - r), b.x - r), 0);
    float len = length(off), deep = r - len, cover = clamp(deep + 0.5, 0.0, 1.0);
    if (inside < 0.5) return layer.sample(p) * half(1.0 - cover);
    if (cover <= 0.0) return half4(0);
    // Flat in the middle, steeper and steeper toward the rim, like a drop of water.
    float rim = 1.0 - clamp(deep / (r * 0.72), 0.0, 1.0);
    float2 way = len > 0.001 ? off / len : float2(0), at = c + v / magnify;
    float pull = bend * rim * rim * rim;
    // Red bends a little less than blue, which leaves the faint colors at the edge of real glass.
    half4 red = layer.sample(at - way * pull * 0.94), mid = layer.sample(at - way * pull), blue = layer.sample(at - way * pull * 1.06);
    return half4(red.r, mid.g, blue.b, (red.a + mid.a + blue.a) / 3.0h) * half(cover);
}
