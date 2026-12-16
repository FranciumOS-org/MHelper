/* SPDX-License-Identifier: GPL-2.0 */
/*
 * AsusWMIControl: ASUS laptop controls through the firmware's WMI method.
 *
 * Protocol (IDs, argument packing, result checks) follows Linux
 * drivers/platform/x86/asus-wmi.c; the code is our own.
 */
#include <IOKit/IOLib.h>
#include <IOKit/IOMessage.h>
#include <IOKit/pwr_mgt/RootDomain.h>
#include <libkern/c++/OSSet.h>
#include <libkern/c++/OSSymbol.h>
#include <libkern/c++/OSData.h>
#include <libkern/c++/OSNumber.h>
#include <libkern/c++/OSString.h>

#include "AsusWMIControl.hpp"

#define LOG(fmt, ...) IOLog("AsusWMIControl: " fmt "\n", ##__VA_ARGS__)

#define ASUS_WMI_DSTS_UNKNOWN_BIT 0x00000002
#define ASUS_WMI_FNLOCK_BIOS_DISABLED 0x00000001

/* VoodooI2C / VoodooPS2 touchpad switch (the messages AsusSMC sends them) */
#define kDeliverNotifications   "RM,deliverNotifications"
#define kKeyboardSetTouchStatus iokit_vendor_specific_msg(100)  /* data: bool* */
#define kKeyboardGetTouchStatus iokit_vendor_specific_msg(101)  /* data: bool* */

/* Consumer usages (HID page 0x0C) */
enum {
	kCsmrBrightnessUp = 0x6F, kCsmrBrightnessDown = 0x70,
	kCsmrNext = 0xB5, kCsmrPrevious = 0xB6, kCsmrPlayPause = 0xCD,
	kCsmrMute = 0xE2, kCsmrVolumeUp = 0xE9, kCsmrVolumeDown = 0xEA,
};

struct BiosArgs { UInt32 arg[6]; } __attribute__((packed));

struct WdgBlock {
	UInt8 guid[16];
	char  object_id[2];
	UInt8 instance_count;
	UInt8 flags;
} __attribute__((packed));
static_assert(sizeof(WdgBlock) == 20, "_WDG entries are 20 bytes");

static const UInt8 kMgmtGuid[16] = {
	0xD0, 0x5E, 0x84, 0x97, 0x6D, 0x4E, 0xDE, 0x11,
	0x8A, 0x39, 0x08, 0x00, 0x20, 0x0C, 0x9A, 0x66,
};

OSDefineMetaClassAndStructors(AsusWMIControl, IOService)

/* ------------------------------------------------------------------ */
/* WMI                                                                 */
/* ------------------------------------------------------------------ */

bool AsusWMIControl::findMethod()
{
	OSObject *obj = nullptr;
	if (acpi->evaluateObject("_WDG", &obj) != kIOReturnSuccess || !obj)
		return false;
	bool found = false;
	if (OSData *wdg = OSDynamicCast(OSData, obj)) {
		const WdgBlock *b = (const WdgBlock *)wdg->getBytesNoCopy();
		unsigned n = wdg->getLength() / sizeof(WdgBlock);
		for (unsigned i = 0; i < n && !found; i++) {
			if (memcmp(b[i].guid, kMgmtGuid, sizeof(kMgmtGuid)) || !(b[i].flags & 0x2))
				continue;
			method[0] = 'W';
			method[1] = 'M';
			method[2] = b[i].object_id[0];
			method[3] = b[i].object_id[1];
			found = acpi->validateObject(method) == kIOReturnSuccess;
		}
	}
	obj->release();
	return found;
}

void AsusWMIControl::pickDsts()
{
	OSObject *obj = nullptr;
	if (acpi->evaluateObject("_UID", &obj) != kIOReturnSuccess || !obj)
		return;
	if (OSString *s = OSDynamicCast(OSString, obj))
		if (s->isEqualTo("ASUSWMI"))
			dstsId = ASUS_WMI_METHODID_DCTS;
	obj->release();
}

IOReturn AsusWMIControl::callArgs(UInt32 methodId, const UInt32 a[6], OSObject **result)
{
	BiosArgs args = {};
	memcpy(args.arg, a, sizeof(args.arg));

	OSObject *params[3] = {
		OSNumber::withNumber(0ULL, 32),
		OSNumber::withNumber((unsigned long long)methodId, 32),
		OSData::withBytes(&args, sizeof(args)),
	};
	IOReturn rc = kIOReturnNoMemory;
	if (params[0] && params[1] && params[2])
		rc = acpi->evaluateObject(method, result, params, 3);
	for (OSObject *p : params)
		if (p)
			p->release();
	return rc;
}

bool AsusWMIControl::call(UInt32 methodId, UInt32 a0, UInt32 a1, UInt32 a2, UInt32 *ret)
{
	const UInt32 a[6] = { a0, a1, a2, 0, 0, 0 };
	OSObject *result = nullptr;
	IOReturn rc = callArgs(methodId, a, &result);

	/* Like Linux asus_wmi_evaluate_method3: a result that is not an
	 * integer reads as 0; only an ACPI failure or 0xFFFFFFFE is an error. */
	UInt32 v = 0;
	if (rc == kIOReturnSuccess && result) {
		if (OSNumber *n = OSDynamicCast(OSNumber, result))
			v = n->unsigned32BitValue();
		else if (OSData *d = OSDynamicCast(OSData, result))
			if (d->getLength() >= 4)
				memcpy(&v, d->getBytesNoCopy(), 4);
	}
	if (result)
		result->release();
	if (ret)
		*ret = v;
	return rc == kIOReturnSuccess && v != ASUS_WMI_UNSUPPORTED_METHOD;
}

