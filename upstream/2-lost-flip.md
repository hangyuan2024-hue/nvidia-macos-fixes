# NVRMFB: present again after a lost flip completion

**What was wrong**

One flip whose completion never arrives faults the head until reboot. `submitConfig()` then refuses every later commit and the desktop falls back to copying. Cursor-only commits are refused too, so the hardware pointer freezes.

**What this changes**

After the 100 ms limit the next present goes on with a fresh completion slot. 12 lost completions with no completed flip between them still fault the head. A flip whose caller waits for the latch, and a grouped (surround) flip, still fault at once. A cursor-only commit no longer depends on the fault.

**How I tested it** (card, macOS version, what you ran or did)

`test_flip_latch_counters.py` covers the new cases, with a negative control for the old behaviour. The other display tests give the same results as on main, and `nvrm-fb.cpp` compiles without warnings.

The same logic has been patched into the GeekAudio 3.4.1 r13 binary on my RTX 3060 Laptop, macOS 15.8.1, since 24 December. No completion has been lost there since the Sequoia fix, so the recovery itself has only run in the tests. This source version has not been booted.

- [ ] I reviewed and understand this change and description, and I can explain them.
