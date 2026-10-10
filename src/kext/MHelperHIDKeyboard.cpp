/* SPDX-License-Identifier: GPL-2.0 */
#include <IOKit/IOBufferMemoryDescriptor.h>
#include <IOKit/IOLib.h>
#include <libkern/c++/OSNumber.h>
#include <libkern/c++/OSString.h>

#include "MHelperHIDKeyboard.hpp"

OSDefineMetaClassAndStructors(MHelperHIDKeyboard, IOHIDDevice)

/* Consumer Control, report 1: one 16-bit usage (0 = released) */
static const UInt8 kDescriptor[] = {
	0x05, 0x0C,             /* Usage Page (Consumer) */
	0x09, 0x01,             /* Usage (Consumer Control) */
	0xA1, 0x01,             /* Collection (Application) */
	0x85, 0x01,             /*   Report ID (1) */
	0x15, 0x00,             /*   Logical Minimum (0) */
	0x26, 0xFF, 0x03,       /*   Logical Maximum (0x3FF) */
	0x19, 0x00,             /*   Usage Minimum (0) */
	0x2A, 0xFF, 0x03,       /*   Usage Maximum (0x3FF) */
	0x75, 0x10,             /*   Report Size (16) */
	0x95, 0x01,             /*   Report Count (1) */
	0x81, 0x00,             /*   Input (Data, Array) */
	0xC0,                   /* End Collection */
};

IOReturn MHelperHIDKeyboard::newReportDescriptor(IOMemoryDescriptor **descriptor) const
{
	IOBufferMemoryDescriptor *buf = IOBufferMemoryDescriptor::withBytes(kDescriptor, sizeof(kDescriptor),
	                                                                     kIODirectionNone);
	if (!buf)
		return kIOReturnNoMemory;
	*descriptor = buf;
	return kIOReturnSuccess;
}

OSString *MHelperHIDKeyboard::newTransportString() const { return OSString::withCString("Virtual"); }
OSString *MHelperHIDKeyboard::newManufacturerString() const { return OSString::withCString("MHelper"); }
OSString *MHelperHIDKeyboard::newProductString() const { return OSString::withCString("MHelper Fn Keys"); }
OSNumber *MHelperHIDKeyboard::newVendorIDNumber() const { return OSNumber::withNumber(0x0B05ULL, 32); }
OSNumber *MHelperHIDKeyboard::newProductIDNumber() const { return OSNumber::withNumber(0x4D48ULL, 32); }  /* "MH" */
OSNumber *MHelperHIDKeyboard::newLocationIDNumber() const { return OSNumber::withNumber(0x4D480000ULL, 32); }

void MHelperHIDKeyboard::pressConsumer(UInt16 usage)
{
	UInt8 report[3] = { 0x01, (UInt8)(usage & 0xFF), (UInt8)(usage >> 8) };
	for (int i = 0; i < 2; i++) {
		IOBufferMemoryDescriptor *buf = IOBufferMemoryDescriptor::withBytes(report, sizeof(report),
		                                                                     kIODirectionNone);
		if (!buf)
			return;
		handleReport(buf, kIOHIDReportTypeInput);
		buf->release();
		report[1] = report[2] = 0;     /* then the release */
	}
}
