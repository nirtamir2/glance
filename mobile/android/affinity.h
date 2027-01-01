// Bionic lacks glibc's pthread_setaffinity_np. Handle the optional CT2
// affinity path using the kernel thread ID. Glance leaves affinity unset.
#include <pthread.h>
#include <sched.h>
#include <errno.h>
static inline int pthread_setaffinity_np(pthread_t thread, size_t size, const cpu_set_t *set) {
    return sched_setaffinity(pthread_gettid_np(thread), size, set) == 0 ? 0 : errno;
}
