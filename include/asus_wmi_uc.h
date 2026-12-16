/* SPDX-License-Identifier: GPL-2.0 */
/*
 * Interface between MHelper.kext (class AsusWMIControl, user client
 * AsusWMIUserClient) and its clients (tools/mhelper.c, MHelper.app).
 * Plain C, shared by kernel and user space.
 */
#ifndef ASUS_WMI_UC_H
#define ASUS_WMI_UC_H

#include <stdint.h>

#define ASUS_WMI_SERVICE_CLASS "AsusWMIControl"

enum {
	kAsusSelGetInfo = 0,        /* out: struct AsusWMIInfo */
	kAsusSelSetKbdBrightness,   /* in: level 0-3 */
	kAsusSelSetRGB,             /* in: mode, r, g, b, speed 0-2, save 0/1 */
	kAsusSelSetRGBState,        /* in: boot, awake, sleep, keyboard, save */
	kAsusSelSetThermalPolicy,   /* in: ASUS_POLICY_* */
	kAsusSelSetChargeLimit,     /* in: percent 20-100 */
	kAsusSelSetPanelOD,         /* in: 0/1 */
	kAsusSelSetDGPUDisabled,    /* in: 0/1 (Eco) */
	kAsusSelGetFanCurve,        /* in: fan, policy; out: struct AsusFanCurve */
	kAsusSelSetFanCurve,        /* in: struct AsusFanCurve */
	kAsusSelSetFnLock,          /* in: 0/1 */
	kAsusSelSetBootSound,       /* in: 0/1 */
	kAsusSelSetOptimalBrightness, /* in: 0/1 */
	kAsusSelCount
};

/* Feature bits in AsusWMIInfo.features: what DSTS reported present */
enum {
	kAsusFeatKbdBacklight = 1u << 0,
	kAsusFeatRGB          = 1u << 1,
	kAsusFeatRGBState     = 1u << 2,
	kAsusFeatThermal      = 1u << 3,
	kAsusFeatThermalVivo  = 1u << 4,
	kAsusFeatCPUFan       = 1u << 5,
	kAsusFeatGPUFan       = 1u << 6,
	kAsusFeatChargeLimit  = 1u << 7,
	kAsusFeatPanelOD      = 1u << 8,
	kAsusFeatDGPU         = 1u << 9,
	kAsusFeatGPUMux       = 1u << 10,
	kAsusFeatCPUFanCurve  = 1u << 11,
	kAsusFeatGPUFanCurve  = 1u << 12,
	kAsusFeatFnLock       = 1u << 13,
	kAsusFeatBootSound    = 1u << 14,
	kAsusFeatMidFan       = 1u << 15,
	kAsusFeatMidFanCurve  = 1u << 16,
	kAsusFeatOptimalBrightness = 1u << 17,
};

enum { kAsusFanCPU = 0, kAsusFanGPU = 1, kAsusFanMid = 2 };
#define ASUS_FAN_CURVE_POINTS 8

/*
 * A fan curve for one fan in one performance mode: fan speed (percent) at
 * eight rising temperatures (°C). Linux asus-wmi fan_curve_*: custom curves
 * are kept per mode by the kext and applied whenever that mode is set.
 */
struct AsusFanCurve {
	uint32_t fan;               /* kAsusFan* */
	uint32_t policy;            /* ASUS_POLICY_* the curve belongs to */
	uint32_t enabled;           /* 1 = custom curve in use for that mode */
	uint32_t isDefault;         /* out: 1 = firmware default (no custom curve in use) */
	uint8_t  temps[ASUS_FAN_CURVE_POINTS];
	uint8_t  percents[ASUS_FAN_CURVE_POINTS];
};

/* Policy values as the API sees them (TUF/ROG order); Vivo is mapped in the kext */
enum {
	ASUS_POLICY_BALANCED = 0,
	ASUS_POLICY_TURBO    = 1,
	ASUS_POLICY_SILENT   = 2,
};

#define ASUS_UNKNOWN 0xFFFFFFFFu   /* value not readable / not set yet */

struct AsusWMIInfo {
	uint32_t version;           /* 2 */
	uint32_t features;
	uint32_t kbdLevel;          /* 0-3, or ASUS_UNKNOWN */
	uint32_t thermalPolicy;     /* last set by us, or ASUS_UNKNOWN */
	uint32_t chargeLimit;       /* last set by us, or ASUS_UNKNOWN */
	uint32_t panelOD;           /* 0/1/ASUS_UNKNOWN */
	uint32_t dgpuDisabled;      /* 0/1/ASUS_UNKNOWN */
	uint32_t gpuMux;            /* 1 = hybrid, 0 = dGPU only, ASUS_UNKNOWN */
	uint32_t cpuFanRPM;         /* ASUS_UNKNOWN when unreadable */
	uint32_t gpuFanRPM;
	/* last RGB settings sent by us (rgbMode == ASUS_UNKNOWN: never set) */
	uint32_t rgbMode, rgbR, rgbG, rgbB, rgbSpeed;
	uint32_t lastEvent;         /* last ATKD notification (hotkeys), ASUS_UNKNOWN if none */
	uint32_t eventCount;        /* notifications since load */
	uint32_t fnLock;            /* last set by us or the Fn key, or ASUS_UNKNOWN */
	uint32_t bootSound;         /* 0/1/ASUS_UNKNOWN */
	uint32_t midFanRPM;
	uint32_t kbdLevelSet;       /* last set by us or the Fn keys, or ASUS_UNKNOWN */
	uint32_t optimalBrightness; /* 0/1/ASUS_UNKNOWN, last set by us or read back */
	uint32_t reserved[1];
};

#endif /* ASUS_WMI_UC_H */
