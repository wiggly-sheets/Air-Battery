/*
 * comptest - read an Apple Watch's battery through its paired iPhone.
 *
 * Replaces the unlicensed gist binary AirBattery shipped. The old helper waited
 * for a usbmuxd attach event before looking up the device, which never fires
 * for Wi-Fi-only devices, and used an uninitialised idevice_t after the app's
 * timeout killed the wait. That segfaulted in idevice_connect.
 *
 * AirBattery prints this output and reads the four keys below:
 *   Checking watch <udid>
 *   DeviceName: <name>
 *   ProductType: <model>
 *   BatteryCurrentCapacity: <percent>
 *   BatteryIsCharging: true|false
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <inttypes.h>
#include <libimobiledevice/libimobiledevice.h>
#include <libimobiledevice/companion_proxy.h>
#include <plist/plist.h>

static void print_value(companion_proxy_client_t cpx, const char *udid, const char *key)
{
    plist_t value = NULL;
    if (companion_proxy_get_value_from_registry(cpx, udid, key, &value) != COMPANION_PROXY_E_SUCCESS || !value) {
        plist_free(value);
        return;
    }

    // The protocol returns a dictionary keyed by the requested key, but newer
    // replies may hand back the value itself; accept either shape.
    plist_t node = plist_get_node_type(value) == PLIST_DICT ? plist_dict_get_item(value, key) : value;
    if (node) {
        switch (plist_get_node_type(node)) {
        case PLIST_UINT: {
            uint64_t number = 0;
            plist_get_uint_val(node, &number);
            printf("%s: %" PRIu64 "\n", key, number);
            break;
        }
        case PLIST_STRING: {
            char *text = NULL;
            plist_get_string_val(node, &text);
            if (text) {
                printf("%s: %s\n", key, text);
                free(text);
            }
            break;
        }
        case PLIST_BOOLEAN: {
            uint8_t boolean = 0;
            plist_get_bool_val(node, &boolean);
            printf("%s: %s\n", key, boolean ? "true" : "false");
            break;
        }
        default:
            break;
        }
    }
    plist_free(value);
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        printf("usage: comptest UDID\n");
        return -1;
    }

    idevice_t device = NULL;
    if (idevice_new_with_options(&device, argv[1], IDEVICE_LOOKUP_USBMUX | IDEVICE_LOOKUP_NETWORK) != IDEVICE_E_SUCCESS || !device) {
        fprintf(stderr, "Could not find device %s\n", argv[1]);
        return -1;
    }
    printf("Connected!\n");

    companion_proxy_client_t cpx = NULL;
    companion_proxy_error_t error = companion_proxy_client_start_service(device, &cpx, NULL);
    if (error != COMPANION_PROXY_E_SUCCESS || !cpx) {
        fprintf(stderr, "Failed to start companion_proxy (%d)!\n", error);
        idevice_free(device);
        return -1;
    }

    printf("Retrieving list of watches...\n");
    plist_t devices = NULL;
    if (companion_proxy_get_device_registry(cpx, &devices) == COMPANION_PROXY_E_SUCCESS && devices &&
        plist_get_node_type(devices) == PLIST_ARRAY) {
        plist_array_iter iter = NULL;
        plist_array_new_iter(devices, &iter);
        while (iter) {
            plist_t value = NULL;
            plist_array_next_item(devices, iter, &value);
            if (!value) {
                break;
            }
            char *watch_udid = NULL;
            plist_get_string_val(value, &watch_udid);
            if (watch_udid) {
                printf("Checking watch %s\n", watch_udid);
                print_value(cpx, watch_udid, "DeviceName");
                print_value(cpx, watch_udid, "ProductType");
                print_value(cpx, watch_udid, "BatteryCurrentCapacity");
                print_value(cpx, watch_udid, "BatteryIsCharging");
                free(watch_udid);
            }
        }
        free(iter);
    }
    plist_free(devices);

    companion_proxy_client_free(cpx);
    idevice_free(device);
    return 0;
}
