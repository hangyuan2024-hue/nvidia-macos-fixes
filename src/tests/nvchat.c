// nvchat: talk to a local model. The model sits on the graphics card only while it is needed: some seconds after an answer the part that holds it ends,
// so all of its graphics memory goes back to the desktop, the video player and the video editor; the next question loads it again while it is being typed.
//   nvchat MODEL [-c TOKENS] [-idle SECONDS] [-mem PROGRAM]     talk
//   nvchat MODEL --ask QUESTION                                  one answer, then the times
//   nvchat MODEL --busy SECONDS | --hold SECONDS                 write without a pause | loaded but silent (to measure what that does to a video)
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/select.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include "llama.h"
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (double)t.tv_sec + (double)t.tv_nsec * 1e-9; }
static int all(int fd, void *p, size_t n, int out) { char *b = p; while (n) { ssize_t k = out ? write(fd, b, n) : read(fd, b, n); if (k < 0 && errno == EINTR) continue; if (k <= 0) return -1; b += k; n -= (size_t)k; } return 0; }
static int put(int fd, char kind, const void *p, uint32_t n) { char h[5]; h[0] = kind; memcpy(h + 1, &n, 4); return all(fd, h, 5, 1) || (n && all(fd, (void *)(uintptr_t)p, n, 1)) ? -1 : 0; }
// ==================== the part with the model (a program of its own) ====================
static volatile sig_atomic_t stop_now; static void on_stop(int s) { (void)s; stop_now = 1; }
static void quiet(enum ggml_log_level l, const char *t, void *u) { (void)u; if (l != GGML_LOG_LEVEL_DEBUG) fputs(t, stderr); }
static float *score; static int top[20];
static int pick(const float *lg, int nv, const llama_token *have, int n, double *seed)   // the likely words, a little chance, and no word again and again
{
    memcpy(score, lg, (size_t)nv * sizeof *lg); for (int i = n > 64 ? n - 64 : 0; i < n; i++) { int seen = 0; for (int k = n > 64 ? n - 64 : 0; k < i; k++) seen |= have[k] == have[i]; if (!seen) score[have[i]] -= 1.5f; }
    int k = 0; for (int i = 0; i < nv; i++) if (k < 20 || score[i] > score[top[19]]) { int j = k < 20 ? k++ : 19; while (j > 0 && score[top[j - 1]] < score[i]) { top[j] = top[j - 1]; j--; } top[j] = i; }
    double p[20], sum = 0, cut = 0; for (int i = 0; i < k; i++) sum += p[i] = __builtin_exp((double)(score[top[i]] - score[top[0]]) / 0.7);
    int m = 0; while (m < k && (m == 0 || cut < 0.8 * sum)) cut += p[m++];
    uint64_t s; memcpy(&s, seed, 8); s ^= s << 13; s ^= s >> 7; s ^= s << 17; memcpy(seed, &s, 8); double r = (double)(s >> 12) / 4503599627370496.0 * cut; for (int i = 0; i < m; i++) if ((r -= p[i]) < 0) return top[i]; return top[m - 1];
}
static int engine(const char *path, int nctx, int in, int out)
{
    signal(SIGINT, on_stop); signal(SIGPIPE, SIG_IGN); llama_log_set(quiet, 0); const double t0 = now(); ggml_backend_load_all(); llama_backend_init();
    struct llama_model_params mp = llama_model_default_params(); mp.n_gpu_layers = 99; struct llama_model *m = llama_model_load_from_file(path, mp); if (!m) { put(out, 'E', "model", 5); return 1; }
    struct llama_context_params cp = llama_context_default_params(); cp.n_ctx = (uint32_t)nctx; cp.n_batch = 512; cp.n_ubatch = 128; cp.n_threads = cp.n_threads_batch = getenv("NVCHAT_THREADS") ? atoi(getenv("NVCHAT_THREADS")) : 4; cp.type_k = cp.type_v = GGML_TYPE_F16; const char *fa = getenv("LLAMA_ARG_FLASH_ATTN"); cp.flash_attn_type = fa && !strcmp(fa, "on") ? LLAMA_FLASH_ATTN_TYPE_ENABLED : LLAMA_FLASH_ATTN_TYPE_DISABLED; cp.no_perf = true;
    struct llama_context *c = llama_init_from_model(m, cp); if (!c) { put(out, 'E', "context", 7); return 1; }
    const struct llama_vocab *v = llama_model_get_vocab(m); const int nv = llama_vocab_n_tokens(v); score = malloc((size_t)nv * sizeof *score); llama_token *have = malloc((size_t)nctx * 2 * sizeof *have), *want = malloc((size_t)nctx * 2 * sizeof *want); int nh = 0;
    uint64_t sd = (uint64_t)(t0 * 1e6) ^ ((uint64_t)getpid() << 32) | 1; double seed; memcpy(&seed, &sd, 8); char b[256]; int k = snprintf(b, sizeof b, "%.2f", now() - t0); put(out, 'R', b, (uint32_t)k);
    char h[5]; uint32_t n; char *text = 0;
    while (!all(in, h, 5, 0)) {
        memcpy(&n, h + 1, 4); if (n > 8000000) return 1; text = realloc(text, n + 1); if (all(in, text, n, 0)) break; text[n] = 0; const int most = atoi(text); const char *q = strchr(text, '\n') + 1; stop_now = 0; const double t1 = now();   // "MOST\n" then the conversation
        int nw = llama_tokenize(v, q, (int)strlen(q), want, nctx * 2, false, true); if (nw <= 0 || nw > nctx - 400) { put(out, 'L', 0, 0); continue; }
        int same = 0; while (same < nh && same < nw - 1 && have[same] == want[same]) same++;
        if (!llama_memory_seq_rm(llama_get_memory(c), 0, same, -1)) { llama_memory_clear(llama_get_memory(c), true); same = 0; }
        memcpy(have, want, (size_t)nw * sizeof *want); int bad = 0; for (int i = same; i < nw && !bad && !stop_now; i += 512) bad = llama_decode(c, llama_batch_get_one(want + i, nw - i < 512 ? nw - i : 512)); nh = bad || stop_now ? 0 : nw;
        double t2 = now(); int made = 0; while (!bad && !stop_now && nh < nctx - 1 && made < most) {
            const float *lg = llama_get_logits_ith(c, -1); if (!lg) { bad = 99; break; } if (!made) t2 = now(); llama_token t = pick(lg, nv, have, nh, &seed); if (llama_vocab_is_eog(v, t)) break;
            const int z = llama_token_to_piece(v, t, b, sizeof b, 0, false); if (z > 0 && put(out, 'T', b, (uint32_t)z)) return 1; have[nh++] = t; made++; bad = llama_decode(c, llama_batch_get_one(&t, 1));
        }
        if (nh == 0) llama_memory_clear(llama_get_memory(c), true);
        if (bad) { nh = 0; llama_memory_clear(llama_get_memory(c), true); k = snprintf(b, sizeof b, "decode %d", bad); put(out, 'E', b, (uint32_t)k); continue; }
        const double t3 = now(); k = snprintf(b, sizeof b, "read %d kept %d first %.2f words %d speed %.1f", nw - same, same, t2 - t1, made, made ? made / (t3 - t2) : 0); put(out, 'D', b, (uint32_t)k);
    }
    return 0;
}
// ==================== the part that talks ====================
static const char *self, *model, *memprog; static int ctx_want = 4096, idle_s = 6, ctx_now; static pid_t eng; static int to = -1, from = -1, ready; static double loaded_s;
static struct termios tty0; static int raw_on; static volatile sig_atomic_t answering, pressed;
static void raw(int on) { if (on && !raw_on && !tcgetattr(0, &tty0)) { struct termios t = tty0; t.c_lflag &= ~(tcflag_t)(ICANON | ECHO); t.c_iflag &= ~(tcflag_t)(ICRNL); t.c_cc[VMIN] = 1; t.c_cc[VTIME] = 0; tcsetattr(0, TCSADRAIN, &t); raw_on = 1; (void)!write(1, "\033[?2004h", 8); } else if (!on && raw_on) { (void)!write(1, "\033[?2004l", 8); tcsetattr(0, TCSADRAIN, &tty0); raw_on = 0; } }
static void drop(void) { if (eng > 0) { close(to); close(from); to = from = -1; int st; double t = now(); while (waitpid(eng, &st, WNOHANG) == 0) { if (now() - t > 1.0) { kill(eng, SIGKILL); waitpid(eng, &st, 0); break; } usleep(10000); } eng = 0; ready = 0; } }
static void on_int(int s) { (void)s; if (answering) { pressed = 1; return; } if (raw_on) { (void)!write(1, "\033[?2004l", 8); tcsetattr(0, TCSANOW, &tty0); } (void)!write(1, "\n", 1); if (eng > 0) kill(eng, SIGKILL); _exit(0); }
static int room(void)      // free graphics memory in MB, or -1
{
    if (!memprog) return -1; char q[1200], l[256]; snprintf(q, sizeof q, "'%s' 2>/dev/null", memprog); FILE *f = popen(q, "r"); int r = -1, t; if (!f) return -1; while (fgets(l, sizeof l, f)) if (sscanf(l, "CARD total %d MB, free %d MB", &t, &r) == 2) break; pclose(f); return r;
}
static int start(void)     // 0 = the model is being loaded
{
    if (eng > 0) return 0; const int r = room(); if (r >= 0 && r < 3300) return r; ctx_now = r >= 0 && r < 4200 && ctx_want > 2048 ? 2048 : ctx_want; int a[2], b[2]; if (pipe(a) || pipe(b)) return 1; for (int i = 0; i < 2; i++) { fcntl(a[i], F_SETFD, FD_CLOEXEC); fcntl(b[i], F_SETFD, FD_CLOEXEC); }
    eng = fork(); if (eng == 0) { char c[16], i[16], o[16]; fcntl(a[0], F_SETFD, 0); fcntl(b[1], F_SETFD, 0); snprintf(c, 16, "%d", ctx_now); snprintf(i, 16, "%d", a[0]); snprintf(o, 16, "%d", b[1]); int z = open("/dev/null", O_RDONLY); dup2(z, 0); dup2(2, 1); execl(self, self, "--engine", model, c, i, o, (char *)0); _exit(127); }
    close(a[0]); close(b[1]); to = a[1]; from = b[0]; ready = 0; return eng > 0 ? 0 : 1;
}
static char *talk; static size_t talk_n, talk_cap; static size_t turns[4096]; static int nturns; static const char *HEAD = "<|im_start|>system\n你是一个乐于助人的助手，用中文简洁地回答。<|im_end|>\n";
static void add(const char *s, size_t n) { if (talk_n + n + 1 > talk_cap) talk = realloc(talk, talk_cap = (talk_n + n + 1) * 2); memcpy(talk + talk_n, s, n); talk_n += n; talk[talk_n] = 0; }
#define ADD(t) add(t, sizeof(t) - 1)
static void forget(void) { if (nturns < 2) return; const size_t a = turns[0], z = turns[1]; memmove(talk + a, talk + z, talk_n - z + 1); talk_n -= z - a; for (int i = 1; i < nturns; i++) turns[i - 1] = turns[i] - (z - a); nturns--; }   // the oldest question and its answer
static char hold[8]; static size_t nhold;
static void show(const char *s, size_t n)   // whole characters only
{
    char o[600]; if (n > 500) n = 500; memcpy(o, hold, nhold); memcpy(o + nhold, s, n); n += nhold; nhold = 0; size_t e = n; for (size_t k = 1; k <= 3 && k <= n; k++) { const unsigned char c = (unsigned char)o[n - k]; if ((c & 0xc0) == 0x80) continue; const size_t need = c >= 0xf0 ? 4 : c >= 0xe0 ? 3 : c >= 0xc0 ? 2 : 1; if (need > k) e = n - k; break; }
    fwrite(o, 1, e, stdout); fflush(stdout); nhold = n - e; memcpy(hold, o + e, nhold);
}
static const char *means(const char *e) { return !strcmp(e, "model") || !strcmp(e, "context") ? "显存不够，模型没能载入。先退出剪映、游戏或浏览器，再问一次" : "显卡这次没有算完，再问一次"; }
static int ask(const char *q, int most, char *info, size_t ni)     // 0 = answered
{
    if (nturns >= 4095) forget(); turns[nturns++] = talk_n; ADD("<|im_start|>user\n"); add(q, strlen(q)); ADD("<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n");
    size_t before = talk_n; int waiting = 0, sent = 0, tries = 0, r = 1; info[0] = 0; nhold = 0; answering = 1; pressed = 0;
    for (;;) {
        if (eng <= 0) { const int m = start(); if (m) { snprintf(info, ni, m > 1 ? "显卡内存只剩 %d MB，不够用。先退出剪映、游戏或浏览器，再问一次" : "没能启动", m); break; } sent = 0; }
        if (!sent) { char *b = malloc(talk_n + 32); const int k = snprintf(b, 32, "%d\n", most); memcpy(b + k, talk, talk_n + 1); const int bad = put(to, 'Q', b, (uint32_t)((size_t)k + talk_n)); free(b); if (bad) { drop(); if (++tries > 2) { snprintf(info, ni, "模型没有跑起来"); break; } usleep(300000); continue; } sent = 1; }
        if (!ready && !waiting) { printf("\033[2m正在载入模型…\033[0m"); fflush(stdout); waiting = 1; }
        char h[5]; uint32_t n; if (all(from, h, 5, 0)) { drop(); if (pressed || ++tries > 2 || talk_n != before) { snprintf(info, ni, pressed ? "" : "模型停住了，再问一次试试"); break; } sent = 0; usleep(300000); continue; }
        memcpy(&n, h + 1, 4); char s[600]; if (n >= sizeof s || all(from, s, n, 0)) { drop(); snprintf(info, ni, "模型停住了，再问一次试试"); break; } s[n] = 0;
        if (h[0] == 'R') { ready = 1; loaded_s = atof(s); continue; }
        if (waiting) { printf("\r\033[K"); waiting = 0; }
        if (h[0] == 'T') { show(s, n); add(s, n); continue; }
        if (h[0] == 'L') { if (nturns > 1) { forget(); before = talk_n; sent = 0; continue; } snprintf(info, ni, "这段话太长了，一次最多大约 %d 个字", ctx_now); break; }
        if (h[0] == 'E') { drop(); if (pressed || ++tries > 2 || talk_n != before) { snprintf(info, ni, "%s", pressed ? "" : means(s)); break; } sent = 0; usleep(500000); continue; }
        if (h[0] == 'D') { snprintf(info, ni, "%s", s); r = 0; break; }
    }
    if (waiting) printf("\r\033[K"); answering = 0; if (r && talk_n == before) { talk_n = turns[--nturns]; talk[talk_n] = 0; } else ADD("<|im_end|>\n"); fflush(stdout); return r;
}
// ---------- the line that is being typed ----------
static int wide(uint32_t c) { return c < 0x300 ? 1 : c < 0x1100 ? (c < 0x370 ? 0 : 1) : (c <= 0x115f || (c >= 0x2e80 && c <= 0xa4cf) || (c >= 0xac00 && c <= 0xd7a3) || (c >= 0xf900 && c <= 0xfaff) || (c >= 0xfe30 && c <= 0xfe6f) || (c >= 0xff00 && c <= 0xff60) || (c >= 0xffe0 && c <= 0xffe6) || (c >= 0x1f300 && c <= 0x1faff) || (c >= 0x20000 && c <= 0x3fffd)) ? 2 : c == 0x200d || (c >= 0xfe00 && c <= 0xfe0f) ? 0 : 1; }
static int columns(void) { struct winsize w; return ioctl(1, TIOCGWINSZ, &w) || w.ws_col < 10 ? 80 : w.ws_col; }
static int rows_of(const char *b, size_t n, int cols, int *col)   // where the cursor is after the prompt and this text
{
    int r = 0, x = 2; for (size_t i = 0; i < n;) { const unsigned char c = (unsigned char)b[i]; int k = c >= 0xf0 ? 4 : c >= 0xe0 ? 3 : c >= 0xc0 ? 2 : 1; uint32_t u = k == 1 ? c : c & (0xffu >> (k + 1)); for (int j = 1; j < k && i + (size_t)j < n; j++) u = u << 6 | ((unsigned char)b[i + (size_t)j] & 63); i += (size_t)k; if (c == '\n') { r++; x = 0; continue; } const int w = wide(u); if (x + w > cols) { r++; x = 0; } x += w; } *col = x; return r;
}
static size_t line_n, line_cap; static char *line; static int shown_rows;
static void redraw(void) { const int cols = columns(); int c; if (shown_rows) printf("\033[%dA", shown_rows); printf("\r\033[J> "); fwrite(line, 1, line_n, stdout); shown_rows = rows_of(line, line_n, cols, &c); if (c >= cols) { printf(" \b"); if (c == cols) shown_rows++; } fflush(stdout); }
static int read_line(void)   // 1 = a line, 0 = the end
{
    line_n = 0; shown_rows = 0; if (!line) line = malloc(line_cap = 4096); line[0] = 0; printf("> "); fflush(stdout); raw(1); double quiet_since = now(); int paste = 0, esc = 0; char eb[32]; int en = 0;
    for (;;) {
        int wait = eng > 0 ? (int)((idle_s - (now() - quiet_since)) * 1000) : -1; if (eng > 0 && wait <= 0) { if (line_n == 0) { drop(); continue; } wait = 1000; if (now() - quiet_since > 60) { drop(); continue; } }
        const int both = eng > 0 && !ready; fd_set in; FD_ZERO(&in); FD_SET(0, &in); if (both) FD_SET(from, &in); struct timeval tv = { wait / 1000, wait % 1000 * 1000 };   // select, because poll does not work with every terminal on macOS
        const int k = select(both && from > 0 ? from + 1 : 1, &in, 0, 0, wait < 0 ? 0 : &tv); if (k < 0) { if (errno == EINTR) continue; return 0; }
        if (both && FD_ISSET(from, &in)) { char h[5]; uint32_t n; char s[600]; if (all(from, h, 5, 0) || (memcpy(&n, h + 1, 4), n >= sizeof s) || all(from, s, n, 0) || h[0] != 'R') drop(); else { s[n] = 0; loaded_s = atof(s); ready = 1; quiet_since = now(); } }
        if (!FD_ISSET(0, &in)) continue; char b[4096]; const ssize_t n = read(0, b, sizeof b); if (n <= 0) { raw(0); return line_n > 0; } quiet_since = now(); if (eng <= 0) start();
        int end = 0, ate = 0; for (ssize_t i = 0; i < n && !end; i++) {
            const unsigned char c = (unsigned char)b[i];
            if (esc) { if (en < 31) eb[en++] = (char)c; eb[en] = 0; if ((esc == 1 && c != '[' && c != 'O') || (esc == 2 && c >= 0x40 && c <= 0x7e)) { if (!strcmp(eb, "[200~")) paste = 1; if (!strcmp(eb, "[201~")) paste = 0; esc = 0; } else esc = 2; continue; }
            if (c == 27) { esc = 1; en = 0; continue; }
            if ((c == '\r' || c == '\n') && !paste) { end = 1; break; } if (c == 4 && !line_n) { raw(0); printf("\n"); return 0; }
            if (c == 127 || c == 8) { while (line_n && ((unsigned char)line[line_n - 1] & 0xc0) == 0x80) line_n--; if (line_n) line_n--; ate = 1; continue; } if (c == 21) { line_n = 0; ate = 1; continue; }
            if (c < 32 && c != '\t' && c != '\r' && c != '\n') continue; if (line_n + 8 > line_cap) line = realloc(line, line_cap *= 2); line[line_n++] = c == '\r' ? '\n' : c == '\t' ? ' ' : (char)c;
        }
        (void)ate; line[line_n] = 0; size_t whole = line_n; for (size_t k2 = 1; k2 <= 3 && k2 <= line_n; k2++) { const unsigned char c = (unsigned char)line[line_n - k2]; if ((c & 0xc0) == 0x80) continue; if ((c >= 0xf0 ? 4u : c >= 0xe0 ? 3u : c >= 0xc0 ? 2u : 1u) > k2) whole = line_n - k2; break; }
        if (whole == line_n) redraw();
        if (end) { printf("\n"); fflush(stdout); raw(0); return 1; }
    }
}
int main(int ac, char **av)
{
    if (ac == 6 && !strcmp(av[1], "--engine")) { const int r = engine(av[2], atoi(av[3]), atoi(av[4]), atoi(av[5])); fflush(0); _exit(r); }
    self = av[0]; const char *one = 0; int busy = 0, still = 0; if (ac < 2) return 2; model = av[1];
    for (int i = 2; i + 1 < ac; i += 2) { if (!strcmp(av[i], "-c")) ctx_want = atoi(av[i + 1]); else if (!strcmp(av[i], "-idle")) idle_s = atoi(av[i + 1]); else if (!strcmp(av[i], "-mem")) memprog = av[i + 1]; else if (!strcmp(av[i], "--ask")) one = av[i + 1]; else if (!strcmp(av[i], "--busy")) busy = atoi(av[i + 1]); else if (!strcmp(av[i], "--hold")) still = atoi(av[i + 1]); }
    struct sigaction sa; memset(&sa, 0, sizeof sa); sa.sa_handler = on_int; sigaction(SIGINT, &sa, 0); signal(SIGPIPE, SIG_IGN); add(HEAD, strlen(HEAD)); char info[300]; const double t0 = now();
    if (one || busy || still) {
        int r = 0; if (still) { r = ask("你好", 8, info, sizeof info); printf("\nLOADED %s load %.2f\n", info, loaded_s); fflush(stdout); if (!r) sleep((unsigned)still); drop(); printf("GONE\n"); return r; }
        do { r = ask(one ? one : "请写一篇关于长城的长文章，越详细越好，至少两千字。", one ? 400 : 250, info, sizeof info); printf("\nANSWER %s load %.2f total %.2f\n", info, loaded_s, now() - t0); fflush(stdout); if (busy) { talk_n = strlen(HEAD); talk[talk_n] = 0; nturns = 0; } } while (!r && busy && now() - t0 < busy); drop(); return r;
    }
    printf("直接打字提问，按回车发送。说话时按 Ctrl+C 可以打断它，不说话时按 Ctrl+C 退出\n\033[2m答完 %d 秒没有新问题，就把显存全部还给系统；再打字时会自动载入\033[0m\n\n", idle_s);
    while (read_line()) {
        size_t k = 0; while (line[k] == ' ' || line[k] == '\n') k++; if (!line[k]) continue; char *q = strdup(line); const int r = ask(q, ctx_want, info, sizeof info); free(q);
        if (r && info[0]) printf("%s\n", info); printf("\n\n");
    }
    raw(0); drop(); return 0;
}
