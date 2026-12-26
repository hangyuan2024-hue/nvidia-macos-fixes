#!/bin/bash
# builds DiskWake.kext here on Linux: clang for the code, Apple's linker for the bundle
set -e; cd "$(dirname "$0")"; :
SDK=${MACKERNELSDK:?the headers from github.com/acidanthera/MacKernelSDK}; LD=${LD64:-ld}
F="-target x86_64-apple-macos13.0 -mkernel -nostdinc -fno-builtin -fno-common -fno-stack-protector -fno-asynchronous-unwind-tables -DKERNEL -DKERNEL_PRIVATE -DDRIVER_PRIVATE -DAPPLE -DNeXT -isystem $SDK/Headers -msoft-float -mno-sse -mno-mmx -O2 -Wall -Wextra -Wno-unused-parameter -Wno-missing-field-initializers"
clang++-18 $F -std=c++17 -fapple-kext -fno-rtti -fno-exceptions -fno-threadsafe-statics -c diskwake.cpp -o diskwake.o
$LD -arch x86_64 -kext -macos_version_min 13.0 -export_dynamic diskwake.o -o DiskWake 2>ld.log || { cat ld.log; exit 1; }
cat ld.log
clang++-18 $F -DUPPER=0 -std=c++17 -fapple-kext -fno-rtti -fno-exceptions -fno-threadsafe-statics -c diskwake.cpp -o low.o
$LD -arch x86_64 -kext -macos_version_min 13.0 -export_dynamic low.o -o DiskWake.low 2>>ld.log || { cat ld.log; exit 1; }
clang++-18 $F -DUPPER=0 -DSTRANGE -Wno-unreachable-code -std=c++17 -fapple-kext -fno-rtti -fno-exceptions -fno-threadsafe-statics -c diskwake.cpp -o strange.o
$LD -arch x86_64 -kext -macos_version_min 13.0 -export_dynamic strange.o -o DiskWake.strange 2>>ld.log || { cat ld.log; exit 1; }
