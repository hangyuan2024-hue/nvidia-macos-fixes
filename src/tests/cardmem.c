// cardmem: how much graphics memory is free, and which program holds how much. It only asks the driver questions.
//   cardmem            one report
//   cardmem N SECONDS  N short lines, one every SECONDS (for a recording)
#ifdef TEST_ON_LINUX
#include "mock.h"
#else
#include <stdint.h>
#include <stddef.h>
void *IOServiceMatching(const char *); uint32_t IOServiceGetMatchingService(uint32_t, void *); int IOServiceOpen(uint32_t, uint32_t, uint32_t, uint32_t *); int IOServiceClose(uint32_t); int IOObjectRelease(uint32_t);
int IOConnectCallMethod(uint32_t, uint32_t, const uint64_t *, uint32_t, const void *, size_t, uint64_t *, uint32_t *, void *, size_t *);
int IOConnectCallScalarMethod(uint32_t, uint32_t, const uint64_t *, uint32_t, uint64_t *, uint32_t *);
extern uint32_t mach_task_self_; int open(const char *, int, ...); int printf(const char *, ...); int snprintf(char *, size_t, const char *, ...); int atoi(const char *); unsigned sleep(unsigned); int fflush(void *);
int proc_name(int, void *, uint32_t); int proc_listpids(uint32_t, uint32_t, void *, int); int sysctlbyname(const char *, void *, size_t *, void *, size_t); void *memset(void *, int, size_t); long time(long *);
struct tm { int tm_sec, tm_min, tm_hour, x[9]; }; struct tm *localtime(const long *);
#endif
#include "nvtypes.h"
#include "nvos.h"
#include "ctrl/ctrl0000/ctrl0000gpu.h"
#include "ctrl/ctrl2080/ctrl2080gpu.h"
#include "ctrl/ctrl2080/ctrl2080fb.h"
#include "class/cl0080.h"
#include "class/cl2080.h"
enum { ESC_FREE = 0x29, ESC_CONTROL = 0x2A, ESC_ALLOC = 0x2B, SEL_ESC = 1, SEL_BINDFD = 3 };
static uint32_t conn, client, device, sub;
static int esc(uint32_t cmd, void *p, uint32_t n) { const uint64_t in = cmd; size_t out = n; return IOConnectCallMethod(conn, SEL_ESC, &in, 1, p, n, 0, 0, p, &out); }
static uint32_t make(uint32_t parent, uint32_t cls, void *params, uint32_t *h)
{
    NVOS21_PARAMETERS p; memset(&p, 0, sizeof p); p.hRoot = client; p.hObjectParent = parent; p.hClass = cls; p.pAllocParms = (NvP64)(uintptr_t)params;
    if (esc(ESC_ALLOC, &p, sizeof p)) return 0xffff; *h = p.hObjectNew; return p.status;
}
static uint32_t ask(uint32_t obj, uint32_t cmd, void *params, uint32_t n)
{
    NVOS54_PARAMETERS p; memset(&p, 0, sizeof p); p.hClient = client; p.hObject = obj; p.cmd = cmd; p.params = (NvP64)(uintptr_t)params; p.paramsSize = n;
    return esc(ESC_CONTROL, &p, sizeof p) ? 0xffff : p.status;
}
static int start(void)
{
    uint32_t s = IOServiceGetMatchingService(0, IOServiceMatching("NVAccel")), type = 0x4E560000u; if (!s) { s = IOServiceGetMatchingService(0, IOServiceMatching("NVRM")); type = 0; }
    if (!s) { printf("no driver\n"); return 2; }
    const int r = IOServiceOpen(s, mach_task_self_, type, &conn); IOObjectRelease(s); if (r) { printf("cannot open the driver 0x%x\n", (unsigned)r); return 2; }
    const uint64_t fd = (uint64_t)open("/dev/null", 0); IOConnectCallScalarMethod(conn, SEL_BINDFD, &fd, 1, 0, 0);
    uint32_t st = make(0, NV01_ROOT_CLIENT, 0, &client); if (st) { printf("no client 0x%x\n", st); return 2; }
    static NV0000_CTRL_GPU_GET_ATTACHED_IDS_PARAMS ids; memset(&ids, 0xff, sizeof ids); st = ask(client, NV0000_CTRL_CMD_GPU_GET_ATTACHED_IDS, &ids, sizeof ids); if (st || ids.gpuIds[0] == NV0000_CTRL_GPU_INVALID_ID) { printf("no card 0x%x\n", st); return 2; }
    NV0000_CTRL_GPU_GET_ID_INFO_V2_PARAMS inf; memset(&inf, 0, sizeof inf); inf.gpuId = ids.gpuIds[0]; st = ask(client, NV0000_CTRL_CMD_GPU_GET_ID_INFO_V2, &inf, sizeof inf); if (st) { printf("no card info 0x%x\n", st); return 2; }
    NV0080_ALLOC_PARAMETERS d; memset(&d, 0, sizeof d); d.deviceId = inf.deviceInstance; d.hClientShare = client; st = make(client, NV01_DEVICE_0, &d, &device); if (st) { printf("no device 0x%x\n", st); return 2; }
    NV2080_ALLOC_PARAMETERS b; memset(&b, 0, sizeof b); b.subDeviceId = inf.subDeviceInstance; st = make(device, NV20_SUBDEVICE_0, &b, &sub); if (st) { printf("no subdevice 0x%x\n", st); return 2; }
    return 0;
}
static int card(unsigned *total, unsigned *freemb)
{
    static NV2080_CTRL_FB_GET_INFO_V2_PARAMS p; memset(&p, 0, sizeof p); p.fbInfoListSize = 2; p.fbInfoList[0].index = NV2080_CTRL_FB_INFO_INDEX_TOTAL_RAM_SIZE; p.fbInfoList[1].index = NV2080_CTRL_FB_INFO_INDEX_HEAP_FREE;
    const uint32_t st = ask(sub, NV2080_CTRL_CMD_FB_GET_INFO_V2, &p, sizeof p); *total = p.fbInfoList[0].data >> 10; *freemb = p.fbInfoList[1].data >> 10; return (int)st;
}
typedef struct { int pid; unsigned own, shared, duped; char name[64]; } Row;
static Row row[512];
static int programs(uint32_t *err)
{
    static NV2080_CTRL_GPU_GET_PIDS_PARAMS l; static NV2080_CTRL_GPU_GET_PID_INFO_PARAMS q; int n = 0; memset(&l, 0, sizeof l); l.idType = NV2080_CTRL_GPU_GET_PIDS_ID_TYPE_CLASS; l.id = NV20_SUBDEVICE_0;
    *err = ask(sub, NV2080_CTRL_CMD_GPU_GET_PIDS, &l, sizeof l);
    if (*err || !l.pidTblCount) { static int all[4096]; const int k = proc_listpids(1, 0, all, sizeof all) / 4; l.pidTblCount = 0; for (int i = 0; i < k && l.pidTblCount < NV2080_CTRL_GPU_GET_PIDS_MAX_COUNT; i++) if (all[i] > 0) l.pidTbl[l.pidTblCount++] = (NvU32)all[i]; }
    for (NvU32 a = 0; a < l.pidTblCount && a < NV2080_CTRL_GPU_GET_PIDS_MAX_COUNT; a += NV2080_CTRL_GPU_GET_PID_INFO_MAX_COUNT) {
        memset(&q, 0, sizeof q); NvU32 k = l.pidTblCount - a; if (k > NV2080_CTRL_GPU_GET_PID_INFO_MAX_COUNT) k = NV2080_CTRL_GPU_GET_PID_INFO_MAX_COUNT; q.pidInfoListCount = k;
        for (NvU32 i = 0; i < k; i++) { q.pidInfoList[i].pid = l.pidTbl[a + i]; q.pidInfoList[i].index = NV2080_CTRL_GPU_PID_INFO_INDEX_VIDEO_MEMORY_USAGE; }
        const uint32_t st = ask(sub, NV2080_CTRL_CMD_GPU_GET_PID_INFO, &q, sizeof q); if (st) { *err = st; continue; }
        for (NvU32 i = 0; i < k && n < 512; i++) {
            const NV2080_CTRL_GPU_PID_INFO_VIDEO_MEMORY_USAGE_DATA *u = &q.pidInfoList[i].data.vidMemUsage; if (q.pidInfoList[i].result || !(u->memPrivate | u->memSharedOwned | u->memSharedDuped)) continue;
            Row *r = &row[n++]; r->pid = (int)q.pidInfoList[i].pid; r->own = (unsigned)(u->memPrivate >> 20); r->shared = (unsigned)(u->memSharedOwned >> 20); r->duped = (unsigned)(u->memSharedDuped >> 20); memset(r->name, 0, sizeof r->name); if (proc_name(r->pid, r->name, sizeof r->name - 1) <= 0) snprintf(r->name, sizeof r->name, "?");
        }
    }
    for (int i = 1; i < n; i++) { const Row x = row[i]; int j = i; while (j && row[j-1].own + row[j-1].shared < x.own + x.shared) { row[j] = row[j-1]; j--; } row[j] = x; }
    return n;
}
static unsigned kern(const char *name) { long long v = 0; size_t n = sizeof v; return sysctlbyname(name, &v, &n, 0, 0) ? 0 : (unsigned)((n == 4 ? (long long)*(int *)&v : v) >> 20); }
int main(int argc, char **argv)
{
    const int times = argc > 1 ? atoi(argv[1]) : 0, gap = argc > 2 ? atoi(argv[2]) : 2; if (start()) return 2;
    for (int k = 0; k < (times ? times : 1); k++) {
        unsigned total = 0, fr = 0; uint32_t err = 0; const int st = card(&total, &fr), n = programs(&err); const unsigned surf = kern("debug.nvrmfb_vram_mapped_bytes"), pool = kern("debug.nvrmfb_vram_prezero_pool_bytes");
        if (times) {
            const long t = time(0); const struct tm *c = localtime(&t); printf("%02d:%02d:%02d free %u of %u MB, pictures %u (reserve %u)", c->tm_hour, c->tm_min, c->tm_sec, fr, total, surf, pool);
            for (int i = 0; i < n && i < 6; i++) printf(" | %s %u", row[i].name, row[i].own + row[i].shared); printf("%s\n", st || err ? " (incomplete)" : ""); fflush(0); if (k + 1 < times) sleep((unsigned)gap);
        } else {
            printf("CARD total %u MB, free %u MB (status 0x%x)\nPICTURES shared between programs and the screen %u MB, of which held in reserve %u MB\n", total, fr, (unsigned)st, surf, pool);
            for (int i = 0; i < n; i++) printf("PROGRAM %6d %-32s %5u MB  shared %u  borrowed %u\n", row[i].pid, row[i].name, row[i].own, row[i].shared, row[i].duped);
            printf("PROGRAMS %d (status 0x%x)\n", n, (unsigned)err);
        }
    }
    return 0;
}