/* Linux asus_wmi_evaluate_method_buf: only a non-empty buffer counts */
UInt32 AsusWMIControl::callBuf(UInt32 methodId, UInt32 a0, UInt32 a1, UInt8 *out, UInt32 size)
{
	const UInt32 a[6] = { a0, a1, 0, 0, 0, 0 };
	OSObject *result = nullptr;
	UInt32 len = 0;
	if (callArgs(methodId, a, &result) == kIOReturnSuccess && result) {
		if (OSData *d = OSDynamicCast(OSData, result)) {
			len = d->getLength();
			if (len > size)
				len = 0;
			else if (len)
				memcpy(out, d->getBytesNoCopy(), len);
		}
	}
	if (result)
		result->release();
	return len;
}

bool AsusWMIControl::present(UInt32 devId)
{
	UInt32 v;
	return call(dstsId, devId, 0, 0, &v) && v != ~0U && (v & ASUS_WMI_DSTS_PRESENCE_BIT);
}

int AsusWMIControl::status(UInt32 devId)
{
	UInt32 v;
	if (!call(dstsId, devId, 0, 0, &v) || v == ~0U || !(v & ASUS_WMI_DSTS_PRESENCE_BIT) ||
	    (v & ASUS_WMI_DSTS_UNKNOWN_BIT))
		return -1;
	return v & ASUS_WMI_DSTS_STATUS_BIT;
}

UInt32 AsusWMIControl::fanRPM(UInt32 devId)
{
	UInt32 v;
	if (!call(dstsId, devId, 0, 0, &v) || v == ~0U || !(v & ASUS_WMI_DSTS_PRESENCE_BIT))
		return ASUS_UNKNOWN;
	return (v & 0xFFFF) * 100;
}

void AsusWMIControl::detect()
{
	IOLockLock(lock);
	if (present(ASUS_WMI_DEVID_KBD_BACKLIGHT))
		features |= kAsusFeatKbdBacklight;
	if (present(ASUS_WMI_DEVID_TUF_RGB_MODE))
		rgbDev = ASUS_WMI_DEVID_TUF_RGB_MODE;
	else if (present(ASUS_WMI_DEVID_TUF_RGB_MODE2))
		rgbDev = ASUS_WMI_DEVID_TUF_RGB_MODE2;
	if (rgbDev)
		features |= kAsusFeatRGB;
	if (present(ASUS_WMI_DEVID_TUF_RGB_STATE))
		features |= kAsusFeatRGBState;
	if (present(ASUS_WMI_DEVID_THROTTLE_THERMAL_POLICY)) {
		thermalDev = ASUS_WMI_DEVID_THROTTLE_THERMAL_POLICY;
		features |= kAsusFeatThermal;
	} else if (present(ASUS_WMI_DEVID_THROTTLE_THERMAL_POLICY_VIVO)) {
		thermalDev = ASUS_WMI_DEVID_THROTTLE_THERMAL_POLICY_VIVO;
		features |= kAsusFeatThermal | kAsusFeatThermalVivo;
	}
	if (present(ASUS_WMI_DEVID_CPU_FAN_CTRL))
		features |= kAsusFeatCPUFan;
	if (present(ASUS_WMI_DEVID_GPU_FAN_CTRL))
		features |= kAsusFeatGPUFan;
	if (present(ASUS_WMI_DEVID_MID_FAN_CTRL))
		features |= kAsusFeatMidFan;
	if (present(ASUS_WMI_DEVID_RSOC))
		features |= kAsusFeatChargeLimit;
	if (present(ASUS_WMI_DEVID_PANEL_OD))
		features |= kAsusFeatPanelOD;
	if (present(ASUS_WMI_DEVID_DGPU))
		features |= kAsusFeatDGPU;
	if (present(ASUS_WMI_DEVID_GPU_MUX))
		muxDev = ASUS_WMI_DEVID_GPU_MUX;
	else if (present(ASUS_WMI_DEVID_GPU_MUX_VIVO))
		muxDev = ASUS_WMI_DEVID_GPU_MUX_VIVO;
	if (muxDev)
		features |= kAsusFeatGPUMux;
	if (present(ASUS_WMI_DEVID_BOOT_SOUND))
		features |= kAsusFeatBootSound;
	if (present(ASUS_WMI_DEVID_OPTIMAL_BRIGHTNESS))
		features |= kAsusFeatOptimalBrightness;
	/* Linux asus_wmi_has_fnlock_key: here bit 0 means the BIOS has it switched off */
	UInt32 fn;
	if (call(dstsId, ASUS_WMI_DEVID_FNLOCK, 0, 0, &fn) && fn != ~0U &&
	    (fn & ASUS_WMI_DSTS_PRESENCE_BIT) && !(fn & ASUS_WMI_FNLOCK_BIOS_DISABLED))
		features |= kAsusFeatFnLock;
	/* Curve IDs answer with the curve (16 bytes), not status bits */
	UInt8 buf[32];
	if (callBuf(dstsId, ASUS_WMI_DEVID_CPU_FAN_CURVE, 0, buf, sizeof(buf)) >= 16)
		features |= kAsusFeatCPUFanCurve;
	if (callBuf(dstsId, ASUS_WMI_DEVID_GPU_FAN_CURVE, 0, buf, sizeof(buf)) >= 16)
		features |= kAsusFeatGPUFanCurve;
	if (callBuf(dstsId, ASUS_WMI_DEVID_MID_FAN_CURVE, 0, buf, sizeof(buf)) >= 16)
		features |= kAsusFeatMidFanCurve;
	IOLockUnlock(lock);
}

/* ------------------------------------------------------------------ */
/* Lifecycle                                                           */
/* ------------------------------------------------------------------ */

