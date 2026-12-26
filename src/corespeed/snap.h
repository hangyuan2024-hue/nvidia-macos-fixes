// what debug.corespeed.snap hands out: one entry for each core, taken at the same moment
#pragma once
struct cs_snap { unsigned long long tsc, aperf, mperf, now, system; unsigned calls, sum; unsigned short lo, hi, last; unsigned char cpu, type, top, heat, pad[4]; };   // now: the request in force; system: the last one macOS wrote; calls, sum, lo, hi: the multipliers macOS asked for since the snapshot before
struct cs_snaps { unsigned version, n; struct cs_snap c[64]; };
