#ifndef CSMC_H
#define CSMC_H

#include <IOKit/IOKitLib.h>
#include <IOKit/IOMessage.h>
#include <stdint.h>

// Minimal AppleSMC user client. Reading works for any user; writing needs root.
// Every call returns the IOKit status and stores the SMC's own status in *result (0 = OK).

typedef struct {
    uint32_t size;
    uint32_t type;
} smc_info_t;

kern_return_t smc_open(io_connect_t *connection);
kern_return_t smc_key_at(io_connect_t connection, uint32_t index, uint32_t *key, uint8_t *result);
kern_return_t smc_info(io_connect_t connection, uint32_t key, smc_info_t *info, uint8_t *result);
kern_return_t smc_read(io_connect_t connection, uint32_t key, uint32_t size, uint8_t *bytes, uint8_t *result);
kern_return_t smc_write(io_connect_t connection, uint32_t key, uint32_t size, const uint8_t *bytes, uint8_t *result);

// Swift can't import these macros.
static const uint32_t smc_msg_can_sleep = kIOMessageCanSystemSleep;
static const uint32_t smc_msg_will_sleep = kIOMessageSystemWillSleep;
static const uint32_t smc_msg_did_wake = kIOMessageSystemHasPoweredOn;

#endif
