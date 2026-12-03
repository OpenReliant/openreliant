// What the device's shader and the bloom's share of colour: sRGB's encoding, both ways, the ordered
// dither to a colour's levels, and a colour's luminance. `#include`d, and compiled with each.

// A colour's luminance, its channels weighted as sRGB's primaries are.
float luminance(vec3 c) {
    return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

// A colour as a texture or a vertex holds it, sRGB-encoded, in linear light.
vec3 decoded(vec3 c) {
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), greaterThan(c, vec3(0.04045)));
}

// A colour in linear light, encoded in sRGB as a frame of floats keeps it: what stands past white
// stays past it.
vec3 encodedPastWhite(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, greaterThan(c, vec3(0.0031308)));
}

// A colour in linear light, encoded in sRGB for the screen.
vec3 encoded(vec3 c) {
    return encodedPastWhite(min(c, vec3(1.0)));
}

// A colour with each channel past `knee` eased toward `peak` rather than clipped: what is far past
// it still goes white, as a fireball's heart does, but what lies between keeps its shading. What
// stays below the knee is left as it is.
vec3 shouldered(vec3 c, float peak) {
    const float knee = 0.8;
    vec3 over = max(c - knee, 0.0);
    return min(c, vec3(knee)) + (peak - knee) * over / (over + peak - knee);
}

// The same, eased toward white.
vec3 shouldered(vec3 c) {
    return shouldered(c, 1.0);
}

// The same for an HDR window, whose `peak` is past white: the curve reaches the peak at `brightest`
// (Reinhard's extended operator), where `shouldered` only nears it. A peak past `brightest` needs no
// easing.
vec3 highlighted(vec3 c, float peak, float brightest) {
    const float knee = 0.8;
    if (peak >= brightest) return min(c, vec3(peak));
    float most = (brightest - knee) / (peak - knee);
    vec3 over = min(max(c - knee, 0.0) / (peak - knee), vec3(most));
    return min(c, vec3(knee)) + (peak - knee) * over * (1.0 + over / (most * most)) / (1.0 + over);
}

// A colour in linear light, in BT.709's primaries, in BT.2020's (ITU-R BT.2087).
vec3 toBt2020(vec3 c) {
    return vec3(
        dot(c, vec3(0.6274, 0.3293, 0.0433)),
        dot(c, vec3(0.0691, 0.9195, 0.0114)),
        dot(c, vec3(0.0164, 0.0880, 0.8956)));
}

// Light in nits, encoded as PQ (SMPTE ST 2084, ITU-R BT.2100).
vec3 perceptuallyQuantized(vec3 nits) {
    const float m1 = 2610.0 / 16384.0;
    const float m2 = 2523.0 / 4096.0 * 128.0;
    const float c1 = 3424.0 / 4096.0;
    const float c2 = 2413.0 / 4096.0 * 32.0;
    const float c3 = 2392.0 / 4096.0 * 32.0;
    vec3 y = pow(clamp(nits / 10000.0, 0.0, 1.0), vec3(m1));
    return pow((c1 + c2 * y) / (1.0 + c3 * y), vec3(m2));
}

// `c` rounded to `levels` a channel over a 4 by 4 ordered dither at `pixel`.
vec3 dithered(vec3 c, ivec2 pixel, vec3 levels) {
    const float bayer[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
    ivec2 cell = pixel & 3;
    float threshold = (bayer[cell.y * 4 + cell.x] + 0.5) / 16.0;
    return floor(c * levels + threshold) / levels;
}
