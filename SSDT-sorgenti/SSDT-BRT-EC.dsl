// Brightness keys: the EC queries _Q0A (down) and _Q0B (up) go straight to VoodooPS2 as key presses.
// Needs the two ACPI renames _Q0A -> XQ0A and _Q0B -> XQ0B; outside macOS the original BIOS methods run.
// Back in use since 28 December 2026, instead of SSDT-BRT-DOS and BrightnessKeys.kext.
DefinitionBlock ("", "SSDT", 2, "HACK", "BRTNKEYS", 0x00000000)
{
    External (_SB_.PC00.LPCB.HWEC, DeviceObj)
    External (_SB_.PC00.LPCB.PS2K, DeviceObj)
    External (_SB_.PC00.LPCB.HWEC.XQ0A, MethodObj)    // 0 arguments
    External (_SB_.PC00.LPCB.HWEC.XQ0B, MethodObj)    // 0 arguments

    Scope (\_SB.PC00.LPCB.HWEC)
    {
        Method (_Q0A, 0, NotSerialized)
        {
            If (_OSI ("Darwin")) { Notify (\_SB.PC00.LPCB.PS2K, 0x0405) }
            Else { XQ0A () }
        }
        Method (_Q0B, 0, NotSerialized)
        {
            If (_OSI ("Darwin")) { Notify (\_SB.PC00.LPCB.PS2K, 0x0406) }
            Else { XQ0B () }
        }
    }
}
