# NVRMFB: compose HiDPI desktops into the raster on Sequoia

**What was wrong**

Only Darwin 25 let CoreDisplay compose a HiDPI desktop into the raster. On Sequoia a desktop larger than the raster was left to the head's scaler. On my 2560x1600 165 Hz laptop panel with a 3840x2400 desktop the first flip never completed:

```
NVRM-fb: presentation blocked: prior completion unavailable on head 0 (1752033 us since its submit; latch waits 0 timeouts 0 late 0 max 0 us)
NVAccel: iop: async flip REFUSED (0xe00002ca, flipResult -1) head 0 -- that frame is not on the panel
```

After that every present was refused and copied (0 flips, 344 refused in 15 s), and a second pointer stayed on the screen.

**What this changes**

Darwin 24 takes the same path as Darwin 25. `nvrmrotation=0` still gives the old one. Rotation becomes selectable on Sequoia with it; I have not tried rotating.

`enablement_test.py` did not compile against the current `requestProbe()`, so it gets the two members and the return code it was missing.

**How I tested it** (card, macOS version, what you ran or did)

RTX 3060 Laptop (10de:2560), macOS 15.8.1, internal eDP panel, one display. The same one-line change has been patched into the GeekAudio 3.4.1 r13 binary there since 24 December and is in daily use: surfaces are 2560x1600, 13,514 flips in one boot, none late or refused, one pointer.

This source version compiles without warnings, and `transform_test` and `enablement_test.py` pass. It has not been booted.

- [ ] I reviewed and understand this change and description, and I can explain them.
