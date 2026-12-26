#!/bin/sh
# Recompile the Mac app for the browser. Nothing under Sources/ or Shaders/ is changed or rewritten.
#
#   Shaders/*.metal ─ Apple's metal ─▶ AIR ─ LLVM ─▶ one module per shader ─ metal2vulkan ─▶ SPIR-V ─ Naga ─▶ WGSL
#   Sources/*.swift ─ Swift's own WebAssembly SDK, against a small Metal made of WebGPU (Shims/) ─▶ pelagia.wasm
#
# You need: Xcode with its Metal toolchain, python3 with llvmlite 0.50, spirv-tools, binaryen, cargo,
# a Swift 6.4 toolchain and the matching Swift SDK for WebAssembly from swift.org.
#   SWIFT=/path/to/toolchain/usr SDK=/path/to/wasm32-unknown-wasip1 web/build.sh
set -e
cd "$(dirname "$0")/.."; B=${BUILD:-build/web}; mkdir -p $B/ir $B/spv $B/wgsl; export BUILD=$B
if [ ! -x $B/bin/naga ]; then   # Naga, taught to write to array textures and to pass a point's size along
  curl -sL https://static.crates.io/crates/naga/naga-31.0.1.crate | tar xzf - -C $B
  curl -sL https://static.crates.io/crates/naga-cli/naga-cli-31.0.1.crate | tar xzf - -C $B
  (cd $B/naga-31.0.1 && patch -p1) < web/tools/patches/naga-31.0.1.patch
  sed -i.bak 's|^\[dependencies.naga\]|[dependencies.naga]\npath = "../naga-31.0.1"|' $B/naga-cli-31.0.1/Cargo.toml
  cargo install --path $B/naga-cli-31.0.1 --root $B; cargo install metal2vulkan --version 0.1.0 --root $B
fi
cat Shaders/*.metal > $B/pelagia.metal
xcrun metal -std=metal3.1 -O2 -ffast-math -c $B/pelagia.metal -o $B/pelagia.air
python3 web/tools/split-air.py $B/pelagia.air $B/ir
for f in $B/ir/*.ll; do n=$(basename $f .ll); stage=${n##*.}; n=${n%.*}
  $B/bin/metal2vulkan $f $B/spv/$n.spv --stage $stage --emit-meta $B/spv/$n.json
  spirv-opt -O $B/spv/$n.spv -o $B/spv/$n.o.spv; $B/bin/naga --keep-coordinate-space $B/spv/$n.o.spv $B/wgsl/$n.wgsl
done
python3 web/tools/wgsl.py $B/wgsl $B/spv $B/ir web/public/shaders.json
sh web/tools/swift.sh $SWIFT $SDK $B/pelagia.wasm
wasm-opt -Oz --strip-debug --strip-producers --enable-bulk-memory --enable-sign-ext --enable-mutable-globals --enable-nontrapping-float-to-int --enable-multivalue --enable-reference-types --enable-simd $B/pelagia.wasm -o web/public/pelagia.wasm
cp Resources/spots.json web/public/
echo "Ready. Serve it with: cd web && npx wrangler dev"
