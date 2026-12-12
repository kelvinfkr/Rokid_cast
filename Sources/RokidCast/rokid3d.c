#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/usb/IOUSBLib.h>
#include <IOKit/IOCFPlugIn.h>

static io_service_t find_rokid(void) {
    CFMutableDictionaryRef matching = IOServiceMatching("IOUSBHostDevice");
    if (!matching) return 0;
    int vid = 0x04D2, pid = 0x162F;
    CFNumberRef v = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &vid);
    CFNumberRef p = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &pid);
    CFDictionarySetValue(matching, CFSTR("idVendor"), v);
    CFDictionarySetValue(matching, CFSTR("idProduct"), p);
    CFRelease(v); CFRelease(p);
    io_iterator_t iter = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter) != KERN_SUCCESS) return 0;
    io_service_t service = IOIteratorNext(iter);
    IOObjectRelease(iter);
    return service;
}

int main(int argc, char **argv) {
    io_service_t service = find_rokid();
    if (!service) { fprintf(stderr, "Rokid not found\n"); return 1; }

    IOCFPlugInInterface **plug = NULL;
    SInt32 score = 0;
    kern_return_t kr = IOCreatePlugInInterfaceForService(service, kIOUSBDeviceUserClientTypeID,
                                                         kIOCFPlugInInterfaceID, &plug, &score);
    if (kr != KERN_SUCCESS || !plug) { fprintf(stderr, "plugin failed 0x%x\n", kr); return 1; }

    IOUSBDeviceInterface **dev = NULL;
    HRESULT hr = (*plug)->QueryInterface(plug, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID), (LPVOID *)&dev);
    if (hr != S_OK || !dev) { fprintf(stderr, "query failed 0x%x\n", (unsigned)hr); return 1; }

    kr = (*dev)->USBDeviceOpen(dev);
    if (kr != KERN_SUCCESS) fprintf(stderr, "open 0x%x (continuing)\n", kr);

    if (argc >= 2 && strcmp(argv[1], "get") == 0) {
        unsigned char buf[64] = {0};
        IOUSBDevRequest req;
        memset(&req, 0, sizeof(req));
        req.bmRequestType = 0xC0; req.bRequest = 0x81; req.wValue = 0; req.wIndex = 1;
        req.wLength = sizeof(buf); req.pData = buf;
        kr = (*dev)->DeviceRequest(dev, &req);
        printf("get kr=0x%x len=%u mode=%u bytes=", kr, req.wLenDone, buf[1]);
        for (int i = 0; i < 8; i++) printf("%02x", buf[i]);
        printf("\n");
    } else if (argc >= 3 && strcmp(argv[1], "set") == 0) {
        unsigned char zero = 0;
        IOUSBDevRequest req;
        memset(&req, 0, sizeof(req));
        req.bmRequestType = 0x40; req.bRequest = 0x01; req.wValue = (UInt16)atoi(argv[2]);
        req.wIndex = 1; req.wLength = 1; req.pData = &zero;
        kr = (*dev)->DeviceRequest(dev, &req);
        printf("set %s kr=0x%x len=%u\n", argv[2], kr, req.wLenDone);
    } else {
        fprintf(stderr, "usage: rokid3d get | rokid3d set <0-5>\n");
        return 2;
    }

    (*dev)->USBDeviceClose(dev);
    (*dev)->Release(dev);
    (*plug)->Release(plug);
    IOObjectRelease(service);
    return 0;
}