bool AsusWMIControl::start(IOService *provider)
{
	acpi = OSDynamicCast(IOACPIPlatformDevice, provider);
	if (!acpi || !findMethod())
		return false;   /* another PNP0C14 device */
	if (!IOService::start(provider))
		return false;

	lock = IOLockAlloc();
	workLoop = IOWorkLoop::workLoop();
	if (workLoop) {
		wakeTimer = IOTimerEventSource::timerEventSource(this, wakeTimerFired);
		hotkeyTimer = IOTimerEventSource::timerEventSource(this, hotkeyTimerFired);
	}
	if (!lock || !workLoop || !wakeTimer || !hotkeyTimer ||
	    workLoop->addEventSource(wakeTimer) != kIOReturnSuccess ||
	    workLoop->addEventSource(hotkeyTimer) != kIOReturnSuccess) {
		LOG("out of memory");
		stop(provider);
		return false;
	}

	pickDsts();
	detect();
	initHotkeys();
	LOG("%s on %s, %s, features 0x%x", method, provider->getName(),
	    dstsId == ASUS_WMI_METHODID_DCTS ? "DCTS" : "DSTS", features);

	setProperty("Features", features, 32);

	touchServices = OSSet::withCapacity(2);
	if (const OSSymbol *key = OSSymbol::withCString(kDeliverNotifications)) {
		if (OSDictionary *match = propertyMatching(key, kOSBooleanTrue)) {
			touchPublish = addMatchingNotification(gIOFirstPublishNotification, match, touchNotify, this);
			touchTerminate = addMatchingNotification(gIOTerminatedNotification, match, touchNotify, this);
			match->release();
		}
		key->release();
	}
	hidKeyboard = OSTypeAlloc(MHelperHIDKeyboard);
	if (hidKeyboard && (!hidKeyboard->init(nullptr) || !hidKeyboard->attach(this) ||
	                    !hidKeyboard->start(this))) {
		hidKeyboard->detach(this);
		OSSafeReleaseNULL(hidKeyboard);
		LOG("no virtual keyboard: media Fn keys won't work");
	}
	sleepWakeNotifier = registerPrioritySleepWakeInterest(sleepWakeHandler, this);
	registerService();
	return true;
}

void AsusWMIControl::stop(IOService *provider)
{
	if (sleepWakeNotifier) {
		sleepWakeNotifier->remove();
		sleepWakeNotifier = nullptr;
	}
	if (touchPublish) { touchPublish->remove(); touchPublish = nullptr; }
	if (touchTerminate) { touchTerminate->remove(); touchTerminate = nullptr; }
	if (hidKeyboard) {
		hidKeyboard->terminate(kIOServiceSynchronous);
		OSSafeReleaseNULL(hidKeyboard);
	}
	IOTimerEventSource **timers[] = { &wakeTimer, &hotkeyTimer };
	for (IOTimerEventSource **t : timers) {
		if (!*t)
			continue;
		(*t)->cancelTimeout();
		if (workLoop)
			workLoop->removeEventSource(*t);
		(*t)->release();
		*t = nullptr;
	}
	IOService::stop(provider);
}

void AsusWMIControl::free()
{
	if (workLoop) {
		workLoop->release();
		workLoop = nullptr;
	}
	OSSafeReleaseNULL(touchServices);
	if (lock) {
		IOLockFree(lock);
		lock = nullptr;
	}
	IOService::free();
}

IOReturn AsusWMIControl::sleepWakeHandler(void *target, void *, UInt32 messageType,
                                          IOService *, void *, vm_size_t)
{
	AsusWMIControl *self = (AsusWMIControl *)target;
	/* Out of the power-management path: the firmware wants a moment after wake. */
	if (messageType == kIOMessageSystemHasPoweredOn && self->wakeTimer)
		self->wakeTimer->setTimeoutMS(1500);
	return kIOReturnSuccess;
}

void AsusWMIControl::wakeTimerFired(OSObject *owner, IOTimerEventSource *)
{
	((AsusWMIControl *)owner)->reapply();
}

/*
 * ATKD notifications (Fn keys). Codes from Linux asus-wmi NOTIFY_*. Notification
 * 0xFF means the code is in the firmware's queue (_WED); while AsusSMC is loaded
 * we leave it there, since a second reader would steal its keys. Firmware calls
 * are done on the work loop, not in notify context.
 */
IOReturn AsusWMIControl::message(UInt32 type, IOService *provider, void *argument)
{
	if (type != kIOACPIMessageDeviceNotification || !argument) {
		LOG("message 0x%x from %s", type, provider ? provider->getName() : "?");
		return IOService::message(type, provider, argument);
	}

	UInt32 code = *(UInt32 *)argument;
	if (code == 0xFF) {
		/* The key is in the firmware's queue. AsusSMC, when loaded, has already taken it. */
		if (asusSMCAttached()) {
			if (!warnedAsusSMC) {
				warnedAsusSMC = true;
				LOG("AsusSMC reads the Fn keys (_WED): remove AsusSMC.kext for MHelper's Fn keys");
			}
			return kIOReturnSuccess;
		}
		code = readEvent();
	}
	/* No lock here: atomics only, so this ACPI thread never waits on a firmware call */
	lastEvent = code;   /* an aligned 32-bit store */
	OSIncrementAtomic((volatile SInt32 *)&eventCount);
	bool ours = handleKey(code);
	LOG("Fn key 0x%02x%s", code, ours ? "" : " (not handled)");
	return kIOReturnSuccess;
}

