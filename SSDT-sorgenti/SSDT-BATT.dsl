DefinitionBlock ("", "SSDT", 2, "ZPSS", "BATT", 0x00001000)
{
    External (_SB_.PC00.LPCB.HWEC, DeviceObj)
    External (_SB_.PC00.LPCB.HWEC.BAT0, DeviceObj)
    External (_SB_.PC00.LPCB.HWEC.BAT0.DVOT, IntObj)
    External (_SB_.PC00.LPCB.HWEC.BAT0.XBIX, MethodObj)
    External (_SB_.PC00.LPCB.HWEC.BAT0.XBST, MethodObj)
    External (_SB_.PC00.LPCB.HWEC.XCBM, MethodObj)
    External (_SB_.PC00.LPCB.HWEC.ECRD, MethodObj)
    External (_SB_.PC00.LPCB.HWEC.ECAV, IntObj)
    External (_SB_.PC00.LPCB.HWEC.EB0S, FieldUnitObj)
    External (_SB_.PC00.LPCB.HWEC.EPWS, FieldUnitObj)
    External (NTOC, MethodObj)

    Scope (\_SB.PC00.LPCB.HWEC)
    {
        OperationRegion (BRAM, EmbeddedControl, Zero, 0x0100)
        Field (BRAM, ByteAcc, Lock, Preserve)
        {
                MF00, 8,
                MF01, 8,
                MF02, 8,
                MF03, 8,
                MF04, 8,
                MF05, 8,
                MF06, 8,
                MF07, 8,
                MF08, 8,
                MF09, 8,
                MF0A, 8,
                MF0B, 8,
                MF0C, 8,
                MF0D, 8,
                MF0E, 8,
                MF0F, 8,
                DF00, 8,
                DF01, 8,
                DF02, 8,
                DF03, 8,
                DF04, 8,
                DF05, 8,
                DF06, 8,
                DF07, 8,
                DF08, 8,
                DF09, 8,
                DF0A, 8,
                DF0B, 8,
                DF0C, 8,
                DF0D, 8,
                DF0E, 8,
                DF0F, 8,
                Offset (0x92),
                VLL , 8,
                VLH , 8,
                RCL , 8,
                RCH , 8,
                FCL , 8,
                FCH , 8,
                STL , 8,
                STH , 8,
                CCL , 8,
                CCH , 8,
                Offset (0xA2),
                DCL , 8,
                DCH , 8,
                DVL , 8,
                DVH , 8,
                SNL , 8,
                SNH , 8,
                Offset (0xAA),
                CTL , 8,
                CTH , 8
        }

        Method (W16, 2, NotSerialized)
        {
            Return ((ECRD (Arg0) | (ECRD (Arg1) << 0x08)))
        }

        Method (ECBM, 1, Serialized)
        {
            If (!_OSI ("Darwin"))
            {
                Return (XCBM (Arg0))
            }

            If ((Arg0 == 0x02))
            {
                Name (SNB, Buffer (0x40) {})
                Local0 = W16 (RefOf (SNL), RefOf (SNH))
                SNB [0x03] = NTOC (Local0)
                SNB [0x02] = NTOC ((Local0 >> 0x04))
                SNB [One] = NTOC ((Local0 >> 0x08))
                SNB [Zero] = NTOC ((Local0 >> 0x0C))
                Return (SNB)
            }

            Name (B, Buffer (0x11) {})
            If ((Arg0 == Zero))
            {
                    B[0x00] = ECRD (RefOf (DF01))
                    B[0x01] = ECRD (RefOf (DF02))
                    B[0x02] = ECRD (RefOf (DF03))
                    B[0x03] = ECRD (RefOf (DF04))
                    B[0x04] = ECRD (RefOf (DF05))
                    B[0x05] = ECRD (RefOf (DF06))
                    B[0x06] = ECRD (RefOf (DF07))
                    B[0x07] = ECRD (RefOf (DF08))
                    B[0x08] = ECRD (RefOf (DF09))
                    B[0x09] = ECRD (RefOf (DF0A))
                    B[0x0A] = ECRD (RefOf (DF0B))
                    B[0x0B] = ECRD (RefOf (DF0C))
                    B[0x0C] = ECRD (RefOf (DF0D))
                    B[0x0D] = ECRD (RefOf (DF0E))
                    B[0x0E] = ECRD (RefOf (DF0F))
            }
            Else
            {
                    B[0x00] = ECRD (RefOf (MF01))
                    B[0x01] = ECRD (RefOf (MF02))
                    B[0x02] = ECRD (RefOf (MF03))
                    B[0x03] = ECRD (RefOf (MF04))
                    B[0x04] = ECRD (RefOf (MF05))
                    B[0x05] = ECRD (RefOf (MF06))
                    B[0x06] = ECRD (RefOf (MF07))
                    B[0x07] = ECRD (RefOf (MF08))
                    B[0x08] = ECRD (RefOf (MF09))
                    B[0x09] = ECRD (RefOf (MF0A))
                    B[0x0A] = ECRD (RefOf (MF0B))
                    B[0x0B] = ECRD (RefOf (MF0C))
                    B[0x0C] = ECRD (RefOf (MF0D))
                    B[0x0D] = ECRD (RefOf (MF0E))
                    B[0x0E] = ECRD (RefOf (MF0F))
            }

            Return (B)
        }
    }

    Scope (\_SB.PC00.LPCB.HWEC.BAT0)
    {
        Method (MCTW, 1, Serialized)
        {
            Local0 = (Arg0 * W16 (RefOf (DVL), RefOf (DVH)))
            Return ((Local0 / 0x03E8))
        }

        Method (_BIX, 0, Serialized)
        {
            If (!_OSI ("Darwin"))
            {
                Return (XBIX ())
            }

            Name (BPK1, Package (0x15)
            {
                One, Zero, 0xFFFFFFFF, 0xFFFFFFFF, One, 0xFFFFFFFF, Zero, Zero,
                0x64, 0x00017318, Zero, Zero, Zero, Zero, 0x0100, 0x40,
                "BASE-BAT", "123456789", "LION", "Simplo", Zero
            })
            If ((ECAV && (W16 (RefOf (DVL), RefOf (DVH)) && (W16 (RefOf (DCL), RefOf (DCH)) && W16 (RefOf (FCL), RefOf (FCH))))))
            {
                DVOT = W16 (RefOf (DVL), RefOf (DVH))
                BPK1 [0x02] = MCTW (W16 (RefOf (DCL), RefOf (DCH)))
                BPK1 [0x03] = MCTW (W16 (RefOf (FCL), RefOf (FCH)))
                BPK1 [0x05] = DVOT
                BPK1 [0x06] = ((DerefOf (BPK1 [0x03]) * 0x0A) / 0x64)
                BPK1 [0x07] = ((DerefOf (BPK1 [0x03]) * 0x02) / 0x64)
                BPK1 [0x08] = W16 (RefOf (CTL), RefOf (CTH))
                BPK1 [0x0B] = 0x0320
                BPK1 [0x0A] = 0x251C
                BPK1 [0x10] = ToString (ECBM (Zero), Ones)
                BPK1 [0x11] = ToString (ECBM (0x02), Ones)
                BPK1 [0x13] = ToString (ECBM (One), Ones)
            }

            Return (BPK1)
        }

        Method (_BST, 0, Serialized)
        {
            If (!_OSI ("Darwin"))
            {
                Return (XBST ())
            }

            Name (PKG1, Package (0x04) { 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF })
            If (ECAV)
            {
                Local0 = W16 (RefOf (STL), RefOf (STH))
                Local1 = W16 (RefOf (CCL), RefOf (CCH))
                Local2 = W16 (RefOf (RCL), RefOf (RCH))
                Local3 = W16 (RefOf (VLL), RefOf (VLH))
                Local4 = ECRD (RefOf (EB0S))
                Local5 = Zero
                If ((ECRD (RefOf (EPWS)) & One))
                {
                    If (((Local4 & 0x02) && ((0x40 & Local0) == Zero)))
                    {
                        Local5 |= 0x02
                    }
                    ElseIf (((0x40 & Local0) && (0x8000 & Local1)))
                    {
                        Local5 |= One
                    }
                }
                Else
                {
                    Local5 |= One
                }

                If ((0x0300 & Local0))
                {
                    Local5 |= 0x04
                }

                If ((Local1 >= 0x8000))
                {
                    Local1 = (0xFFFF - Local1)
                    Local1 += One
                }

                PKG1 [Zero] = Local5
                PKG1 [One] = MCTW (Local1)
                PKG1 [0x02] = MCTW (Local2)
                PKG1 [0x03] = Local3
            }

            Return (PKG1)
        }
    }
}
