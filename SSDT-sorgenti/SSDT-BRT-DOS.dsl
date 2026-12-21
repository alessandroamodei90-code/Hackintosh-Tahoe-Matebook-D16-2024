// Tells the firmware that the OS handles brightness (ACPI _DOS, bit 2) and that the panel is internal.
// _Q0A/_Q0B then notify the panel (0x87/0x86), where BrightnessKeys listens.
// Replaces SSDT-BRT-EC and its two _Q0A/_Q0B renames. macOS only.
DefinitionBlock ("", "SSDT", 2, "HACK", "BRTDOS", 0x00000000)
{
    External (_SB_.PC00.GFX0._DOS, MethodObj)    // 1 argument
    External (DIDX, FieldUnitObj)

    Scope (\_SB)
    {
        Device (BRTD)
        {
            Name (_HID, "BRTD0000")
            Method (_STA, 0, NotSerialized)
            {
                If (_OSI ("Darwin")) { Return (0x0F) }
                Return (Zero)
            }
            Method (_INI, 0, NotSerialized)
            {
                If (_OSI ("Darwin"))
                {
                    If (CondRefOf (\_SB.PC00.GFX0._DOS)) { \_SB.PC00.GFX0._DOS (0x04) }
                    // Internal panel id. The Windows GPU driver fills it; BRTN needs it to notify DD1F.
                    If (CondRefOf (\DIDX))
                    {
                        If ((\DIDX == Zero)) { \DIDX = 0x0400 }
                    }
                }
            }
        }
    }
}