bool AsusWMIControl::asusSMCAttached()
{
	bool found = false;
	if (OSIterator *it = acpi->getClientIterator()) {
		while (OSObject *o = it->getNextObject())
			if (!strcmp(o->getMetaClass()->getClassName(), "AsusSMC"))
				found = true;
		it->release();
	}
	return found;
}

/* _WED(0xFF): the next event from the firmware's queue (as Linux's WMI bus does) */
UInt32 AsusWMIControl::readEvent()
{
	OSObject *arg = OSNumber::withNumber(0xFFULL, 32);
	OSObject *result = nullptr;
	UInt32 code = 0xFF;
	if (arg && acpi->evaluateObject("_WED", &result, &arg, 1) == kIOReturnSuccess)
		if (OSNumber *n = OSDynamicCast(OSNumber, result))
			code = n->unsigned32BitValue();
	OSSafeReleaseNULL(result);
	OSSafeReleaseNULL(arg);
	return code;
}

/*
 * Codes from Linux asus-wmi / asus-nb-wmi and AsusSMC. Our own features are
 * counted and run on the work loop; media keys go out at once.
 */
bool AsusWMIControl::handleKey(UInt32 code)
{
	bool timer = false;
	UInt16 media = 0;
	switch (code) {
	case 0xC4: OSIncrementAtomic(&pendingKbd); timer = true; break;       /* kbd backlight up */
	case 0xC5: OSDecrementAtomic(&pendingKbd); timer = true; break;       /* kbd backlight down */
	case 0xC7: OSIncrementAtomic(&pendingKbdToggle); timer = true; break; /* kbd backlight toggle */
	case 0xAE:                                                            /* Fn+F5 mode */
	case 0x99: OSIncrementAtomic(&pendingModeCycle); timer = true; break; /* fan boost key */
	case 0xB3: OSIncrementAtomic(&pendingAura); timer = true; break;      /* Fn+F4 Aura */
	case 0x5E: OSIncrementAtomic(&pendingSleep); timer = true; break;     /* sleep */
	case 0x6B: OSIncrementAtomic(&pendingTouchpad); timer = true; break;  /* touchpad on/off */
	case 0x4E: OSIncrementAtomic(&pendingFnLock); timer = true; break;    /* Fn+Esc */
	case 0x30: media = kCsmrVolumeUp; break;
	case 0x31: media = kCsmrVolumeDown; break;
	case 0x32: media = kCsmrMute; break;
	case 0x40: case 0x8A: media = kCsmrPrevious; break;
	case 0x41: case 0x82: media = kCsmrNext; break;
	case 0x45: case 0x5C: media = kCsmrPlayPause; break;
	case 0x57: case 0x58: case 0xC6: return true;                         /* AC / ALS notices */
	default:
		if (code >= 0x11 && code <= 0x1F)
			media = kCsmrBrightnessUp;
		else if (code >= 0x20 && code <= 0x2E)
			media = kCsmrBrightnessDown;
		else
			return false;
	}
	if (media && hidKeyboard)
		hidKeyboard->pressConsumer(media);
	if (timer && hotkeyTimer)
		hotkeyTimer->setTimeoutMS(1);
	return true;
}

void AsusWMIControl::toggleTouchpad()
{
	IOLockLock(lock);
	OSSet *services = touchServices ? OSSet::withSet(touchServices) : nullptr;
	IOLockUnlock(lock);
	if (!services)
		return;
	bool enabled = true;
	if (OSCollectionIterator *it = OSCollectionIterator::withCollection(services)) {
		while (IOService *s = OSDynamicCast(IOService, it->getNextObject()))
			s->message(kKeyboardGetTouchStatus, this, &enabled);
		it->reset();
		enabled = !enabled;
		while (IOService *s = OSDynamicCast(IOService, it->getNextObject()))
			s->message(kKeyboardSetTouchStatus, this, &enabled);
		it->release();
	}
	services->release();
	LOG("touchpad %s", enabled ? "on" : "off");
}

bool AsusWMIControl::touchNotify(void *target, void *, IOService *service, IONotifier *notifier)
{
	AsusWMIControl *self = (AsusWMIControl *)target;
	IOLockLock(self->lock);
	if (self->touchServices) {
		if (notifier == self->touchTerminate)
			self->touchServices->removeObject(service);
		else
			self->touchServices->setObject(service);
	}
	IOLockUnlock(self->lock);
	return true;
}

void AsusWMIControl::hotkeyTimerFired(OSObject *owner, IOTimerEventSource *)
{
	((AsusWMIControl *)owner)->handleHotkeys();
}

