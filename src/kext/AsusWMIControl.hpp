/* SPDX-License-Identifier: GPL-2.0 */
#ifndef ASUS_WMI_CONTROL_HPP
#define ASUS_WMI_CONTROL_HPP

#include <IOKit/IOService.h>
#include <IOKit/IOUserClient.h>
#include <IOKit/IOLocks.h>
#include <IOKit/IOWorkLoop.h>
#include <IOKit/IOTimerEventSource.h>
#include <IOKit/acpi/IOACPIPlatformDevice.h>

#include "asus_wmi_ids.h"
#include "MHelperHIDKeyboard.hpp"
#include "asus_wmi_uc.h"

/*
 * Owns the ASUS WMI method (WMNB on ATKD) next to AsusSMC. Nothing is written
 * to the firmware at load: features are detected with DSTS, and every DEVS
 * call comes from a client request or from reapplying a client's settings
 * after wake.
 */
class AsusWMIControl : public IOService {
	OSDeclareDefaultStructors(AsusWMIControl)

	IOACPIPlatformDevice *acpi = nullptr;
	IOLock *lock = nullptr;
	IOWorkLoop *workLoop = nullptr;
	IOTimerEventSource *wakeTimer = nullptr;
	IOTimerEventSource *hotkeyTimer = nullptr;
	IONotifier *sleepWakeNotifier = nullptr;

	char method[5] = {};
	UInt32 dstsId = ASUS_WMI_METHODID_DSTS;
	UInt32 features = 0;
	UInt32 rgbDev = 0;
	UInt32 thermalDev = 0;
	UInt32 muxDev = 0;

	/* What clients set; reapplied after wake. ASUS_UNKNOWN = never set. */
	UInt32 kbdLevel = ASUS_UNKNOWN;
	UInt32 thermalPolicy = ASUS_UNKNOWN;
	UInt32 chargeLimit = ASUS_UNKNOWN;
	UInt32 rgb[5] = { ASUS_UNKNOWN, 0, 0, 0, 0 };  /* mode r g b speed(0-2) */
	UInt32 fnLock = ASUS_UNKNOWN;
	UInt32 optimalBrightness = ASUS_UNKNOWN;

	/* Custom fan curves, per fan and per performance mode (TUF order 0-2) */
	struct Curve {
		bool stored;
		bool enabled;
		UInt8 temps[ASUS_FAN_CURVE_POINTS];
		UInt8 percents[ASUS_FAN_CURVE_POINTS];
	};
	Curve curves[3][3] = {};

	/* Hotkeys: counted in message() (ACPI notify context), handled on the work loop */
	volatile SInt32 pendingKbd = 0;          /* brightness steps */
	volatile SInt32 pendingKbdToggle = 0;
	volatile SInt32 pendingModeCycle = 0;
	volatile UInt32 lastEvent = ASUS_UNKNOWN;
	volatile UInt32 eventCount = 0;
	UInt32 kbdLastOn = 3;           /* level to come back to after a toggle */
	volatile SInt32 pendingAura = 0;
	volatile SInt32 pendingSleep = 0;
	volatile SInt32 pendingTouchpad = 0;
	volatile SInt32 pendingFnLock = 0;
	bool warnedAsusSMC = false;

	/* Fn keys that become media keys, and the touchpad switch (AsusSMC's job before) */
	MHelperHIDKeyboard *hidKeyboard = nullptr;
	OSSet *touchServices = nullptr;      /* drivers with RM,deliverNotifications (VoodooI2C/PS2) */
	IONotifier *touchPublish = nullptr;
	IONotifier *touchTerminate = nullptr;

	bool findMethod();
	void pickDsts();
	void detect();

	/* The WMI call; caller holds lock. False: ACPI failure or 0xFFFFFFFE. */
	bool call(UInt32 methodId, UInt32 a0, UInt32 a1, UInt32 a2, UInt32 *ret);
	/* All six bios_args; the raw result (caller releases) */
	IOReturn callArgs(UInt32 methodId, const UInt32 args[6], OSObject **result);
	/* A call whose answer is a buffer (fan curves); returns its length, 0 on failure */
	UInt32 callBuf(UInt32 methodId, UInt32 a0, UInt32 a1, UInt8 *out, UInt32 size);
	bool present(UInt32 devId);
	/* Linux asus_wmi_get_devstate_bits with STATUS_BIT: 0/1, or -1 */
	int status(UInt32 devId);
	UInt32 fanRPM(UInt32 devId);

