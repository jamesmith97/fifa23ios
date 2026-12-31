// Enough of the Metal shading language to run framegen.metal as C++ (clang), on one or more CPU threads
#pragma once
#include <algorithm>
#include <cmath>
#include <vector>
template <class T, int N> struct Vec;
template <class T> struct Vec<T, 2> { T x, y; Vec() : x(0), y(0) {} Vec(T a, T b) : x(a), y(b) {} template <class U> explicit Vec(Vec<U, 2> o) : x(T(o.x)), y(T(o.y)) {} };
template <class T> struct Vec<T, 3> { T x, y, z; Vec() : x(0), y(0), z(0) {} explicit Vec(T a) : x(a), y(a), z(a) {} Vec(T a, T b, T c) : x(a), y(b), z(c) {} };
template <class T> struct Vec<T, 4> { union { struct { T x, y, z, w; }; struct { T r; }; Vec<T, 2> xy; Vec<T, 3> rgb; };
    Vec() : x(0), y(0), z(0), w(0) {} Vec(T a, T b, T c, T d) : x(a), y(b), z(c), w(d) {} Vec(Vec<T, 3> v, T d) : x(v.x), y(v.y), z(v.z), w(d) {} };
using float2 = Vec<float, 2>; using float3 = Vec<float, 3>; using float4 = Vec<float, 4>; using int2 = Vec<int, 2>; using uint2 = Vec<unsigned, 2>;
#define OP(o) \
    template <class T> Vec<T, 2> operator o(Vec<T, 2> a, Vec<T, 2> b) { return {T(a.x o b.x), T(a.y o b.y)}; } \
    template <class T, class U> Vec<T, 2> operator o(Vec<T, 2> a, U b) requires std::is_arithmetic_v<U> { return {T(a.x o T(b)), T(a.y o T(b))}; } \
    template <class T> Vec<T, 3> operator o(Vec<T, 3> a, Vec<T, 3> b) { return {a.x o b.x, a.y o b.y, a.z o b.z}; } \
    template <class T> Vec<T, 3> operator o(Vec<T, 3> a, float b) { return {a.x o b, a.y o b, a.z o b}; }
OP(+) OP(-) OP(*) OP(/)
inline float2 operator/(float a, float2 b) { return {a / b.x, a / b.y}; }
inline int2 operator>>(int2 a, int b) { return {a.x >> b, a.y >> b}; }
using std::abs; using std::max;
inline float3 abs(float3 a) { return {std::fabs(a.x), std::fabs(a.y), std::fabs(a.z)}; }
inline float dot(float3 a, float3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline float mix(float a, float b, float t) { return a + (b - a) * t; }
inline float3 mix(float3 a, float3 b, float t) { return a + (b - a) * t; }
inline float smoothstep(float a, float b, float x) { x = std::min(std::max((x - a) / (b - a), 0.f), 1.f); return x * x * (3 - 2 * x); }
inline int2 clamp(int2 p, int2 a, int2 b) { return {std::min(std::max(p.x, a.x), b.x), std::min(std::max(p.y, a.y), b.y)}; }
enum class access { sample, read, write }; enum class filter { linear }; enum class address { clamp_to_edge };
struct sampler { constexpr sampler(filter, address) {} };
struct Image { int w, h; std::vector<float4> p; Image(int w, int h) : w(w), h(h), p(size_t(w) * h) {} };
template <class T, access A> struct texture2d {
    Image *i; texture2d(Image &m) : i(&m) {}
    int get_width() const { return i->w; } int get_height() const { return i->h; }
    float4 read(uint2 q) const { return i->p[size_t(q.y) * i->w + q.x]; }
    void write(float4 v, uint2 q) const { i->p[size_t(q.y) * i->w + q.x] = v; }
    float4 sample(sampler, float2 at) const {
        float x = at.x * i->w - 0.5f, y = at.y * i->h - 0.5f, fx = std::floor(x), fy = std::floor(y), u = x - fx, v = y - fy; float o[4];
        auto g = [&](int X, int Y) -> const float * { X = std::min(std::max(X, 0), i->w - 1); Y = std::min(std::max(Y, 0), i->h - 1); return &i->p[size_t(Y) * i->w + X].x; };
        const float *a = g(int(fx), int(fy)), *b = g(int(fx) + 1, int(fy)), *c = g(int(fx), int(fy) + 1), *d = g(int(fx) + 1, int(fy) + 1);
        for (int k = 0; k < 4; k++) o[k] = (a[k] * (1 - u) + b[k] * u) * (1 - v) + (c[k] * (1 - u) + d[k] * u) * v;
        return {o[0], o[1], o[2], o[3]};
    }
};
#define kernel static
#define constant const
#define device
