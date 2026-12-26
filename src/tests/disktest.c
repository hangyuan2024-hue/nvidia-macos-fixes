// disktest read FILE SECONDS   reads 3 MB at a time straight from the disk, with short pauses: does a read ever have to wait?
// disktest poke FILE           for ever: a tiny read every 5 ms, so that an answer of the disk that was overlooked is noticed with the next one
// disktest take KC NAME OUT    copies one driver of Apple's out of the kernel collection (only used if the small driver does not find its place)
typedef unsigned long size_t; typedef unsigned long long u64; typedef unsigned u32; typedef unsigned char u8;
typedef struct { long s, ns; } Spec;
extern int printf(const char *, ...), open(const char *, int, ...), close(int), fcntl(int, int, ...), nanosleep(const Spec *, Spec *), strcmp(const char *, const char *), fflush(void *), getpagesize(void);
extern long pread(int, void *, size_t, long long), write(int, const void *, size_t); extern int fsync(int); extern long long lseek(int, long long, int); extern void *valloc(size_t); extern double atof(const char *); extern void qsort(void *, size_t, size_t, int (*)(const void *, const void *));
extern u64 clock_gettime_nsec_np(int); extern void _exit(int) __attribute__((noreturn)); extern int memcmp(const void *, const void *, size_t);
static double now(void) { return (double)clock_gettime_nsec_np(8) / 1e6; }   // CLOCK_UPTIME_RAW, in ms
static void rest(double ms) { const Spec d = { (long)(ms / 1000), (long)(ms * 1e6) % 1000000000 }; nanosleep(&d, 0); }
static int cmp(const void *a, const void *b) { const double x = *(const double *)a, y = *(const double *)b; return (x > y) - (x < y); }
static int reading(const char *path, double secs)
{
    enum { ONE = 3 << 20, MOST = 8192 }; static double v[MOST]; char *b = valloc(ONE); const int f = open(path, 0); if (f < 0 || !b) { printf("STOP the file cannot be read\n"); return 3; }
    fcntl(f, 48, 1); const long long z = lseek(f, 0, 2); if (z < ONE) { printf("STOP the file is too short\n"); return 3; }
    long long at = 0; int n = 0, slow = 0, over = 0, listed = 0; double waits = 0; const double t0 = now(), end = t0 + secs * 1000;
    while (now() < end && n < MOST) {
        if (at + ONE > z) at = 0;
        const double t = now(); const long g = pread(f, b, ONE, at); const double e = now(); if (g != ONE) { printf("STOP reading ends at %lld\n", at); return 3; }
        v[n++] = e - t; at += ONE; over += e - t > 5; if (e - t > 40) { slow++; waits += e - t; if (listed++ < 24) printf("WAIT at %.3f s: %.0f ms\n", (t - t0) / 1000, e - t); }
        rest(12);
    }
    close(f); if (!n) return 3; qsort(v, (size_t)n, sizeof *v, cmp);
    printf("READ times %d typical_ms %.2f late_ms %.2f worst_ms %.1f slow %d waited_ms %.0f over5 %d\n", n, v[n / 2], v[n * 99 / 100], v[n - 1], slow, waits, over); return 0;
}
static int poke(const char *path)   // the file is written anew, past the cache: what the system still has in memory would not be read from the disk
{
    enum { ONE = 1 << 20 }; u64 *b = valloc(ONE), x = 88172645463325252ull; const int f = open(path, 0x602, 0644); if (f < 0 || !b) return 3; fcntl(f, 48, 1); const long long z = 8ll * ONE / 4096;
    for (int i = 0; i < 8; i++) { for (int k = 0; k < ONE / 8; k++) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; b[k] = x; } if (write(f, b, ONE) != ONE) return 3; }
    fsync(f);
    for (;;) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; if (pread(f, b, 4096, (long long)(x % (u64)z) * 4096) != 4096) return 3; rest(5); }
}
static int all(int f, void *p, size_t n, long long at) { u8 *q = p; while (n) { const long g = pread(f, q, n, at); if (g <= 0) return 0; q += g; at += g; n -= (size_t)g; } return 1; }
static int put(int o, int f, u64 at, u64 n)   // n bytes of f, from at
{
    static u8 b[65536]; while (n) { const size_t k = n < sizeof b ? (size_t)n : sizeof b; if (!all(f, b, k, (long long)at) || write(o, b, k) != (long)k) return 0; at += k; n -= k; } return 1;
}
static int take(const char *kc, const char *name, const char *out)   // its load commands, its segments but the last (which all drivers share), its symbols and their names
{
    static u8 c[1 << 20], h[1 << 16]; const int f = open(kc, 0); u32 w[8]; if (f < 0 || !all(f, w, 32, 0) || w[0] != 0xfeedfacf || w[5] > sizeof c || !all(f, c, w[5], 32)) { printf("STOP the collection cannot be read\n"); return 3; }
    u32 at = 0; u64 off = 0; for (u32 i = 0; i < w[4] && at + 32 <= w[5]; i++) { const u32 *l = (const u32 *)(const void *)(c + at); if (l[1] < 8 || at + l[1] > w[5]) break; if (l[0] == 0x80000035u && l[6] < l[1] && !strcmp((const char *)c + at + l[6], name)) { off = *(const u64 *)(const void *)(l + 4); break; } at += l[1]; }
    if (!off || !all(f, h, sizeof h, (long long)off)) { printf("STOP it is not in there\n"); return 3; }
    const u32 *k = (const u32 *)(const void *)h; const u32 z = 32 + k[5]; if (k[0] != 0xfeedfacf || z > sizeof h) return 3;
    const int o = open(out, 0x601, 0644); if (o < 0) return 3; int good = write(o, h, z) == (long)z; u64 sum = z; at = 32;
    for (u32 i = 0; good && i < k[4] && at + 24 <= z; i++) {
        const u32 *l = (const u32 *)(const void *)(h + at); if (l[1] < 8 || at + l[1] > z) break;
        if (l[0] == 0x19 && memcmp(h + at + 8, "__LINKEDIT", 10)) { const u64 *s = (const u64 *)(const void *)(h + at + 24); if (s[3] < 64ull << 20) { good = put(o, f, s[2], s[3]); sum += s[3]; } }
        if (l[0] == 2 && l[3] < 1u << 20 && l[5] < 64u << 20) { good = put(o, f, l[2], l[3] * 16ull) && put(o, f, l[4], l[5]); sum += l[3] * 16ull + l[5]; }
        at += l[1];
    }
    close(o); printf("TAKEN %llu bytes%s\n", sum, good ? "" : ", not all of it"); return good ? 0 : 3;
}
int main(int c, char **v)
{
    int r = 2; if (c == 4 && !strcmp(v[1], "read")) r = reading(v[2], atof(v[3])); else if (c == 3 && !strcmp(v[1], "poke")) r = poke(v[2]); else if (c == 5 && !strcmp(v[1], "take")) r = take(v[2], v[3], v[4]);
    fflush((void *)0); _exit(r);
}
