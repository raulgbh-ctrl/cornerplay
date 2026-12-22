"""How many GPUs can Vulkan use? Run as `python -m cornerplay.vkcheck` (runner._vulkan_gpus): it
prints the number, and the driver it had to load goes with the process."""
import ctypes
import os

WINDOWS = os.name == "nt"


def gpus() -> int:
    """How many GPUs Vulkan can use right now (-1: Vulkan itself is missing). A GPU that is
    switched off (a laptop's second GPU) or has no driver does not count."""
    try:
        vk = ctypes.CDLL("vulkan-1.dll" if WINDOWS else "libvulkan.so.1")  # the loader ships with the GPU driver on Windows
    except OSError:
        return -1

    class AppInfo(ctypes.Structure):
        _fields_ = [("sType", ctypes.c_int), ("pNext", ctypes.c_void_p), ("name", ctypes.c_char_p),
                    ("version", ctypes.c_uint32), ("engine", ctypes.c_char_p), ("engineVersion", ctypes.c_uint32),
                    ("apiVersion", ctypes.c_uint32)]

    class CreateInfo(ctypes.Structure):
        _fields_ = [("sType", ctypes.c_int), ("pNext", ctypes.c_void_p), ("flags", ctypes.c_uint32),
                    ("app", ctypes.POINTER(AppInfo)), ("layers", ctypes.c_uint32), ("layerNames", ctypes.c_void_p),
                    ("exts", ctypes.c_uint32), ("extNames", ctypes.c_void_p)]
    app = AppInfo(0, None, b"cornerplay", 1, b"cornerplay", 1, (1 << 22) | (1 << 12))
    info = CreateInfo(1, None, 0, ctypes.pointer(app), 0, None, 0, None)
    inst = ctypes.c_void_p()
    if vk.vkCreateInstance(ctypes.byref(info), None, ctypes.byref(inst)) != 0:
        return 0
    count = ctypes.c_uint32(0)
    ok = vk.vkEnumeratePhysicalDevices(inst, ctypes.byref(count), None) == 0
    vk.vkDestroyInstance(inst, None)
    return count.value if ok else 0


if __name__ == "__main__":
    print(gpus())
