// What the driver's encoders lack: listen to the bit rate the program asks for. Runs inside libnvenc_{h264,hevc}_ga10x.dylib, once per picture, with the session locked.
typedef const void *ref; typedef unsigned long size;
#define H extern __attribute__((visibility("hidden")))
H int c_lock(void *); H int c_mutex_init(void *, const void *); H void c_bzero(void *, size); H size c_typeid(ref); H size c_num_id(void); H size c_bool_id(void); H size c_str_id(void); H unsigned char c_num(ref, long, void *); H unsigned char c_bool(ref); H const char *c_cstr(ref, unsigned);
H unsigned char c_equal(ref, ref); H ref c_array(ref, const ref *, long, const void *); H long c_count(ref); H ref c_at(ref, long); H void c_release(ref); H int c_snprintf(char *, size, const char *, ...); H int c_fprintf(void *, const char *, ...); H char *c_getenv(const char *); H void *c_fopen(const char *, const char *); H int c_fclose(void *); H int c_getpid(void); H int c_clock(int, long *);
H ref *const g_avg, *const g_limit, *const g_rt, *const g_quality;
typedef struct S {
    char old[0xa0];
    double asked, cap, dt, last, start, debt, cp, ci, bits; int np, n, qsum, qlow, qhigh, again, rt, quality, fixed, len; char text[704];
} S;
#define AT(t, o) (*(t *)((char *)s + (o)))
#define QP AT(int, 0x64)
#define GOP AT(int, 0x68)
static const float six[6] = { 1, 0.8908987f, 0.7937005f, 0.7071068f, 0.6299605f, 0.5612310f };
static double weight(int q) { return (double)six[q % 6] / (1 << q / 6); }   // a picture halves in size with every six steps
static int iq(int q) { return (4 * q + 2) / 5; }                          // the engine codes whole pictures this much finer
int rc_new(S *s) { c_bzero((char *)s + 0xa0, sizeof(S) - 0xa0); return c_mutex_init(s, 0); }
void rc_set(S *s, ref key, ref v)
{
    c_lock(s); double x = 0, y = 0; int num = 0; const char *t = 0, *name = c_cstr(key, 0x8000100);
    if (v) {
        const size ty = c_typeid(v);
        if (ty == c_num_id()) num = c_num(v, 13, &x);
        else if (ty == c_bool_id()) { num = 1; x = c_bool(v) != 0; }
        else if (ty == c_str_id()) t = c_cstr(v, 0x8000100);
        else if (c_equal(key, *g_limit)) {   // at most this many bytes in this many seconds
            ref e = c_array(0, 0, 0, 0); const int list = e && c_typeid(e) == ty; if (e) c_release(e);
            if (list && c_count(v) >= 2 && c_num(c_at(v, 0), 13, &x) && c_num(c_at(v, 1), 13, &y) && y > 0) { num = 1; x = x * 8 / y; s->cap = x > 0 ? x : 0; }
        }
    }
    if (num) { if (c_equal(key, *g_avg)) s->asked = x > 0 ? x : 0; else if (c_equal(key, *g_rt)) s->rt = x != 0; else if (c_equal(key, *g_quality)) { s->quality = 1; s->fixed = 0; } }
    char *p = s->text + s->len; const int room = (int)sizeof s->text - s->len; if (!name || room < 100) return;
    s->len += t ? c_snprintf(p, 100, " %.40s=%.40s", name, t) : num ? c_snprintf(p, 100, " %.40s=%.7g", name, x) : c_snprintf(p, 100, " %.40s", name);
}
typedef struct { long v; int scale; unsigned flags; long epoch; } Time;
static double secs(const Time *t) { return (t->flags & 1) && t->scale > 0 ? (double)t->v / t->scale : -1; }
void rc_qp(S *s, const Time *pts, const Time *dur)
{
    const double now = secs(pts), d = secs(dur), step = now - s->last; const int fps = AT(int, 0x6c), gop = GOP < 1 ? 1 : GOP; int q;
    if (!s->n) { s->start = now; s->dt = d > 0 && d < 1 ? d : fps > 0 ? 1.0 / fps : 1.0 / 30; }
    else if (step > 0 && step < 1) s->dt += (step - s->dt) * (s->n < 4 ? 1 : 0.1);
    s->last = now;
    double want = s->asked > 0 ? s->asked * (s->rt ? 1 : 1.3) : s->cap; if (s->cap > 0 && want > s->cap) want = s->cap;
    if (want <= 0) { if (s->quality && !s->fixed) s->fixed = QP; q = s->quality ? s->fixed : s->rt ? 23 : 20; goto out; }
    const double frame = want * s->dt; const int worst = !s->rt && s->asked * s->dt >= 0.05 * AT(int, 0x48) * AT(int, 0x4c) ? 20 : 23;   // only a really small file may look coarser
    s->debt -= frame; if (s->debt < -2 * want) s->debt = -2 * want; if (s->debt > want) s->debt = want;
    if (s->cp <= 0) q = 20;
    else {
        const double room = frame * (1 - s->debt / (4 * want)) * gop; for (q = 14; q < worst && s->ci * weight(iq(q)) + (gop - 1) * s->cp * weight(q) > room; q++) ;
        if (q > QP + 1) q = QP + 1; if (q < QP - 1) q = QP - 1;
    }
out: {   // one picture must fit into the engine's output buffer
        const long px = (long)AT(int, 0x48) * AT(int, 0x4c); const double full = 0.7 * 8 * (px > 0x400000 ? px : 0x400000); while (q < 40 && (s->cp * weight(q) > full || s->ci * weight(iq(q)) > full)) q++;
    }
    QP = q; if (!s->n || q < s->qlow) s->qlow = q; if (!s->n || q > s->qhigh) s->qhigh = q; s->qsum += q; s->n++;
}
int rc_again(S *s, int tries)   // the engine could not finish this picture (it did not fit): once more, coarser, where the driver used to give up the whole film
{
    int *dead = (int *)(AT(char *, 0x50) + DEAD); if (tries >= 2 || !*dead) return -1; *dead = 0; s->again++; const int q = QP + (tries ? 14 : 8); return QP = q > 45 ? 45 : q;
}
void rc_done(S *s, size bytes, int idr)
{
    double c = (double)(long)bytes * 8; s->bits += c; s->debt += c;
    if (idr) { c /= weight(iq(QP)); s->ci = s->ci > 0 ? (s->ci + c) / 2 : c; if (s->cp <= 0) s->cp = c / 8; return; }
    c /= weight(QP); double f = 6 * s->dt; if (f > 0.5) f = 0.5; if (s->np < 8) f = 1.0 / (s->np + 1); else if (c > 3 * s->cp) c = 3 * s->cp;   // a cut: one big picture says little about the next ones
    s->cp += (c - s->cp) * f; s->np++;
}
void rc_log(S *s)
{
    if (s->n) {
        char p[600]; long t[2] = { 0, 0 }; const char *d = c_getenv("TMPDIR"); c_snprintf(p, sizeof p, "%s/nvenc.log", d ? d : "/tmp"); void *f = c_fopen(p, "a"); double len = s->last - s->start + s->dt; if (!(len > 0)) len = s->n * s->dt; c_clock(0, t);
        if (f) { c_fprintf(f, "%ld " NAME " %dx%d pictures %d keys %d errors %d seconds %.2f ms %.2f gop %d fps %d got %.0f qp %.2f from %d to %d again %d pid %d asked%s\n", t[0], AT(int, 0x48), AT(int, 0x4c), s->n, AT(int, 0x8c), AT(int, 0x90), len, AT(double, 0x98) / s->n, GOP, AT(int, 0x6c), s->bits / len, (double)s->qsum / s->n, s->qlow, s->qhigh, s->again, c_getpid(), s->text); c_fclose(f); }
    }
    const double keep[2] = { s->asked, s->cap }; const int len = s->len, rt = s->rt, quality = s->quality, fixed = s->fixed; char *z = (char *)&s->asked; c_bzero(z, (size)((char *)s->text - z)); s->asked = keep[0]; s->cap = keep[1]; s->len = len; s->rt = rt; s->quality = quality; s->fixed = fixed;
}
