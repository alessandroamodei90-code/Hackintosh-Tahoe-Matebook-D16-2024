/*
 * SSDT-GXFP: metodi sotto \_SB.SPBA (lettore di impronte Goodix GXFP5130) per GXFP5130.kext.
 * macOS lascia valutare a un kext solo i metodi del suo dispositivo: questi avvolgono
 * \_SB.SGOV/GGIV/GGOV del BIOS e sono legati ai soli tre pin del lettore (dal _CRS di SPBA).
 *   GFIR()   livello del GPIO di interrupt   (pad 0x0902000B)
 *   GFWD(v)  imposta write-done               (pad 0x090C0010)
 *   GFRD(v)  imposta read-done                (pad 0x090C000D)
 *   GFWO()   legge l'uscita write-done
 *   GFRO()   legge l'uscita read-done
 * Non cambia niente da solo: i metodi agiscono solo se qualcuno li chiama.
 */
DefinitionBlock ("", "SSDT", 2, "HACK", "GXFPGPIO", 0x00001000)
{
    External (_SB_.SPBA, DeviceObj)
    External (_SB_.SGOV, MethodObj)    // 2 argomenti
    External (_SB_.GGIV, MethodObj)    // 1 argomento
    External (_SB_.GGOV, MethodObj)    // 1 argomento

    Scope (_SB.SPBA)
    {
        Method (GFIR, 0, Serialized)
        {
            Return (\_SB.GGIV (0x0902000B))
        }

        Method (GFWD, 1, Serialized)
        {
            \_SB.SGOV (0x090C0010, (Arg0 & One))
            Return (Zero)
        }

        Method (GFRD, 1, Serialized)
        {
            \_SB.SGOV (0x090C000D, (Arg0 & One))
            Return (Zero)
        }

        Method (GFWO, 0, Serialized)
        {
            Return (\_SB.GGOV (0x090C0010))
        }

        Method (GFRO, 0, Serialized)
        {
            Return (\_SB.GGOV (0x090C000D))
        }
    }
}
