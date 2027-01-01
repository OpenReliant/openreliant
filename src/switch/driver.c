// What SDL needs to draw with the driver, which is linked into the program.
#include <EGL/egl.h>
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>

// SDL looks for the loader's entry point. nxvk is linked in without a loader, and has the driver's.
extern VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vk_icdGetInstanceProcAddr(VkInstance instance, const char *name);
VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vkGetInstanceProcAddr(VkInstance instance, const char *name)
{
    return vk_icdGetInstanceProcAddr(instance, name);
}

// SDL's OpenGL support refers to these. Nothing here draws with OpenGL, and devkitPro's own EGL
// would bring a second, older Mesa into the program.
EGLDisplay eglGetDisplay(EGLNativeDisplayType display) { (void)display; return EGL_NO_DISPLAY; }
EGLBoolean eglInitialize(EGLDisplay display, EGLint *major, EGLint *minor) { (void)display; (void)major; (void)minor; return EGL_FALSE; }
EGLBoolean eglTerminate(EGLDisplay display) { (void)display; return EGL_FALSE; }
__eglMustCastToProperFunctionPointerType eglGetProcAddress(const char *name) { (void)name; return 0; }
EGLBoolean eglChooseConfig(EGLDisplay display, const EGLint *wanted, EGLConfig *configs, EGLint size, EGLint *count) { (void)display; (void)wanted; (void)configs; (void)size; (void)count; return EGL_FALSE; }
EGLContext eglCreateContext(EGLDisplay display, EGLConfig config, EGLContext share, const EGLint *wanted) { (void)display; (void)config; (void)share; (void)wanted; return EGL_NO_CONTEXT; }
EGLBoolean eglDestroyContext(EGLDisplay display, EGLContext context) { (void)display; (void)context; return EGL_FALSE; }
EGLSurface eglCreatePbufferSurface(EGLDisplay display, EGLConfig config, const EGLint *wanted) { (void)display; (void)config; (void)wanted; return EGL_NO_SURFACE; }
EGLSurface eglCreateWindowSurface(EGLDisplay display, EGLConfig config, EGLNativeWindowType window, const EGLint *wanted) { (void)display; (void)config; (void)window; (void)wanted; return EGL_NO_SURFACE; }
EGLBoolean eglDestroySurface(EGLDisplay display, EGLSurface surface) { (void)display; (void)surface; return EGL_FALSE; }
EGLBoolean eglMakeCurrent(EGLDisplay display, EGLSurface draw, EGLSurface read, EGLContext context) { (void)display; (void)draw; (void)read; (void)context; return EGL_FALSE; }
EGLBoolean eglSwapBuffers(EGLDisplay display, EGLSurface surface) { (void)display; (void)surface; return EGL_FALSE; }
EGLBoolean eglSwapInterval(EGLDisplay display, EGLint interval) { (void)display; (void)interval; return EGL_FALSE; }
const char *eglQueryString(EGLDisplay display, EGLint name) { (void)display; (void)name; return 0; }
EGLBoolean eglGetConfigAttrib(EGLDisplay display, EGLConfig config, EGLint attribute, EGLint *value) { (void)display; (void)config; (void)attribute; (void)value; return EGL_FALSE; }
EGLBoolean eglWaitNative(EGLint engine) { (void)engine; return EGL_FALSE; }
EGLBoolean eglWaitGL(void) { return EGL_FALSE; }
EGLBoolean eglBindAPI(EGLenum api) { (void)api; return EGL_FALSE; }
EGLint eglGetError(void) { return EGL_NOT_INITIALIZED; }
EGLDisplay eglGetPlatformDisplay(EGLenum platform, void *display, const EGLAttrib *wanted) { (void)platform; (void)display; (void)wanted; return EGL_NO_DISPLAY; }
