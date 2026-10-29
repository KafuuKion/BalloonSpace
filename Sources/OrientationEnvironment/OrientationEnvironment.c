#include "OrientationEnvironment.h"

/* Read-only, per-call control check. No test setters or mutable state are linked
 * into the product. This does not establish compiler/LTO correctness. */
#if defined(__x86_64__) && defined(__linux__)
#include <xmmintrin.h>
int balloon_orientation_environment_supported(void) {
    unsigned short cw;
    __asm__ volatile("fnstcw %0" : "=m"(cw));
    unsigned mxcsr = _mm_getcsr();
    return (cw & 0x003f) == 0x003f && (cw & 0x0c00) == 0
        && (mxcsr & 0x1f80) == 0x1f80 && (mxcsr & 0xe040) == 0;
}
#elif defined(__APPLE__) && defined(__aarch64__)
int balloon_orientation_environment_supported(void) {
    uint64_t value;
    __asm__ volatile("mrs %0, fpcr" : "=r"(value) : : "memory");
    /* Reject every nonzero/unknown control bit, including rounding, exception
     * enables, FZ/FZ16 and FIZ. Sticky FPSR flags are outside this contract. */
    return value == 0;
}
#else
int balloon_orientation_environment_supported(void) { return 0; }
#endif
