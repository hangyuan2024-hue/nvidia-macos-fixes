// two additions to the Metal half: a shader made with constants waits for its dynamic library, and that library is found relative to the app
typedef unsigned long size_t; typedef void *id; typedef const void *SEL;
#define H __attribute__((visibility("hidden"))) extern
H id (*const got_msgSend)(id, SEL, ...); H const id got_NSString; H const SEL sel_UTF8String, sel_stringWithUTF8String, sel_objectAtIndexedSubscript;
H const char *exe_path(void); H int c_access(const char *, int); H id c_assoc(id, const void *); H const char key_file; H int c_snprintf(char *, size_t, const char *, ...);
H char *c_strrchr(const char *, int); H char *c_strstr(const char *, const char *); H signed char needs_visible_link(id, id);
#define TEXT(o) (((const char *(*)(id, SEL))got_msgSend)((o), sel_UTF8String))
// the driver looked at the shader's code only for visible functions; a table of functions from a dynamic library needs the same wait
__attribute__((section(".text.a"))) signed char nv_waits(id air, id err)
{
    const char *t = air ? TEXT(air) : 0;
    if (t && c_strstr(t, "@air.dyld_flat_table")) return 1;
    return needs_visible_link(air, err);
}
__attribute__((section(".text.b"))) id nv_where(id name, id lib)     // "@executable_path/x.metallib" -> the file beside the program, or beside the library that asks
{
    char b[1024]; const char *n = TEXT(name), *tail, *base, *end, *libp = 0; if (!n || *n != '@') return name;
    const char *last = c_strrchr(n, '/'); if (!last) return name;
    id a = lib ? c_assoc(lib, &key_file) : 0; if (a) { a = got_msgSend(a, sel_objectAtIndexedSubscript, 0ul); if (a) libp = TEXT(a); }
    for (tail = n; *tail != '/'; tail++) {}
    base = n[1] == 'e' ? exe_path() : libp;
    for (int i = 0; i < 2; i++, base = libp, tail = last) {
        if (!base || !(end = c_strrchr(base, '/'))) continue;
        c_snprintf(b, sizeof b, "%.*s%s", (int)(end - base), base, tail);
        if (!c_access(b, 4)) return got_msgSend(got_NSString, sel_stringWithUTF8String, b);
    }
    return name;
}
