/* SPDX-License-Identifier: GPL-2.0 */
#ifndef MHELPER_HID_KEYBOARD_HPP
#define MHELPER_HID_KEYBOARD_HPP

#include <IOKit/hid/IOHIDDevice.h>

/*
 * A virtual HID device with one consumer-control report, so Fn keys that
 * the firmware reports through ATKD (volume, media, display brightness)
 * reach macOS as ordinary media keys.
 */
class MHelperHIDKeyboard : public IOHIDDevice {
	OSDeclareDefaultStructors(MHelperHIDKeyboard)

public:
	IOReturn newReportDescriptor(IOMemoryDescriptor **descriptor) const override;
	OSString *newTransportString() const override;
	OSString *newManufacturerString() const override;
	OSString *newProductString() const override;
	OSNumber *newVendorIDNumber() const override;
	OSNumber *newProductIDNumber() const override;
	OSNumber *newLocationIDNumber() const override;

	/* Press and release one consumer usage (page 0x0C) */
	void pressConsumer(UInt16 usage);
};

#endif