	IOReturn setRGBLocked(UInt32 mode, UInt32 r, UInt32 g, UInt32 b, UInt32 speed, bool save);
	IOReturn setThermalLocked(UInt32 policy);
	IOReturn setChargeLocked(UInt32 percent);
	IOReturn setKbdLocked(UInt32 level);
	IOReturn setFnLockLocked(UInt32 on);
	IOReturn setOptimalBrightnessLocked(UInt32 on);
	UInt32 kbdLevelLocked();
	bool curveDev(UInt32 fan, UInt32 *dev);
	IOReturn writeCurveLocked(UInt32 fan, const Curve &c);
	void applyCurvesLocked(UInt32 policy);
	IOReturn setPolicyLocked(UInt32 policy);

	static void hotkeyTimerFired(OSObject *owner, IOTimerEventSource *sender);
	void handleHotkeys();
	bool asusSMCAttached();
	UInt32 readEvent();
	bool handleKey(UInt32 code);
	void toggleTouchpad();
	static bool touchNotify(void *target, void *ref, IOService *service, IONotifier *notifier);

	static IOReturn sleepWakeHandler(void *target, void *refCon, UInt32 messageType,
	                                 IOService *provider, void *arg, vm_size_t argSize);
	static void wakeTimerFired(OSObject *owner, IOTimerEventSource *sender);
	void reapply();
	void initHotkeys();

public:
	bool start(IOService *provider) override;
	void stop(IOService *provider) override;
	void free() override;
	IOReturn message(UInt32 type, IOService *provider, void *argument) override;

	/* Called by AsusWMIUserClient */
	void getInfo(AsusWMIInfo *info);
	IOReturn setKbdBrightness(UInt32 level);
	IOReturn setRGB(UInt32 mode, UInt32 r, UInt32 g, UInt32 b, UInt32 speed, bool save);
	IOReturn setRGBState(bool boot, bool awake, bool sleep, bool keyboard, bool save);
	IOReturn setThermalPolicy(UInt32 policy);
	IOReturn setChargeLimit(UInt32 percent);
	IOReturn setPanelOD(UInt32 on);
	IOReturn setDGPUDisabled(UInt32 disable);
	IOReturn setFnLock(UInt32 on);
	IOReturn setBootSound(UInt32 on);
	IOReturn setOptimalBrightness(UInt32 on);
	IOReturn getFanCurve(AsusFanCurve *c);
	IOReturn setFanCurve(const AsusFanCurve *c);
};

class AsusWMIUserClient : public IOUserClient {
	OSDeclareDefaultStructors(AsusWMIUserClient)

	AsusWMIControl *owner = nullptr;

	static IOReturn sGetInfo(OSObject *, void *, IOExternalMethodArguments *);
	static IOReturn sSetKbd(OSObject *, void *, IOExternalMethodArguments *);
	static IOReturn sSetRGB(OSObject *, void *, IOExternalMethodArguments *);
	static IOReturn sSetRGBState(OSObject *, void *, IOExternalMethodArguments *);
	static IOReturn sSetThermal(OSObject *, void *, IOExternalMethodArguments *);
	static IOReturn sSetCharge(OSObject *, void *, IOExternalMethodArguments *);
	static IOReturn sSetPanelOD(OSObject *, void *, IOExternalMethodArguments *);
	static IOReturn sSetDGPU(OSObject *, void *, IOExternalMethodArguments *);
	static IOReturn sGetFanCurve(OSObject *, void *, IOExternalMethodArguments *);
	static IOReturn sSetFanCurve(OSObject *, void *, IOExternalMethodArguments *);
	static IOReturn sSetFnLock(OSObject *, void *, IOExternalMethodArguments *);
	static IOReturn sSetBootSound(OSObject *, void *, IOExternalMethodArguments *);
	static IOReturn sSetOptimalBrightness(OSObject *, void *, IOExternalMethodArguments *);
	static const IOExternalMethodDispatch sMethods[kAsusSelCount];

public:
	bool start(IOService *provider) override;
	IOReturn clientClose() override;
	IOReturn externalMethod(uint32_t selector, IOExternalMethodArguments *args,
	                        IOExternalMethodDispatch *dispatch, OSObject *target,
	                        void *reference) override;
};

#endif
