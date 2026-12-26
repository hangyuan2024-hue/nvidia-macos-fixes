#ifdef TESTING
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#else
#include <stdint.h>
#include <stddef.h>
typedef struct FILE_ FILE; FILE *fopen(const char *, const char *); int fclose(FILE *); size_t fread(void *, size_t, size_t, FILE *); int fprintf(FILE *, const char *, ...); int fseek(FILE *, long, int); long ftell(FILE *);
int snprintf(char *, size_t, const char *, ...); void *malloc(size_t); void *calloc(size_t, size_t); void free(void *); char *getenv(const char *); int setenv(const char *, const char *, int); void qsort(void *, size_t, size_t, int (*)(const void *, const void *));
size_t strlen(const char *); int strcmp(const char *, const char *); int strncmp(const char *, const char *, size_t); char *strstr(const char *, const char *); void *memcpy(void *, const void *, size_t); void *memset(void *, int, size_t);
int access(const char *, int); int unlink(const char *); int mkdir(const char *, uint16_t); int atexit(void (*)(void)); int _NSGetExecutablePath(char *, uint32_t *);
typedef long time_t; struct tm { int f[9]; long off; char *zone; }; time_t time(time_t *); struct tm *localtime_r(const time_t *, struct tm *); size_t strftime(char *, size_t, const char *, const struct tm *);
#define CLOCK_UPTIME_RAW 8
uint64_t clock_gettime_nsec_np(int);
typedef struct { uint32_t v; } os_unfair_lock; void os_unfair_lock_lock(os_unfair_lock *); void os_unfair_lock_unlock(os_unfair_lock *);
void *dispatch_get_global_queue(intptr_t, uintptr_t); void dispatch_async_f(void *, void *, void (*)(void *));
typedef struct objc_object *id; typedef struct objc_class *Class; typedef struct objc_selector *SEL; typedef struct objc_method *Method; typedef void (*IMP)(void);
Class objc_getClass(const char *); SEL sel_registerName(const char *); Method class_getInstanceMethod(Class, SEL); IMP method_getImplementation(Method); IMP method_setImplementation(Method, IMP);
id objc_msgSend(id, SEL, ...); id objc_retain(id); void objc_release(id); void *objc_autoreleasePoolPush(void); void objc_autoreleasePoolPop(void *); void *_Block_copy(const void *); void _Block_release(const void *);
void *dispatch_queue_create(const char *, void *); void *dispatch_queue_attr_make_with_qos_class(void *, unsigned, int);
typedef const void *CFTypeRef; CFTypeRef CFBundleGetMainBundle(void); CFTypeRef CFBundleGetValueForInfoDictionaryKey(CFTypeRef, CFTypeRef); CFTypeRef CFStringCreateWithCString(CFTypeRef, const char *, uint32_t); unsigned char CFStringGetCString(CFTypeRef, char *, long, uint32_t);
unsigned long CFGetTypeID(CFTypeRef), CFStringGetTypeID(void), CFBooleanGetTypeID(void); unsigned char CFBooleanGetValue(CFTypeRef); void CFRelease(CFTypeRef);
#endif
