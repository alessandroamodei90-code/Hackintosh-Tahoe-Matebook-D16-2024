# SMCBatteryManager 1.3.8: momentary 1% battery reading

**Symptom.** When the battery starts discharging or becomes full, macOS may show 1% for about ten seconds, then the right
value again. Seen once here, on 22 December 2026, while changing the charge limit.

**Cause.** In those two moments `ACPIBattery::updateStaticStatus` replaces the whole battery state with a new one that holds only
the static data. The remaining capacity stays 0 until `_BST` is read a few milliseconds later. If macOS asks in between, it
gets 0.

**Fix.** The kext in `EFI/` is the official [VirtualSMC 1.3.8](https://github.com/acidanthera/VirtualSMC/releases/tag/1.3.8)
RELEASE build with one byte changed by `patch.py`, so the state of a connected battery is no longer replaced. To repeat it:

```
python3 patch.py SMCBatteryManager SMCBatteryManager.patched
```

**Side effect.** Full charge capacity and cycle count are read only at boot, or when the battery is reconnected. Percentage,
charging state, current and voltage keep updating as before.

**What was checked.** A simulation of the original source gives wrong values in 4 of 7 transitions; with the equivalent change, none. On
the laptop: charger unplugged and plugged back in, and a charge up to 100%, with no zero readings in the log. The
problem is rare, so this is not final proof.

The patch works only on that exact file: a newer VirtualSMC needs the check done again. SMCBatteryManager is by usrsse2 and
Acidanthera, under the BSD 3-Clause license. This change is not part of the official project.
