#!/bin/bash
# builds CoreSpeed.kext here on Linux: clang for the code, Apple's linker for the bundle
set -e; cd "$(dirname "$0")"; :
SDK=${MACKERNELSDK:?the headers from github.com/acidanthera/MacKernelSDK}; LD=${LD64:-ld}
F="-target x86_64-apple-macos13.0 -mkernel -nostdinc -fno-builtin -fno-common -fno-stack-protector -fno-asynchronous-unwind-tables -DKERNEL -DKERNEL_PRIVATE -DDRIVER_PRIVATE -DAPPLE -DNeXT -isystem $SDK/Headers -msoft-float -mno-sse -mno-mmx -O2 -Wall -Wextra -Wno-unused-parameter -Wno-missing-field-initializers"
clang-18 $F -c corespeed.c -o corespeed.o
$LD -arch x86_64 -kext -macos_version_min 13.0 -export_dynamic corespeed.o -o CoreSpeed 2>ld.log || { cat ld.log; exit 1; }
cat ld.log
