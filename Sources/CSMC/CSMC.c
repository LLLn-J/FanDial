#include "CSMC.h"
#include <string.h>

enum { kSelector = 2, kRead = 5, kWrite = 6, kKeyAtIndex = 8, kKeyInfo = 9 };

// Layout expected by the AppleSMC driver: 80 bytes.
typedef struct {
    uint32_t key;
    struct { uint8_t major, minor, build, reserved; uint16_t release; } version;
    struct { uint16_t version, length; uint32_t cpu, gpu, memory; } powerLimits;
    struct { uint32_t size, type; uint8_t attributes; } info;
    uint8_t result, status, command;
    uint32_t index;
    uint8_t bytes[32];
} Message;
_Static_assert(sizeof(Message) == 80, "AppleSMC message must be 80 bytes");

static kern_return_t call(io_connect_t connection, const Message *in, Message *out, uint8_t *result) {
    size_t size = sizeof(Message);
    memset(out, 0, size);
    kern_return_t status = IOConnectCallStructMethod(connection, kSelector, in, sizeof(Message), out, &size);
    *result = out->result;
    return status;
}

kern_return_t smc_open(io_connect_t *connection) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) return kIOReturnNotFound;
    kern_return_t status = IOServiceOpen(service, mach_task_self(), 0, connection);
    IOObjectRelease(service);
    return status;
}

kern_return_t smc_key_at(io_connect_t connection, uint32_t index, uint32_t *key, uint8_t *result) {
    Message in = {.command = kKeyAtIndex, .index = index}, out;
    kern_return_t status = call(connection, &in, &out, result);
    *key = out.key;
    return status;
}

kern_return_t smc_info(io_connect_t connection, uint32_t key, smc_info_t *info, uint8_t *result) {
    Message in = {.key = key, .command = kKeyInfo}, out;
    kern_return_t status = call(connection, &in, &out, result);
    info->size = out.info.size;
    info->type = out.info.type;
    return status;
}

kern_return_t smc_read(io_connect_t connection, uint32_t key, uint32_t size, uint8_t *bytes, uint8_t *result) {
    if (size > 32) return kIOReturnBadArgument;
    Message in = {.key = key, .info.size = size, .command = kRead}, out;
    kern_return_t status = call(connection, &in, &out, result);
    memcpy(bytes, out.bytes, size);
    return status;
}

kern_return_t smc_write(io_connect_t connection, uint32_t key, uint32_t size, const uint8_t *bytes, uint8_t *result) {
    if (size > 32) return kIOReturnBadArgument;
    Message in = {.key = key, .info.size = size, .command = kWrite}, out;
    memcpy(in.bytes, bytes, size);
    return call(connection, &in, &out, result);
}