void AsusWMIControl::handleHotkeys()
{
	/* Take the counts and zero them in one step each */
	SInt32 kbd = (SInt32)OSBitAndAtomic(0, (volatile UInt32 *)&pendingKbd);
	SInt32 toggle = (SInt32)OSBitAndAtomic(0, (volatile UInt32 *)&pendingKbdToggle);
	SInt32 cycle = (SInt32)OSBitAndAtomic(0, (volatile UInt32 *)&pendingModeCycle);
	SInt32 aura = (SInt32)OSBitAndAtomic(0, (volatile UInt32 *)&pendingAura);
	SInt32 sleep = (SInt32)OSBitAndAtomic(0, (volatile UInt32 *)&pendingSleep);
	SInt32 touchpad = (SInt32)OSBitAndAtomic(0, (volatile UInt32 *)&pendingTouchpad);
	SInt32 fnKey = (SInt32)OSBitAndAtomic(0, (volatile UInt32 *)&pendingFnLock);
	IOLockLock(lock);

	if ((kbd || toggle) && (features & kAsusFeatKbdBacklight)) {
		SInt32 level = (SInt32)kbdLevelLocked();
		if (toggle & 1)
			level = level ? 0 : (SInt32)kbdLastOn;
		level += kbd;
		if (level < 0) level = 0;
		if (level > 3) level = 3;
		if (setKbdLocked((UInt32)level) == kIOReturnSuccess) {
			kbdLevel = (UInt32)level;
			if (level)
				kbdLastOn = (UInt32)level;
		}
	}
	if (cycle && (features & kAsusFeatThermal)) {
		/* G-Helper's order: Balanced -> Turbo -> Silent -> Balanced */
		static const UInt32 next[3] = { ASUS_POLICY_TURBO, ASUS_POLICY_SILENT, ASUS_POLICY_BALANCED };
		UInt32 p = thermalPolicy == ASUS_UNKNOWN ? ASUS_POLICY_SILENT : thermalPolicy;
		for (SInt32 i = 0; i < cycle; i++)
			p = next[p];
		setPolicyLocked(p);
	}
	if (aura && (features & kAsusFeatRGB)) {
		/* Static -> Breathing -> Colour cycle -> Strobe, keeping the colour */
		static const UInt32 modes[4] = { 0, 1, 2, 10 };
		UInt32 i = 0;
		if (rgb[0] != ASUS_UNKNOWN)
			for (UInt32 k = 0; k < 4; k++)
				if (modes[k] == rgb[0])
					i = k;
		i = (i + (UInt32)aura) % 4;
		UInt32 r = rgb[0] == ASUS_UNKNOWN ? 255 : rgb[1], g = rgb[0] == ASUS_UNKNOWN ? 255 : rgb[2];
		UInt32 b = rgb[0] == ASUS_UNKNOWN ? 255 : rgb[3], speed = rgb[0] == ASUS_UNKNOWN ? 1 : rgb[4];
		if (setRGBLocked(modes[i], r, g, b, speed, false) == kIOReturnSuccess) {
			rgb[0] = modes[i]; rgb[1] = r; rgb[2] = g; rgb[3] = b; rgb[4] = speed;
		}
	}
	if ((fnKey & 1) && (features & kAsusFeatFnLock)) {
		/* The firmware can't tell us the state; never set counts as locked, Linux's default */
		UInt32 on = fnLock == 0;
		if (setFnLockLocked(on) == kIOReturnSuccess)
			fnLock = on;
	}
	IOLockUnlock(lock);
	if (touchpad & 1)
		toggleTouchpad();
	if (sleep)
		getPMRootDomain()->receivePowerNotification(kIOPMSleepNow);
}

/*
 * WMI INIT: on ASUS firmware it sets the flag (ATKP) the Fn-key handlers check
 * before they notify ATKD. Linux asus_wmi_platform_init and AsusSMC call it at
 * start; it changes no setting. Called again after wake.
 */
void AsusWMIControl::initHotkeys()
{
	UInt32 v = 0;
	IOLockLock(lock);
	bool ok = call(ASUS_WMI_METHODID_INIT, 0, 0, 0, &v);
	IOLockUnlock(lock);
	LOG("INIT %s (0x%x)", ok ? "done" : "not supported", v);
}

/* Only what a client set (and INIT, as at start); a fresh load writes no setting. */
void AsusWMIControl::reapply()
{
	initHotkeys();
	IOLockLock(lock);
	if (rgb[0] != ASUS_UNKNOWN)
		setRGBLocked(rgb[0], rgb[1], rgb[2], rgb[3], rgb[4], false);
	if (kbdLevel != ASUS_UNKNOWN)
		setKbdLocked(kbdLevel);
	if (thermalPolicy != ASUS_UNKNOWN)
		setPolicyLocked(thermalPolicy);
	if (chargeLimit != ASUS_UNKNOWN)
		setChargeLocked(chargeLimit);
	if (fnLock != ASUS_UNKNOWN)
		setFnLockLocked(fnLock);
	if (optimalBrightness != ASUS_UNKNOWN)
		setOptimalBrightnessLocked(optimalBrightness);
	IOLockUnlock(lock);
	LOG("settings reapplied after wake");
}

/* ------------------------------------------------------------------ */
/* Features                                                            */
/* ------------------------------------------------------------------ */

void AsusWMIControl::getInfo(AsusWMIInfo *info)
{
	bzero(info, sizeof(*info));
	info->version = 2;
	IOLockLock(lock);
	info->features = features;

	info->kbdLevel = (features & kAsusFeatKbdBacklight) ? kbdLevelLocked() : ASUS_UNKNOWN;
	info->thermalPolicy = thermalPolicy;
	info->chargeLimit = chargeLimit;

	int s;
	info->panelOD = (features & kAsusFeatPanelOD) && (s = status(ASUS_WMI_DEVID_PANEL_OD)) >= 0
	                ? (UInt32)s : ASUS_UNKNOWN;
	info->dgpuDisabled = (features & kAsusFeatDGPU) && (s = status(ASUS_WMI_DEVID_DGPU)) >= 0
	                     ? (UInt32)s : ASUS_UNKNOWN;
	info->gpuMux = muxDev && (s = status(muxDev)) >= 0 ? (UInt32)s : ASUS_UNKNOWN;
	info->cpuFanRPM = (features & kAsusFeatCPUFan) ? fanRPM(ASUS_WMI_DEVID_CPU_FAN_CTRL) : ASUS_UNKNOWN;
	info->gpuFanRPM = (features & kAsusFeatGPUFan) ? fanRPM(ASUS_WMI_DEVID_GPU_FAN_CTRL) : ASUS_UNKNOWN;

	info->rgbMode = rgb[0];
	info->rgbR = rgb[1];
	info->rgbG = rgb[2];
	info->rgbB = rgb[3];
	info->rgbSpeed = rgb[4];
	info->lastEvent = lastEvent;
	info->eventCount = eventCount;
	info->fnLock = fnLock;
	info->optimalBrightness = (features & kAsusFeatOptimalBrightness) && (s = status(ASUS_WMI_DEVID_OPTIMAL_BRIGHTNESS)) >= 0
	                          ? (UInt32)s : ASUS_UNKNOWN;
	info->bootSound = (features & kAsusFeatBootSound) && (s = status(ASUS_WMI_DEVID_BOOT_SOUND)) >= 0
	                  ? (UInt32)s : ASUS_UNKNOWN;
	info->midFanRPM = (features & kAsusFeatMidFan) ? fanRPM(ASUS_WMI_DEVID_MID_FAN_CTRL) : ASUS_UNKNOWN;
	info->kbdLevelSet = kbdLevel;
	IOLockUnlock(lock);
}

