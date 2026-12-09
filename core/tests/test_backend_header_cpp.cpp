#include "nvmtl_backend.h"

#include <type_traits>

static_assert(NVMTL_BACKEND_ABI_VERSION == 1u, "ABI version changed");
static_assert(std::is_standard_layout<nvmtl_backend_device_desc>::value,
              "device descriptor must remain standard-layout");
static_assert(std::is_standard_layout<nvmtl_backend_ops>::value,
              "operation table must remain standard-layout");
static_assert(std::is_pointer<
                  decltype(nvmtl_backend_ops::queue_submit)>::value,
              "queue_submit must remain a function pointer");

int main()
{
    nvmtl_backend_device_desc desc{};
    desc.struct_size = sizeof(desc);
    desc.abi_version = NVMTL_BACKEND_ABI_VERSION;
    nvmtl_backend_ops ops{};
    ops.struct_size = sizeof(ops);
    ops.abi_version = NVMTL_BACKEND_ABI_VERSION;
    return nvmtl_backend_validate_ops(&ops) ==
                   NVMTL_BACKEND_UNSUPPORTED
               ? 0
               : 1;
}
