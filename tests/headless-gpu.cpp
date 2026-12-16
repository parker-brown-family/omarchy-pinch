// Aquamarine's headless backend has no GPU of its own, so Hyprland cannot start with no screen and no parent.
// Preloaded into the rig only: hand it the render node, which needs no seat and cannot reach a display.
#include <fcntl.h>
namespace Aquamarine { class CHeadlessBackend { public: int drmFD(); int drmRenderNodeFD(); }; }
static int node() { static int fd = open("/dev/dri/renderD128", O_RDWR | O_CLOEXEC); return fd; }
int Aquamarine::CHeadlessBackend::drmFD() { return node(); }
int Aquamarine::CHeadlessBackend::drmRenderNodeFD() { return node(); }
// NVIDIA refuses a buffer marked for a real screen on the render node. Nothing here reaches a screen, so drop that mark, and the linear one it also refuses.
#include <dlfcn.h>
#include <gbm.h>
extern "C" gbm_bo* gbm_bo_create(gbm_device* d, uint32_t w, uint32_t h, uint32_t f, uint32_t flags) {
    static auto real = (decltype(&gbm_bo_create))dlsym(RTLD_NEXT, "gbm_bo_create");
    return real(d, w, h, f, (flags & ~(GBM_BO_USE_SCANOUT | GBM_BO_USE_LINEAR)) | GBM_BO_USE_RENDERING);
}
// The same for a plain linear buffer: NVIDIA can read one but not draw into it. Ask for its own layout instead.
extern "C" gbm_bo* gbm_bo_create_with_modifiers2(gbm_device* d, uint32_t w, uint32_t h, uint32_t f, const uint64_t* m, unsigned n, uint32_t flags) {
    static auto real = (decltype(&gbm_bo_create_with_modifiers2))dlsym(RTLD_NEXT, "gbm_bo_create_with_modifiers2");
    static const uint64_t own[] = {0x300000000606014ULL, 0x300000000606015ULL, 0x300000000e08014ULL};
    const bool linear = n == 1 && m[0] == 0;
    return real(d, w, h, f, linear ? own : m, linear ? 3 : n, flags & ~GBM_BO_USE_SCANOUT);
}