IOReturn AsusWMIControl::setKbdLocked(UInt32 level)
{
	UInt32 ret;
	/* DEVS returns 0 on some machines; only a failed call counts. */
	if (!call(ASUS_WMI_METHODID_DEVS, ASUS_WMI_DEVID_KBD_BACKLIGHT, 0x80 | level, 0, &ret))
		return kIOReturnIOError;
	return kIOReturnSuccess;
}

/* bits 0-2 level, bit 7 on; 0x8000 is "unknown" (Linux kbd_led_read) */
UInt32 AsusWMIControl::kbdLevelLocked()
{
	UInt32 v;
	if (call(dstsId, ASUS_WMI_DEVID_KBD_BACKLIGHT, 0, 0, &v) && (v & ASUS_WMI_DSTS_PRESENCE_BIT))
		return ((v & 0xFFFF) == 0x8000) ? 0 : (v & 0x7);
	return kbdLevel == ASUS_UNKNOWN ? 0 : kbdLevel;
}

IOReturn AsusWMIControl::setKbdBrightness(UInt32 level)
{
	if (!(features & kAsusFeatKbdBacklight))
		return kIOReturnUnsupported;
	if (level > 3)
		return kIOReturnBadArgument;
	IOLockLock(lock);
	IOReturn rc = setKbdLocked(level);
	if (rc == kIOReturnSuccess) {
		kbdLevel = level;
		if (level)
			kbdLastOn = level;
	}
	IOLockUnlock(lock);
	return rc;
}

/* Linux kbd_rgb_mode_store */
IOReturn AsusWMIControl::setRGBLocked(UInt32 mode, UInt32 r, UInt32 g, UInt32 b,
                                      UInt32 speed, bool save)
{
	static const UInt8 speeds[3] = { 0xe1, 0xeb, 0xf5 };
	UInt32 cmd = save ? 0xb4 : 0xb3;
	if (mode >= 12 || mode == 9)
		mode = 10;
	UInt32 a1 = cmd | (mode << 8) | (r << 16) | (g << 24);
	UInt32 a2 = b | ((UInt32)speeds[speed] << 8);
	if (!call(ASUS_WMI_METHODID_DEVS, rgbDev, a1, a2, nullptr))
		return kIOReturnIOError;
	return kIOReturnSuccess;
}

IOReturn AsusWMIControl::setRGB(UInt32 mode, UInt32 r, UInt32 g, UInt32 b, UInt32 speed, bool save)
{
	if (!(features & kAsusFeatRGB))
		return kIOReturnUnsupported;
	if (r > 255 || g > 255 || b > 255 || speed > 2 || mode > 255)
		return kIOReturnBadArgument;
	IOLockLock(lock);
	IOReturn rc = setRGBLocked(mode, r, g, b, speed, save);
	if (rc == kIOReturnSuccess) {
		rgb[0] = mode;
		rgb[1] = r;
		rgb[2] = g;
		rgb[3] = b;
		rgb[4] = speed;
	}
	IOLockUnlock(lock);
	return rc;
}

/* Linux kbd_rgb_state_store: 0xbd is required in the low byte */
IOReturn AsusWMIControl::setRGBState(bool boot, bool awake, bool sleep, bool keyboard, bool save)
{
	if (!(features & kAsusFeatRGBState))
		return kIOReturnUnsupported;
	UInt32 flags = (boot ? 1u << 1 : 0) | (awake ? 1u << 3 : 0) |
	               (sleep ? 1u << 5 : 0) | (keyboard ? 1u << 7 : 0);
	UInt32 cmd = save ? 1u << 2 : 0;
	IOLockLock(lock);
	bool ok = call(ASUS_WMI_METHODID_DEVS, ASUS_WMI_DEVID_TUF_RGB_STATE,
	               0xbd | (cmd << 8) | (flags << 16), 0, nullptr);
	IOLockUnlock(lock);
	return ok ? kIOReturnSuccess : kIOReturnIOError;
}

IOReturn AsusWMIControl::setThermalLocked(UInt32 policy)
{
	UInt32 value = policy;
	if (thermalDev == ASUS_WMI_DEVID_THROTTLE_THERMAL_POLICY_VIVO) {
		static const UInt32 vivo[3] = {
			ASUS_THERMAL_POLICY_BALANCED_VIVO,
			ASUS_THERMAL_POLICY_TURBO_VIVO,
			ASUS_THERMAL_POLICY_SILENT_VIVO,
		};
		value = vivo[policy];
	}
	/* Some machines return no result code; Linux ignores it too. */
	if (!call(ASUS_WMI_METHODID_DEVS, thermalDev, value, 0, nullptr))
		return kIOReturnIOError;
	return kIOReturnSuccess;
}

