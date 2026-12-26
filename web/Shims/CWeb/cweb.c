#include "cweb.h"
// Swift's tasks run between frames, on the page's own event loop.
#define SWIFT __attribute__((swiftcall))
#include <time.h>
double cweb_seconds(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
typedef struct Job Job;
extern SWIFT void swift_job_run(Job *, CWebExecutor);
typedef SWIFT void (*Original)(Job *);
typedef SWIFT void (*Hook)(Job *, Original);
extern Hook swift_task_enqueueGlobal_hook, swift_task_enqueueMainExecutor_hook;
static Job *ring[256]; static unsigned head, tail;
static SWIFT void later(Job *j, Original o) { ring[head++ & 255] = j; }
void cweb_start(void) { swift_task_enqueueGlobal_hook = later; swift_task_enqueueMainExecutor_hook = later; }
int cweb_drain(void) { int n = 0; while (tail != head) { swift_job_run(ring[tail++ & 255], (CWebExecutor){0, 0}); n++; } return n; }
