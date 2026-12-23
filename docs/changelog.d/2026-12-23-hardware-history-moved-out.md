- **Dated history left `roadmap.md` and `hardware.md`.** Both had collected
  stories this file already tells, and now say only what is true. The readings
  below were in none of the other records, so they are kept here, each as it was
  read on the date given:
  - **`gandalf`:** eBay item 800466163205, bought 2026-10-05 as "Lenovo
    ThinkCentre M80q Micro i7-10700T 2GHz 8GB 256GB SSD". On 2026-11-07 it had
    BIOS `M2WKT5AA` and a mixed 32 GB pair, one Samsung `M471A2K43CB1-CTD` and
    one Crucial `CT16G4SFD8266`, both DDR4-2666.
  - **`morpheus`:** `pciconf` showed the I226 on a PCIe root port on 2026-09-09.
    Four documents had recorded it as a USB NIC.
  - **`trinity`:** proved on 2026-09-26 from the Windows setup shell, inside the
    seller-return window that ended 2026-10-08. It read `34122940416` bytes of
    memory, the SSD `Healthy` at 0 % wear and 43 °C, and the I226 card as
    `PCI\VEN_8086&DEV_125C`. Ubuntu later read the card as `8086:125c`, rev 04.
    HP's storage and memory quick tests passed. The carrier's notice put the
    delivery at 15:05 on 2026-09-14.
  - **`smaug`'s Intel AMT**, closed 2026-09-16: ME `v11.6.12.1204`, MEBx
    `v11.0.0.0012`. It accepted the factory password. `Manageability Feature
    Selection` read `Enabled`, `Password Policy` read `Anytime`, and the network
    name and domain were blank. The order was a new ME password, `Unconfigure
    Network Access` → `Full Unprovision`, then `Manageability Feature Selection`
    → `Disabled`. The `<CTRL-P>` prompt is gone from the boot.
  - **`smaug`'s MegaRAID card**, in use 2026-09-18 to 2026-09-29: a SAS3008,
    driver `megaraid_sas` 07.727.03.00-rc1, `iMR(0MB)`. Its setup page read PCI
    ID `1000:005F:1000:9340`, package 24.16.0-0104, firmware 4.660.01-8219 and
    NVDATA 3.1605.01-0008. The firmware version is not in sysfs:
    `/sys/class/scsi_host/host0/fw_ver` does not exist. The BIOS read
    `Aux Fan: Operating` after the boot disk took the optical bay.
  - **The Exos pair**, read 2026-09-18: 0 hours on SMART and FARM. `ZVTBSDL3`
    carried a Windows quick format, 718,258 LBAs written. Its wipe on 2026-09-22
    stopped at 93 GiB, then zeroed the first and last 1 GiB, so the blocks
    between were not overwritten.
  - **The replacement Exos `ZVTLQEZ7`**, read 2026-09-29: $499.99 and $51.50 tax.
    FARM read 18,204 spare sectors, rails at 12.146 V and 4.949 V, and an
    assembly date of `6201`. Its extended self-test completed at 28 hours.
  - **`smaug`'s S3520:** the BIOS names it `SATA Drive 5 Hard Disk INTEL
    SSDSC2BB240G7`. Unsafe shutdowns read 509 at 13,182 hours, 519 at 13,301,
    and 522 then 523 at 13,508. The extended self-test completed at 13,183, and
    `Power_Loss_Cap_Test` passed.
  - **The SM863a pair:** the iLO sized each at `915715` MB before the array.
  - **The CRS326** arrived with factory RouterOS 6.44.6, running 6.48.6. After
    its update on 2026-11-25 it reports `RouterOS CRS326-24G-2S+ 7.24.7
    (long-term)`.
  - **`oracle`'s old cell**, read from `/sys/class/power_supply/BAT0`: `DELL
    VN3N047`, `SMP-Sanyo2`, serial `1650`, 2.021 Ah of 2.8 Ah.
  - **The WD Elements** reads as `WDC WD50NDZW-11BCSS0`, 4.5 TiB, one exFAT
    partition labelled `HOUSEHOLD`.
  - **Corrected on the way:** `hardware.md` still said in places that `smaug`
    had 8 GB and that its memory was in transit. It has had 32 GB since
    2026-09-29.