IOReturn AsusWMIControl::setThermalPolicy(UInt32 policy)
{
	if (!(features & kAsusFeatThermal))
		return kIOReturnUnsupported;
	if (policy > ASUS_POLICY_SILENT)
		return kIOReturnBadArgument;
	IOLockLock(lock);
	IOReturn rc = setPolicyLocked(policy);
	IOLockUnlock(lock);
	return rc;
}

/* The mode, then that mode's custom fan curves (setting the mode resets the fans to auto). */
IOReturn AsusWMIControl::setPolicyLocked(UInt32 policy)
{
	IOReturn rc = setThermalLocked(policy);
	if (rc != kIOReturnSuccess)
		return rc;
	thermalPolicy = policy;
	applyCurvesLocked(policy);
	return kIOReturnSuccess;
}

IOReturn AsusWMIControl::setChargeLocked(UInt32 percent)
{
	UInt32 ret;
	if (!call(ASUS_WMI_METHODID_DEVS, ASUS_WMI_DEVID_RSOC, percent, 0, &ret) || ret != 1)
		return kIOReturnIOError;
	return kIOReturnSuccess;
}

IOReturn AsusWMIControl::setChargeLimit(UInt32 percent)
{
	if (!(features & kAsusFeatChargeLimit))
		return kIOReturnUnsupported;
	if (percent < 20 || percent > 100)
		return kIOReturnBadArgument;
	IOLockLock(lock);
	IOReturn rc = setChargeLocked(percent);
	if (rc == kIOReturnSuccess)
		chargeLimit = percent;
	IOLockUnlock(lock);
	return rc;
}

IOReturn AsusWMIControl::setPanelOD(UInt32 on)
{
	if (!(features & kAsusFeatPanelOD))
		return kIOReturnUnsupported;
	if (on > 1)
		return kIOReturnBadArgument;
	UInt32 ret;
	IOLockLock(lock);
	bool ok = call(ASUS_WMI_METHODID_DEVS, ASUS_WMI_DEVID_PANEL_OD, on, 0, &ret) && ret <= 1;
	IOLockUnlock(lock);
	return ok ? kIOReturnSuccess : kIOReturnIOError;
}

IOReturn AsusWMIControl::setFnLockLocked(UInt32 on)
{
	/* Linux asus_wmi_fnlock_update ignores the result code too */
	return call(ASUS_WMI_METHODID_DEVS, ASUS_WMI_DEVID_FNLOCK, on, 0, nullptr)
	       ? kIOReturnSuccess : kIOReturnIOError;
}

IOReturn AsusWMIControl::setFnLock(UInt32 on)
{
	if (!(features & kAsusFeatFnLock))
		return kIOReturnUnsupported;
	if (on > 1)
		return kIOReturnBadArgument;
	IOLockLock(lock);
	IOReturn rc = setFnLockLocked(on);
	if (rc == kIOReturnSuccess)
		fnLock = on;
	IOLockUnlock(lock);
	return rc;
}

/*
 * Optimal display brightness: the firmware changes the backlight by the picture
 * (ASUS's "Optimal" mode). Off is 0; G-Helper's "auto" (2, depends on power) is
 * left out for now: the app sets 0 or 1.
 */
IOReturn AsusWMIControl::setOptimalBrightnessLocked(UInt32 on)
{
	UInt32 ret;
	bool ok = call(ASUS_WMI_METHODID_DEVS, ASUS_WMI_DEVID_OPTIMAL_BRIGHTNESS, on, 0, &ret);
	return ok ? kIOReturnSuccess : kIOReturnIOError;
}

IOReturn AsusWMIControl::setOptimalBrightness(UInt32 on)
{
	if (!(features & kAsusFeatOptimalBrightness))
		return kIOReturnUnsupported;
	if (on > 1)
		return kIOReturnBadArgument;
	IOLockLock(lock);
	IOReturn rc = setOptimalBrightnessLocked(on);
	if (rc == kIOReturnSuccess)
		optimalBrightness = on;
	IOLockUnlock(lock);
	LOG("optimal display brightness %s", on ? "on" : "off");
	return rc;
}

/* Linux boot_sound_store */
IOReturn AsusWMIControl::setBootSound(UInt32 on)
{
	if (!(features & kAsusFeatBootSound))
		return kIOReturnUnsupported;
	if (on > 1)
		return kIOReturnBadArgument;
	UInt32 ret;
	IOLockLock(lock);
	bool ok = call(ASUS_WMI_METHODID_DEVS, ASUS_WMI_DEVID_BOOT_SOUND, on, 0, &ret) && ret <= 1;
	IOLockUnlock(lock);
	return ok ? kIOReturnSuccess : kIOReturnIOError;
}

/* Linux dgpu_disable_store: never disable the dGPU while the MUX is in dGPU mode. */
IOReturn AsusWMIControl::setDGPUDisabled(UInt32 disable)
{
	if (!(features & kAsusFeatDGPU))
		return kIOReturnUnsupported;
	if (disable > 1)
		return kIOReturnBadArgument;
	IOLockLock(lock);
	IOReturn rc = kIOReturnSuccess;
	if (muxDev) {
		int mux = status(muxDev);
		if (mux < 0)
			rc = kIOReturnIOError;
		else if (mux == 0 && disable)
			rc = kIOReturnNotPermitted;
	}
	if (rc == kIOReturnSuccess) {
		UInt32 ret;
		if (!call(ASUS_WMI_METHODID_DEVS, ASUS_WMI_DEVID_DGPU, disable, 0, &ret) || ret > 1)
			rc = kIOReturnIOError;
	}
	IOLockUnlock(lock);
	if (rc == kIOReturnSuccess)
		LOG("dGPU %s", disable ? "disabled (Eco)" : "enabled");
	return rc;
}

/* ------------------------------------------------------------------ */
/* Fan curves (Linux asus-wmi fan_curve_*)                             */
/* ------------------------------------------------------------------ */

