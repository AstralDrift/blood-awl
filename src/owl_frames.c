/* The owl's pictures, src/owl/{dark,light}/01.png to 18.png (50 to 900 ms), in the program byte for byte. */
#include <stddef.h>
#include <string.h>

#ifdef __APPLE__
#define SECTION ".section __TEXT,__const\n"
#define END(l) ".alt_entry " l "\n" l ":\n.text\n"
#else
#define SECTION ".section .rodata\n"
#define END(l) l ":\n.previous\n"
#endif
#define PNG(v, n)                                                                                                      \
    __asm__(SECTION #v #n ":\n.incbin \"owl/" #v "/" #n ".png\"\n" END(#v #n "_end"));                            \
    extern const unsigned char v##n[] __asm__(#v #n), v##n##_end[] __asm__(#v #n "_end");
#define SET(v)                                                                                                         \
    PNG(v, 01) PNG(v, 02) PNG(v, 03) PNG(v, 04) PNG(v, 05) PNG(v, 06) PNG(v, 07) PNG(v, 08) PNG(v, 09)                 \
    PNG(v, 10) PNG(v, 11) PNG(v, 12) PNG(v, 13) PNG(v, 14) PNG(v, 15) PNG(v, 16) PNG(v, 17) PNG(v, 18)
#define AT(v, n) {v##n, v##n##_end}
#define ALL(v)                                                                                                         \
    {AT(v, 01), AT(v, 02), AT(v, 03), AT(v, 04), AT(v, 05), AT(v, 06), AT(v, 07), AT(v, 08), AT(v, 09),                \
     AT(v, 10), AT(v, 11), AT(v, 12), AT(v, 13), AT(v, 14), AT(v, 15), AT(v, 16), AT(v, 17), AT(v, 18)}
SET(dark)
SET(light)

static const unsigned char *const frames[2][18][2] = {ALL(dark), ALL(light)};

/* Picture `frame` (0 to 17) for a dark or a light ground into `buf`; its length, also when that is more than `cap`. */
long bawl_owl_png(int light, int frame, unsigned char *buf, size_t cap) {
    if (frame < 0 || frame > 17) return -1;
    const unsigned char *const *f = frames[light != 0][frame];
    size_t n = (size_t)(f[1] - f[0]);
    if (n <= cap) memcpy(buf, f[0], n);
    return (long)n;
}
