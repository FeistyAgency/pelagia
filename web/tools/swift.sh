#!/bin/sh
# Compile the Mac app's own Swift to WebAssembly against the shims in ../Shims.
# usage: swift.sh <swift toolchain usr> <wasm sdk wasm32-unknown-wasip1 dir> <out.wasm>      run from the repo root
set -e
SWIFT=$1; SDK=$2; OUT=$3; HERE=web; B=${BUILD:-build/web}; mkdir -p $B
RES=$SDK/swift.xctoolchain/usr/lib/swift_static
C="$SWIFT/bin/swiftc -target wasm32-unknown-wasip1 -sdk $SDK/WASI.sdk -resource-dir $RES -static-stdlib -Osize -wmo -swift-version 5 -suppress-warnings -I $B -I $HERE/Shims/CWeb -Xcc -fmodule-map-file=$HERE/Shims/CWeb/module.modulemap"
$SWIFT/bin/clang --target=wasm32-unknown-wasip1 --sysroot=$SDK/WASI.sdk -Oz -c $HERE/Shims/CWeb/cweb.c -o $B/cweb.o
for m in simd Metal QuartzCore Foundation; do
  $C -parse-as-library -module-name $m -emit-module -emit-module-path $B/$m.swiftmodule -emit-object -o $B/$m.o $HERE/Shims/$m/$m.swift
done
$C -parse-as-library -module-name Pelagia -emit-object -o $B/app.o Sources/Astro.swift Sources/Weather.swift Sources/World.swift Sources/Renderer.swift Sources/Live.swift Sources/Report.swift $HERE/Host/Site.swift
E=""; for f in start warm frame sun time report alloc done loaded; do E="$E -Xlinker --export=site_$f"; done
$C $B/app.o $B/simd.o $B/Metal.o $B/QuartzCore.o $B/Foundation.o $B/cweb.o -Xclang-linker -resource-dir -Xclang-linker $RES/clang -Xclang-linker -mexec-model=reactor $E -Xlinker --gc-sections -Xlinker -s -Xlinker -z -Xlinker stack-size=1048576 -o $OUT
ls -la $OUT