bool AsusWMIControl::curveDev(UInt32 fan, UInt32 *dev)
{
	if (fan == kAsusFanCPU && (features & kAsusFeatCPUFanCurve)) {
		*dev = ASUS_WMI_DEVID_CPU_FAN_CURVE;
		return true;
	}
	if (fan == kAsusFanGPU && (features & kAsusFeatGPUFanCurve)) {
		*dev = ASUS_WMI_DEVID_GPU_FAN_CURVE;
		return true;
	}
	if (fan == kAsusFanMid && (features & kAsusFeatMidFanCurve)) {
		*dev = ASUS_WMI_DEVID_MID_FAN_CURVE;
		return true;
	}
	return false;
}

/* DEVS(curve, temps 0-3, temps 4-7, percents 0-3, percents 4-7), one byte each */
IOReturn AsusWMIControl::writeCurveLocked(UInt32 fan, const Curve &c)
{
	UInt32 dev;
	if (!curveDev(fan, &dev))
		return kIOReturnUnsupported;
	UInt32 a[6] = { dev, 0, 0, 0, 0, 0 };
	for (int i = 0; i < ASUS_FAN_CURVE_POINTS / 2; i++) {
		a[1] |= (UInt32)c.temps[i] << (i * 8);
		a[2] |= (UInt32)c.temps[i + 4] << (i * 8);
		a[3] |= (UInt32)c.percents[i] << (i * 8);
		a[4] |= (UInt32)c.percents[i + 4] << (i * 8);
	}
	OSObject *result = nullptr;
	IOReturn rc = callArgs(ASUS_WMI_METHODID_DEVS, a, &result);
	UInt32 v = 0;
	if (OSNumber *n = OSDynamicCast(OSNumber, result))
		v = n->unsigned32BitValue();
	if (result)
		result->release();
	if (rc != kIOReturnSuccess || v == ASUS_WMI_UNSUPPORTED_METHOD)
		return kIOReturnIOError;
	return kIOReturnSuccess;
}

void AsusWMIControl::applyCurvesLocked(UInt32 policy)
{
	if (policy > ASUS_POLICY_SILENT)
		return;
	for (UInt32 fan = 0; fan < 3; fan++) {
		const Curve &c = curves[fan][policy];
		if (c.stored && c.enabled && writeCurveLocked(fan, c) != kIOReturnSuccess)
			LOG("could not apply fan curve %u", fan);
	}
}

IOReturn AsusWMIControl::getFanCurve(AsusFanCurve *out)
{
	UInt32 fan = out->fan, policy = out->policy, dev;
	if (policy > ASUS_POLICY_SILENT)
		return kIOReturnBadArgument;
	IOLockLock(lock);
	IOReturn rc = kIOReturnSuccess;
	if (!curveDev(fan, &dev)) {
		rc = kIOReturnUnsupported;
	} else if (curves[fan][policy].stored && curves[fan][policy].enabled) {
		const Curve &c = curves[fan][policy];
		memcpy(out->temps, c.temps, sizeof(out->temps));
		memcpy(out->percents, c.percents, sizeof(out->percents));
		out->enabled = c.enabled;
		out->isDefault = 0;
	} else {
		/* The firmware's curve for that mode; the CURVE IDs have Turbo and Silent swapped */
		UInt32 mode = policy == ASUS_POLICY_TURBO ? 2 : policy == ASUS_POLICY_SILENT ? 1 : 0;
		UInt8 buf[32];
		if (callBuf(dstsId, dev, mode, buf, sizeof(buf)) >= 16) {
			memcpy(out->temps, buf, ASUS_FAN_CURVE_POINTS);
			memcpy(out->percents, buf + ASUS_FAN_CURVE_POINTS, ASUS_FAN_CURVE_POINTS);
			out->enabled = 0;
			out->isDefault = 1;
		} else {
			rc = kIOReturnIOError;
		}
	}
	IOLockUnlock(lock);
	return rc;
}

/*
 * Stores the curve for its mode. In the current mode it takes effect at once:
 * enabled writes it, disabled sets the mode again, which puts the fans back on
 * the firmware's curve (Linux fan_curve_enable_store does the same).
 */
IOReturn AsusWMIControl::setFanCurve(const AsusFanCurve *in)
{
	UInt32 dev;
	if (in->policy > ASUS_POLICY_SILENT)
		return kIOReturnBadArgument;
	/* Temperatures rising, 20-110 °C; fan speeds 0-100 % and never falling */
	for (int i = 0; i < ASUS_FAN_CURVE_POINTS; i++) {
		if (in->temps[i] < 20 || in->temps[i] > 110 || in->percents[i] > 100)
			return kIOReturnBadArgument;
		if (i && (in->temps[i] <= in->temps[i - 1] || in->percents[i] < in->percents[i - 1]))
			return kIOReturnBadArgument;
	}
	IOLockLock(lock);
	IOReturn rc = kIOReturnSuccess;
	if (!curveDev(in->fan, &dev)) {
		rc = kIOReturnUnsupported;
	} else {
		Curve &c = curves[in->fan][in->policy];
		c.stored = true;
		c.enabled = in->enabled != 0;
		memcpy(c.temps, in->temps, sizeof(c.temps));
		memcpy(c.percents, in->percents, sizeof(c.percents));
		if (thermalPolicy == in->policy)
			rc = c.enabled ? writeCurveLocked(in->fan, c) : setPolicyLocked(in->policy);
	}
	IOLockUnlock(lock);
	if (rc == kIOReturnSuccess)
		LOG("fan curve %u for mode %u %s", in->fan, in->policy, in->enabled ? "set" : "off");
	return rc;
}
