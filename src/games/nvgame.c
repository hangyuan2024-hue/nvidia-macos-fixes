// libnvgame: what the Metal driver does differently inside a native Mac game. The plugin loads this file once, before it
// reads any of its switches, in every process that is not part of macOS itself.
//   1. decides whether this process is a game (folder, Info.plist, engine files, or the list in nvgame.conf);
//   2. in a game, gives the driver the switches from nvgame.conf ("[game]", then a section named after the program);
//   3. in a game, "compile this shader and tell me when it is done" no longer stops the game while it compiles: the plugin
//      did that work on the thread that asked;
//   4. in a game, writes one line every ten seconds about how smooth it runs to ~/Library/Logs/nvgame/<program>.log.
// Everything outside the "macOS" part is plain C and is tested on its own.
#include "sys.h"
#define CONF "/Library/GPUBundles/nvmtl/nvgame.conf"
#define MAINCONF "/Library/GPUBundles/nvmtl/nvrm610.conf"

static int starts(const char *s, const char *p) { return !strncmp(s, p, strlen(p)); }
static int ends(const char *s, const char *p) { const size_t a = strlen(s), b = strlen(p); return a >= b && !strcmp(s + a - b, p); }
// ---------- nvgame.conf: "[section]" lines, "KEY=value" lines, and in "[list]" +name / -name
typedef struct { char *text; } conf_t;
static char *slurp(const char *path, size_t max)
{
    FILE *f = fopen(path, "r"); if (!f) return NULL;
    char *b = malloc(max + 1); size_t n = b ? fread(b, 1, max, f) : 0; fclose(f);
    if (b) b[n] = 0;
    return b;
}
static const char *line_end(const char *p) { while (*p && *p != '\n') p++; return p; }
static int same(const char *b, const char *e, const char *s) { const size_t n = strlen(s); return (size_t)(e - b) == n && !strncmp(b, s, n); }
static void trim(const char **b, const char **e)
{
    while (*b < *e && (**b == ' ' || **b == '\t')) (*b)++;
    while (*e > *b && ((*e)[-1] == ' ' || (*e)[-1] == '\t' || (*e)[-1] == '\r')) (*e)--;
}
// +1: listed as a game, -1: listed as not a game, 0: not listed
static int listed(const char *text, const char *me, const char *bid)
{
    int in = 0, r = 0;
    for (const char *p = text; p && *p; ) {
        const char *b = p, *e = line_end(p); p = *e ? e + 1 : e; trim(&b, &e);
        if (b == e || *b == '#') continue;
        if (*b == '[') { in = same(b, e, "[list]"); continue; }
        if (!in || (*b != '+' && *b != '-')) continue;
        const int v = *b == '+' ? 1 : -1; b++; trim(&b, &e);
        if (b < e && (same(b, e, me) || (*bid && same(b, e, bid)))) r = v;
    }
    return r;
}
static int key_ok(const char *k, size_t n)
{
    if (!((n > 6 && !strncmp(k, "NVMTL_", 6)) || (n > 4 && !strncmp(k, "NVK_", 4)) || (n > 5 && !strncmp(k, "NVRM_", 5)))) return 0;
    for (size_t i = 0; i < n; i++) if (!((k[i] >= 'A' && k[i] <= 'Z') || (k[i] >= '0' && k[i] <= '9') || k[i] == '_')) return 0;
    return 1;
}
// is KEY set in the user's own block of the driver's main settings file? then the user's value stays
static int users_own(const char *text, const char *key)
{
    int mine = 0;
    for (const char *p = text; p && *p; ) {
        const char *b = p, *e = line_end(p); p = *e ? e + 1 : e; trim(&b, &e);
        if ((size_t)(e - b) >= 37 && !strncmp(b, "# --- my settings, kept on update ---", 37)) { mine = 1; continue; }
        if ((size_t)(e - b) >= 25 && !strncmp(b, "# --- end my settings ---", 25)) { mine = 0; continue; }
        const size_t n = strlen(key);
        if (mine && (size_t)(e - b) > n && !strncmp(b, key, n) && b[n] == '=') return 1;
    }
    return 0;
}
// sets the switches of one section; what the process or an earlier, more specific section already set is left alone
static int apply(const char *text, const char *section, const char *mainconf, char *rec, size_t cap)
{
    int in = 0, n = 0; char want[200]; snprintf(want, sizeof want, "[%s]", section);
    for (const char *p = text; p && *p; ) {
        const char *b = p, *e = line_end(p); p = *e ? e + 1 : e; trim(&b, &e);
        if (b == e || *b == '#') continue;
        if (*b == '[') { in = same(b, e, want); continue; }
        if (!in) continue;
        const char *q = b; while (q < e && *q != '=') q++;
        const char *ke = q, *vb = q < e ? q + 1 : e, *ve = e; const char *kb = b; trim(&kb, &ke); trim(&vb, &ve);
        if (q == e || !key_ok(kb, (size_t)(ke - kb)) || ke - kb > 60 || vb == ve || ve - vb > 160) continue;
        char k[64], v[164]; memcpy(k, kb, (size_t)(ke - kb)); k[ke - kb] = 0; memcpy(v, vb, (size_t)(ve - vb)); v[ve - vb] = 0;
        if (getenv(k) || (mainconf && users_own(mainconf, k)) || setenv(k, v, 1)) continue;
        n++; const size_t l = strlen(rec); if (l + 230 < cap) snprintf(rec + l, cap - l, " %s=%s", k, v);
    }
    return n;
}
// ---------- is it a game?
static const char *not_a_game(const char *me)   // helpers and shops that live next to games
{
    static const char *const part[] = { "Helper", "CrashReport", "CrashHandler", "CrashSender", "Updater", "updater", "Uninstall" };
    static const char *const whole[] = { "steam_osx", "Epic Games Launcher", "Battle.net", "GOG Galaxy", "Heroic", "CrossOver", "WindowServer", "Xcode", "Unity", "Unity Hub", "UnrealEditor" };
    for (unsigned i = 0; i < sizeof part / sizeof *part; i++) if (strstr(me, part[i])) return part[i];
    for (unsigned i = 0; i < sizeof whole / sizeof *whole; i++) if (!strcmp(me, whole[i])) return whole[i];
    return starts(me, "wine") || ends(me, ".exe") ? "wine" : NULL;
}
static const char *by_folder(const char *exe)
{
    static const char *const d[] = { "/steamapps/common/", "/Epic Games/", "/GOG Games/", "/Heroic/", "/Games/", "/itch/apps/", "/Riot Games/", "/League of Legends.app/", "/Roblox" };
    for (unsigned i = 0; i < sizeof d / sizeof *d; i++) if (strstr(exe, d[i])) return d[i];
    return NULL;
}
static const char *by_files(const char *exe, int (*there)(const char *))
{
    static const char *const f[] = { "Contents/Frameworks/UnityPlayer.dylib", "Contents/Resources/Data/globalgamemanagers", "Contents/Resources/Data/data.unity3d",
        "Contents/UE4", "Contents/UE5", "Contents/Frameworks/libsteam_api.dylib", "Contents/MacOS/libsteam_api.dylib", "Contents/Frameworks/steam_api.bundle", "Contents/Frameworks/libGalaxy64.dylib" };
    char p[1400]; const char *m = strstr(exe, "/Contents/MacOS/"); if (!m || (size_t)(m - exe) > 1200) return NULL;
    for (const char *q = m; (q = strstr(q + 1, "/Contents/MacOS/")) && (size_t)(q - exe) <= 1200; ) m = q;
    for (unsigned i = 0; i < sizeof f / sizeof *f; i++) {
        snprintf(p, sizeof p, "%.*s/%s", (int)(m - exe), exe, f[i]); if (there(p)) return f[i];
    }
    const char *name = m + 16; snprintf(p, sizeof p, "%.*s/Contents/Resources/%.120s.pck", (int)(m - exe), exe, name);
    return there(p) ? "Godot" : NULL;
}
static int category_is_game(const char *c) { return starts(c, "public.app-category.") && ends(c, "games"); }
// ---------- smoothness of one stretch of play
#define NF 4096
typedef struct { uint32_t us[NF]; unsigned n, ecore; uint64_t wait_us, start, spv; } stretch;
static int up(const void *a, const void *b) { const uint32_t x = *(const uint32_t *)a, y = *(const uint32_t *)b; return x < y ? -1 : x > y; }
// one line: frames per second, what the slowest 1 % of frames amount to, the longest frame, frames longer than twice the usual one
static int describe(stretch *s, char *out, size_t cap)
{
    if (s->n < 2) return 0;
    uint64_t sum = 0; for (unsigned i = 0; i < s->n; i++) sum += s->us[i];
    qsort(s->us, s->n, sizeof *s->us, up);
    const uint32_t mid = s->us[s->n / 2], worst = s->us[s->n - 1]; unsigned k = s->n / 100, slow = 0; if (!k) k = 1;
    uint64_t tail = 0; for (unsigned i = s->n - k; i < s->n; i++) tail += s->us[i];
    for (unsigned i = 0; i < s->n; i++) slow += s->us[i] > 2 * mid;
    const uint64_t fps10 = sum ? 10000000ull * s->n / sum : 0, low10 = tail ? 10000000ull * k / tail : 0;
    return snprintf(out, cap, "fps %u.%u low1 %u.%u usual %u.%02u worst %u.%u slow %u/%u wait %u ecore %u shaders %u",
        (unsigned)(fps10 / 10), (unsigned)(fps10 % 10), (unsigned)(low10 / 10), (unsigned)(low10 % 10), mid / 1000, mid % 1000 / 10, worst / 1000, worst % 1000 / 100,
        slow, s->n, (unsigned)(sum ? 100 * s->wait_us / sum : 0), 100 * s->ecore / s->n, (unsigned)s->spv);
}
#ifndef TESTING
// ---------- macOS
static stretch *g_s, *g_spare; static volatile const uint64_t *g_spv; static uint64_t g_spv0; static id g_layer; static uint64_t g_last;
static os_unfair_lock g_lock; static char g_log[700]; static id (*g_next)(id, SEL); static int g_hybrid;
static void put_line(const char *s)
{
    if (!g_log[0]) return;
    FILE *f = fopen(g_log, "a"); if (!f) return;
    fprintf(f, "%s\n", s); fclose(f);
}
static void now_text(char *o, size_t cap, const char *fmt) { time_t t = time(NULL); struct tm m; localtime_r(&t, &m); strftime(o, cap, fmt, &m); }
static void write_stretch(void *p)
{
    stretch *s = p; char d[300], t[32], l[360];
    if (describe(s, d, sizeof d)) { now_text(t, sizeof t, "%H:%M:%S"); snprintf(l, sizeof l, "%s %s", t, d); put_line(l); }
    memset(s, 0, sizeof *s);
    os_unfair_lock_lock(&g_lock); stretch *drop = g_spare; g_spare = s; os_unfair_lock_unlock(&g_lock); free(drop);
}
static void at_exit(void)
{
    os_unfair_lock_lock(&g_lock); stretch *s = g_s; g_s = NULL; os_unfair_lock_unlock(&g_lock);
    if (s) { if (g_spv) s->spv = *g_spv - g_spv0; write_stretch(s); }
}
static int on_ecore(void)
{
    if (!g_hybrid) return 0;
    uint32_t a = 0x1a, b, c = 0, d; __asm__ volatile("cpuid" : "+a"(a), "=b"(b), "+c"(c), "=d"(d));
    return a >> 24 == 0x20;
}
static id next_drawable(id layer, SEL sel)
{
    const uint64_t t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW); const id r = g_next(layer, sel);
    const uint64_t t1 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW); stretch *full = NULL;
    os_unfair_lock_lock(&g_lock);
    if (layer != g_layer && (!g_layer || t1 - g_last > 2000000000ull)) { g_layer = layer; g_last = 0; }   // follow the window that is being drawn
    if (layer == g_layer) {
        if (!g_s) { g_s = g_spare; g_spare = NULL; if (!g_s) g_s = calloc(1, sizeof *g_s); if (g_s) { g_s->start = t1; g_spv0 = g_spv ? *g_spv : 0; } }
        else if (g_s->n < NF && g_last && t1 - g_last < 5000000000ull) {
            g_s->us[g_s->n++] = (uint32_t)((t1 - g_last) / 1000); g_s->wait_us += (t1 - t0) / 1000; g_s->ecore += (unsigned)on_ecore();
        }
        g_last = t1;
        if (g_s && (g_s->n == NF || t1 - g_s->start >= 10000000000ull)) { full = g_s; g_s = NULL; if (g_spv) full->spv = *g_spv - g_spv0; }
    }
    os_unfair_lock_unlock(&g_lock);
    if (full) dispatch_async_f(dispatch_get_global_queue(0x11, 0), full, write_stretch);   // utility: never on the game's own thread
    return r;
}
// ---------- shader requests with a completion handler run in the background, at most six at a time
typedef struct { id me, a, b; void *done; SEL sync; } request;
#define SEND(T, ...) ((T (*)(id, SEL, ##__VA_ARGS__))objc_msgSend)
static void *g_lane[6]; static uint32_t g_turn;
static id copied(id o) { return o ? SEND(id)(o, sel_registerName("copy")) : NULL; }
static void run_request(void *p)
{
    request *r = p; void *pool = objc_autoreleasePoolPush(); id e = NULL;
    const id made = SEND(id, id, id, id *)(r->me, r->sync, r->a, r->b, &e);
    if (r->done) ((void (*)(void *, id, id))((void **)r->done)[2])(r->done, made, e);
    objc_release(made); objc_release(r->a); objc_release(r->b); if (r->done) _Block_release(r->done); objc_release(r->me); free(r); objc_autoreleasePoolPop(pool);
}
static void later(id me, const char *sync, id a, id b, void *done)
{
    request *r = calloc(1, sizeof *r); if (!r) return;
    r->me = objc_retain(me); r->a = copied(a); r->b = copied(b); r->done = done ? _Block_copy(done) : NULL; r->sync = sel_registerName(sync);
    dispatch_async_f(g_lane[__atomic_fetch_add(&g_turn, 1, __ATOMIC_RELAXED) % 6], r, run_request);
}
static void library_later(id me, SEL s, id source, id options, void *done) { (void)s; later(me, "newLibraryWithSource:options:error:", source, options, done); }
static void function_later(id me, SEL s, id name, id values, void *done) { (void)s; if (done) later(me, "newFunctionWithName:constantValues:error:", name, values, done); }
static int background_shaders(void)
{
    const Class d = objc_getClass("NVMTLDevice"), l = objc_getClass("NVMTLLibrary");
    const Method a = d ? class_getInstanceMethod(d, sel_registerName("newLibraryWithSource:options:completionHandler:")) : NULL, b = l ? class_getInstanceMethod(l, sel_registerName("newFunctionWithName:constantValues:completionHandler:")) : NULL;
    if (!a || !b) return 0;
    void *attr = dispatch_queue_attr_make_with_qos_class(NULL, 0x19, 0);   // user initiated, one after another within a lane
    for (int i = 0; i < 6; i++) if (!(g_lane[i] = dispatch_queue_create("nvgame.shaders", attr))) return 0;
    method_setImplementation(a, (IMP)library_later); method_setImplementation(b, (IMP)function_later); return 1;
}
static int there(const char *p) { return access(p, 0) == 0; }
static int info_says_game(char *cat, size_t cap)
{
    CFTypeRef b = CFBundleGetMainBundle(); int yes = 0; cat[0] = 0; if (!b) return 0;
    CFTypeRef k = CFStringCreateWithCString(NULL, "LSApplicationCategoryType", 0x08000100), v = k ? CFBundleGetValueForInfoDictionaryKey(b, k) : NULL;
    if (v && CFGetTypeID(v) == CFStringGetTypeID() && CFStringGetCString(v, cat, (long)cap, 0x08000100)) yes = category_is_game(cat);
    if (k) CFRelease(k);
    static const char *const keys[] = { "LSSupportsGameMode", "GCSupportsGameMode" };
    for (int i = 0; i < 2 && !yes; i++) {
        k = CFStringCreateWithCString(NULL, keys[i], 0x08000100); v = k ? CFBundleGetValueForInfoDictionaryKey(b, k) : NULL;
        if (v && CFGetTypeID(v) == CFBooleanGetTypeID() && CFBooleanGetValue(v)) { yes = 1; snprintf(cat, cap, "%s", keys[i]); }
        if (k) CFRelease(k);
    }
    return yes;
}
__attribute__((visibility("default"))) void nvgame_settle(const char *me, const char *bid, const uint64_t *spv_misses)
{
    static int done; if (done) return; done = 1;
    if (!me || !*me) return;
    if (!bid) bid = "";
    char exe[1200]; uint32_t n = sizeof exe; if (_NSGetExecutablePath(exe, &n)) return;
    char *conf = slurp(CONF, 65536); if (!conf) return;   // no file: nothing changes
    const int l = listed(conf, me, bid); const char *why = NULL; char cat[128] = "";
    if (l > 0) why = "listed";
    else if (l == 0 && !not_a_game(me)) { why = by_folder(exe); if (!why) why = by_files(exe, there); if (!why && info_says_game(cat, sizeof cat)) why = cat; }
    if (!why) { free(conf); return; }
    char *mainconf = slurp(MAINCONF, 65536), rec[1500] = "";
    if (*bid) apply(conf, bid, mainconf, rec, sizeof rec);
    apply(conf, me, mainconf, rec, sizeof rec); apply(conf, "game", mainconf, rec, sizeof rec);
    free(mainconf); free(conf);
    const char *home = getenv("HOME"); char dir[600], t[32], head[2600];
    if (home && *home && strlen(home) < 400) {
        snprintf(dir, sizeof dir, "%s/Library/Logs", home); mkdir(dir, 0755); snprintf(dir, sizeof dir, "%s/Library/Logs/nvgame", home); mkdir(dir, 0755);
        char name[64]; unsigned j = 0; for (const char *c = me; *c && j < 60; c++) name[j++] = *c == '/' || *c == ':' ? '_' : *c; name[j] = 0;
        snprintf(g_log, sizeof g_log, "%s/%s.log", dir, name);
        FILE *f = fopen(g_log, "r"); if (f) { fseek(f, 0, 2); const long z = ftell(f); fclose(f); if (z > 1000000) unlink(g_log); }
        now_text(t, sizeof t, "%Y-%m-%d %H:%M:%S");
        snprintf(head, sizeof head, "== %s %s (%s) game: %s |%s", t, me, bid, why, rec); put_line(head);
    }
    const char *bg = getenv("NVMTL_NVGAME_ASYNC"); if (bg && *bg == '1') put_line(background_shaders() ? "(shader requests run in the background)" : "(shader requests stay as they are)");
    g_spv = spv_misses; { uint32_t a = 7, b, c = 0, d; __asm__ volatile("cpuid" : "+a"(a), "=b"(b), "+c"(c), "=d"(d)); g_hybrid = d >> 15 & 1; }
    Class layer = objc_getClass("CAMetalLayer"); Method m = layer ? class_getInstanceMethod(layer, sel_registerName("nextDrawable")) : NULL;
    if (m && g_log[0]) { g_next = (id (*)(id, SEL))method_getImplementation(m); method_setImplementation(m, (IMP)next_drawable); atexit(at_exit); }
    else put_line("(no window layer yet: no smoothness lines)");
}
#endif
