# NVMTL: resolve @executable_path and @loader_path metallib imports

**What was wrong**

CapCut's `libVEMtl.metallib` imports `@executable_path/libVEMtlCore_clamp_dy.metallib`. The driver looked for a file with that literal name, did not find it, and refused 164 of the 201 functions. Functions specialised with constants failed even earlier: they were translated before the library could be linked.

**What this changes**

Import names that start with `@executable_path/` or `@loader_path/` are resolved the way [`MTLLibrary.installName`](https://developer.apple.com/documentation/metal/mtllibrary/installname) documents. If the file is not there, the folder of the importing library is tried, which is where CapCut keeps it. A specialised function that calls a dynamic library is deferred to pipeline creation, like one with visible-function references.

**How I tested it** (card, macOS version, what you ran or did)

RTX 3060 Laptop, macOS 15.8.1, CapCut's library (`VideoFusion-macOS.app`), with the same change patched into the GeekAudio 3.4.1 r13 binary: 37 of 201 functions usable before, all 201 after. 135 render and 12 compute pipelines were built and none failed; two scaling effects were compared with the expected picture.

`test_dylib_imports.py` covers the path rules. This source version has not been built on a Mac yet.

- [ ] I reviewed and understand this change and description, and I can explain them.
