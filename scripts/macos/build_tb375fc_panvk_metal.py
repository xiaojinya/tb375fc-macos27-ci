#!/usr/bin/env python3
"""Build TB375FC arm64e Mesa PanVK v11 (libvulkan_panfrost.dylib) + In-Process
NativeAdrenoMetal.bundle (metal2vulkan 87a869f + PAC rewrite + 4 KiB codesign)
+ TrustCache v2 blob on macOS Apple Silicon CI."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shlex
import shutil
import struct
import subprocess
import sys


MESA_COMMIT = "85fda3b36405bcaea8bffc64aa4f2651dc90770d"
MESA_MIRROR = "https://chromium.googlesource.com/external/gitlab.freedesktop.org/mesa/mesa"
M2V_COMMIT = "87a869f7fc4b73265d4812c40d8cccb6a83c7b17"
M2V_REPO = "https://github.com/UniXNU/metal2vulkan.git"


def run(cmd, **kw):
    print("+", " ".join(str(c) for c in cmd), flush=True)
    subprocess.run([str(c) for c in cmd], check=True, **kw)


def read(cmd):
    return subprocess.check_output([str(c) for c in cmd], text=True).strip()


def build_meson_targets(build_dir, target_type, names, env):
    targets = json.loads(read(["meson", "introspect", "--targets", build_dir]))
    outputs = {}
    for name in names:
        matches = [target for target in targets if target["name"] == name and target["type"] == target_type]
        if len(matches) != 1 or len(matches[0]["filename"]) != 1:
            raise SystemExit(f"Expected one {target_type} output for {name} in Meson build {build_dir}")
        outputs[name] = build_dir / matches[0]["filename"][0]
    run(["ninja", "-C", build_dir, *(path.relative_to(build_dir) for path in outputs.values())], env=env)
    for path in outputs.values():
        if not path.is_file():
            raise SystemExit(f"Missing Meson build output: {path}")
    return outputs


def git_fetch_commit(url: str, commit: str, dst: Path):
    if dst.exists():
        shutil.rmtree(dst)
    dst.mkdir(parents=True)
    run(["git", "init"], cwd=dst)
    run(["git", "remote", "add", "origin", url], cwd=dst)
    run(["git", "fetch", "--depth=1", "origin", commit], cwd=dst)
    run(["git", "checkout", "--detach", "FETCH_HEAD"], cwd=dst)


def write_trustcache_v2(cdhashes_hex: list[str], out_path: Path):
    entries = sorted(bytes.fromhex(h) for h in cdhashes_hex)
    for e in entries:
        assert len(e) == 20
    uuid_seed = hashlib.sha256(b"tb375fc-panvk-metal-tc:" + b"".join(entries)).digest()[:16]
    header = struct.pack("<I16sI", 2, uuid_seed, len(entries))
    body = b"".join(e + struct.pack("<BBH", 2, 0, 0) for e in entries)
    out_path.write_bytes(header + body)
    print(f"Wrote TrustCache v2 ({len(entries)} entries, {out_path.stat().st_size} B) -> {out_path}")


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--framework", type=Path)
    ap.add_argument("--panvk-only", action="store_true", help="Build and export the standalone PanVK dylib")
    ap.add_argument("--mali-panvk", required=True, type=Path)
    ap.add_argument("--work", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    args = ap.parse_args()

    if not args.panvk_only and args.framework is None:
        ap.error("--framework is required for the full bundle build")
    mali = args.mali_panvk.resolve()
    work = args.work.resolve()
    out = args.out.resolve()
    if args.panvk_only and any((work / name).exists() for name in ("mesa-src", "build-host-clc", "build-panvk-arm64e")):
        ap.error("--panvk-only needs a fresh Mesa work directory")
    work.mkdir(parents=True, exist_ok=True)
    out.mkdir(parents=True, exist_ok=True)

    sdk = read(["xcrun", "--sdk", "macosx", "--show-sdk-path"])
    find = lambda tool: read(["xcrun", "--sdk", "macosx", "--find", tool])
    llvm_prefix = read(["brew", "--prefix", "llvm"])
    zstd_prefix = read(["brew", "--prefix", "zstd"])
    # Use the same shared LLVM and Clang as the host CLC build. The static
    # Clang list in Mesa 85fda3b omits LLVM 23's ABI dependencies.
    llvm_config = Path(llvm_prefix) / "bin/llvm-config"
    llvm_libs = shlex.split(read([llvm_config, "--link-shared", "--libs", "core"]))
    if not llvm_libs:
        raise SystemExit("llvm-config returned no shared LLVM libraries")
    host_lib_flags = [f"-L{llvm_prefix}/lib", f"-L{zstd_prefix}/lib"]
    probe = work / "host-link-check"
    run([
        find("clang++"), "-isysroot", sdk, *host_lib_flags, f"-I{llvm_prefix}/include",
        "-std=c++20", "-x", "c++", "-", "-x", "none", "-lclang-cpp", *llvm_libs,
        f"-Wl,-rpath,{llvm_prefix}/lib", "-lzstd", "-lz", "-lxml2", "-o", probe,
    ], input=(
        '#include <clang/Basic/Version.h>\n'
        '#include <llvm-c/Core.h>\n'
        'extern "C" unsigned ZSTD_versionNumber();\n'
        'int main() { return !LLVMGetGlobalContext() || clang::getClangFullVersion().empty()'
        ' || !ZSTD_versionNumber(); }\n'
    ), text=True)
    run([probe])

    # 1. Clone & patch Mesa @ 85fda3b for Darwin PanVK v11
    print("=== [1/4] Cloning & Patching Mesa PanVK v11 ===", flush=True)
    mesa_src = work / "mesa-src"
    git_fetch_commit(MESA_MIRROR, MESA_COMMIT, mesa_src)
    mesa_patch = work / "mesa-panvk-darwin.lf.patch"
    mesa_patch.write_bytes((mali / "userspace/panvk-darwin/mesa-panvk-darwin.patch").read_bytes().replace(b"\r\n", b"\n"))
    run(["git", "apply", str(mesa_patch)], cwd=mesa_src)
    shim_dir = mesa_src / "src/panfrost/vulkan/darwin_shim"
    shim_dir.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(mali / "userspace/panvk-darwin/panthor_darwin_shim.c", shim_dir / "panthor_darwin_shim.c")
    shutil.copyfile(mali / "userspace/panvk-darwin/xf86drm.h", shim_dir / "xf86drm.h")
    shutil.copyfile(mali / "drivers/gpu/Tb375fcMaliABI.h", shim_dir / "Tb375fcMaliABI.h")
    shutil.copyfile(mali / "userspace/panvk-darwin/v11.xml", mesa_src / "src/panfrost/genxml/v11.xml")

    # 2. Build host mesa_clc + vtn_bindgen2 + panfrost_compile, then cross-compile arm64e libvulkan_panfrost.dylib
    print("=== [2/4] Building Host Mesa Compilers & arm64e libvulkan_panfrost.dylib ===", flush=True)
    host_clc = work / "build-host-clc"
    libclc_prefix = read(["brew", "--prefix", "libclc"])
    spv_llvm_prefix = read(["brew", "--prefix", "spirv-llvm-translator"])
    spv_tools_prefix = read(["brew", "--prefix", "spirv-tools"])
    host_env = os.environ.copy()
    host_env["PATH"] = f"{llvm_prefix}/bin:" + host_env.get("PATH", "")
    host_env["CMAKE_PREFIX_PATH"] = ":".join([llvm_prefix, libclc_prefix, spv_llvm_prefix, spv_tools_prefix])
    host_env["PKG_CONFIG_PATH"] = ":".join([
        f"{libclc_prefix}/share/pkgconfig",
        f"{libclc_prefix}/lib/pkgconfig",
        f"{spv_llvm_prefix}/lib/pkgconfig",
        f"{spv_tools_prefix}/lib/pkgconfig",
        f"{llvm_prefix}/lib/pkgconfig",
        host_env.get("PKG_CONFIG_PATH", ""),
    ])
    host_env["LDFLAGS"] = " ".join(host_lib_flags)
    host_env["CPPFLAGS"] = f"-I{llvm_prefix}/include"
    # Mesa emits mesa_clc and vtn_bindgen2 with install-mesa-clc enabled.
    # Keep Panfrost enabled to enter its CLC subdirectory and use the Darwin shim.
    run([
        "meson", "setup", host_clc, mesa_src,
        "-Dgallium-drivers=", "-Dvulkan-drivers=panfrost",
        "-Dplatforms=macos", "-Dglx=disabled", "-Degl=disabled", "-Dgbm=disabled",
        "-Dopengl=false", "-Dgles1=disabled", "-Dgles2=disabled",
        "-Dmesa-clc=enabled", "-Dinstall-mesa-clc=true",
        "-Dprecomp-compiler=enabled", "-Dinstall-precomp-compiler=true",
        "-Dllvm=enabled", "-Dshared-llvm=enabled",
        "-Dxmlconfig=disabled", "-Dlibunwind=disabled", "-Dzstd=disabled", "-Dexpat=disabled",
        "-Dbuildtype=release",
    ], env=host_env)
    host_tools = build_meson_targets(
        host_clc, "executable", ("mesa_clc", "vtn_bindgen2", "panfrost_compile"), host_env,
    )
    native_file = work / "mesa-panvk-tools.native"
    native_file.write_text(
        "[binaries]\n" + "".join(f"{name} = {str(path)!r}\n" for name, path in host_tools.items()),
        encoding="utf-8",
    )

    cross_flags = ["-target", "arm64e-apple-macos15.0", "-isysroot", sdk, "-fstack-protector-strong", "-DPANTHOR_DARWIN=1"]
    cross_file = work / "mesa-panvk-arm64e.cross"
    cross_file.write_text(
        "[binaries]\n"
        f"c = {find('clang')!r}\n"
        f"cpp = {find('clang++')!r}\n"
        f"objc = {find('clang')!r}\n"
        f"ar = {find('ar')!r}\n"
        f"strip = {find('strip')!r}\n"
        "pkg-config = '/usr/bin/false'\n"
        "[host_machine]\n"
        "system = 'darwin'\n"
        "cpu_family = 'aarch64'\n"
        "cpu = 'arm64'\n"
        "endian = 'little'\n"
        "[properties]\n"
        "needs_exe_wrapper = true\n"
        "[built-in options]\n"
        + "".join(
            f"{k} = {cross_flags!r}\n"
            for k in ("c_args", "cpp_args", "objc_args", "c_link_args", "cpp_link_args", "objc_link_args")
        )
    )
    panvk_dir = work / "build-panvk-arm64e"
    panvk_env = os.environ.copy()
    panvk_env.update(CC=find("clang"), CXX=find("clang++"), CFLAGS="", CXXFLAGS="", CPPFLAGS="", LDFLAGS="")
    run([
        "meson", "setup", panvk_dir, mesa_src, "--wrap-mode=nodownload",
        "--native-file", native_file, "--cross-file", cross_file,
        "-Dgallium-drivers=", "-Dvulkan-drivers=panfrost", "-Dplatforms=macos",
        "-Dmesa-clc=system", "-Dprecomp-compiler=system",
        "-Dglx=disabled", "-Degl=disabled", "-Dgbm=disabled",
        "-Dopengl=false", "-Dgles1=disabled", "-Dgles2=disabled",
        "-Dllvm=disabled", "-Dxmlconfig=disabled", "-Dshader-cache=enabled",
        "-Dtools=", "-Dbuild-tests=false", "-Dvideo-codecs=", "-Dvulkan-layers=",
        "-Dlibunwind=disabled", "-Dlmsensors=disabled", "-Dvalgrind=disabled",
        "-Dexpat=disabled", "-Dzstd=disabled", "-Dbuildtype=release", "-Db_ndebug=true",
    ], env=panvk_env)
    panvk_dylib = build_meson_targets(
        panvk_dir, "shared library", ("vulkan_panfrost",), panvk_env,
    )["vulkan_panfrost"]
    print(f"PASS: built {panvk_dylib} ({panvk_dylib.stat().st_size:,} B)", flush=True)
    if args.panvk_only:
        shutil.copyfile(panvk_dylib, out / panvk_dylib.name)
        return

    # 3. Clone & patch metal2vulkan @ 87a869f (15 upstream AdrenoMetal patches + PanVK v11 tweaks)
    #    and build arm64e-apple-darwin Rust libadreno_metal_bridge.a
    fw = args.framework.resolve()
    objcopy = Path(llvm_prefix) / "bin/llvm-objcopy"
    llvm_as = Path(llvm_prefix) / "bin/llvm-as"
    assert objcopy.is_file(), f"Missing {objcopy}"
    assert llvm_as.is_file(), f"Missing {llvm_as}"
    print("=== [3/4] Building metal2vulkan 87a869f Rust Bridge (arm64e-apple-darwin) ===", flush=True)
    m2v_src = work / "metal2vulkan"
    git_fetch_commit(M2V_REPO, M2V_COMMIT, m2v_src)

    # Ensure AdrenoMetal submodule is checked out in framework
    run(["git", "submodule", "update", "--init", "--depth", "1", "drivers/AdrenoMetal"], cwd=fw)
    adreno_src = fw / "drivers/AdrenoMetal"

    # Apply the 15 required upstream AdrenoMetal bridge patches in exact order
    adreno_patches = [
        "0001-runtime-phase1-observation.patch",
        "0002-runtime-obs5-correlation-and-fusion.patch",
        "0003-runtime-opt-b1-dynamic-feedback-loop.patch",
        "0004-runtime-obs3-manifest-and-inv-im.patch",
        "0005-runtime-opt-fe-state-dedup.patch",
        "0006-runtime-opt-pf-pass-fusion.patch",
        "0007-runtime-opt-fb-inpass.patch",
        "0008-runtime-m4-6-safety-cpuprof-ic3.patch",
        "0009-runtime-m4-7-cpu-ic3-dontcare.patch",
        "0010-runtime-m4-8-impw-seed-skip-and-over-gpu-gen.patch",
        "0011-runtime-m4-8-obs3-fast-reject.patch",
        "0012-runtime-m6-wired-memory-reclaim.patch",
        "0013-runtime-m49-over-seed-audit-fixes.patch",
        "0014-runtime-m65-compact-descriptor-pool-and-slabs.patch",
        "0096-consumer-worker-start.patch",
    ]
    for pname in adreno_patches:
        pfile = adreno_src / "bridge/patches" / pname
        assert pfile.is_file(), f"Missing upstream AdrenoMetal patch: {pfile}"
        run(["git", "apply", str(pfile)], cwd=m2v_src)

    # Apply PanVK v11 tweaks cleanly on top of 0014 (avoids 0014 hunk overlap in memory.rs/staging.rs)
    floor_p = m2v_src / "crates/metal2vulkan-runtime/src/floor.rs"
    floor_txt = floor_p.read_text()
    move_to_opt = [
        "    // An image read out of range answers Metal's texel exactly, alpha 1 for a format without\n"
        "    // alpha, a fetch past the view's levels included, so a read takes no check in the shader.\n"
        "    feature!(robustness2.robust_image_access2 => RobustImageAccess2),\n",
        "    // A vertex or post-tessellation vertex function's `[[clip_distance]]`, the device's own\n"
        "    // clipping. Every floor driver reports it.\n"
        "    feature!(core.shader_clip_distance => ShaderClipDistance),\n"
        "    // A render pipeline of a post-tessellation vertex function draws its patches through the\n"
        "    // device's tessellator: a synthesized control stage reads each patch's factors through their\n"
        "    // address, and the function is the evaluation stage. A device without it is below the floor.\n"
        "    feature!(core.tessellation_shader => TessellationShader),\n"
        "    // A post-tessellation vertex function's `[[point_size]]`, which a point draw of its patches\n"
        "    // takes. Without it the device draws every such point at size 1. Every floor driver reports\n"
        "    // it.\n"
        "    feature!(core.shader_tessellation_and_geometry_point_size => ShaderTessellationAndGeometryPointSize),\n"
        "    // A vertex function's `[[render_target_array_index]]` in a layered pass: one form, its `Layer`\n"
        "    // output (written 0 for an index at or past the pass's length), in every pass. Every venue's\n"
        "    // driver reports it.\n"
        "    feature!(vulkan12.shader_output_layer => ShaderOutputLayer),\n"
        "    // Several viewports and scissors (`setViewports:count:`), and a vertex function's\n"
        "    // `[[viewport_array_index]]`: one form, its `ViewportIndex` output (written 0 for an index at\n"
        "    // or past the encoder's viewport count). Every venue's driver reports both.\n"
        "    feature!(core.multi_viewport => MultiViewport),\n"
        "    feature!(vulkan12.shader_output_viewport_index => ShaderOutputViewportIndex),\n",
        "    // A vertex or post-tessellation vertex function writes and atomically updates device memory,\n"
        "    // as Metal's may. A device without it is below the floor.\n"
        "    feature!(core.vertex_pipeline_stores_and_atomics => VertexPipelineStoresAndAtomics),\n",
    ]
    for blk in move_to_opt:
        assert floor_txt.count(blk) == 1, f"Expected exact floor.rs REQUIRED block:\n{blk}"
        floor_txt = floor_txt.replace(blk, "", 1)
    opt_anchor = "    feature!(maintenance8.maintenance8 => Maintenance8),\n];"
    opt_add = (
        "    feature!(maintenance8.maintenance8 => Maintenance8),\n"
        "    // PanVK Valhall v10/v11 optional features (enabled when supported by driver):\n"
        "    feature!(robustness2.robust_image_access2 => RobustImageAccess2),\n"
        "    feature!(core.shader_clip_distance => ShaderClipDistance),\n"
        "    feature!(core.tessellation_shader => TessellationShader),\n"
        "    feature!(core.shader_tessellation_and_geometry_point_size => ShaderTessellationAndGeometryPointSize),\n"
        "    feature!(vulkan12.shader_output_layer => ShaderOutputLayer),\n"
        "    feature!(core.multi_viewport => MultiViewport),\n"
        "    feature!(vulkan12.shader_output_viewport_index => ShaderOutputViewportIndex),\n"
        "    feature!(core.vertex_pipeline_stores_and_atomics => VertexPipelineStoresAndAtomics),\n"
        "];"
    )
    assert floor_txt.count(opt_anchor) == 1, "Expected Maintenance8 anchor in floor.rs OPTIONAL"
    floor_p.write_text(floor_txt.replace(opt_anchor, opt_add, 1))

    for rel_path, old_line, new_line in (
        ("crates/metal2vulkan-runtime/src/memory.rs", "const ALLOCATION_LEN: u64 = 4 << 20;", "const ALLOCATION_LEN: u64 = 2 << 20;"),
        ("crates/metal2vulkan-runtime/src/ring.rs", "pub(crate) const BLOCK: u64 = 32 * CHUNK;", "pub(crate) const BLOCK: u64 = 8 * CHUNK;"),
        ("crates/metal2vulkan-runtime/src/staging.rs", "pub(crate) const REGION_LEN: u64 = 4 << 20;", "pub(crate) const REGION_LEN: u64 = 2 << 20;"),
    ):
        fp = m2v_src / rel_path
        ft = fp.read_text()
        assert ft.count(old_line) == 1, f"Expected exact line in {rel_path}: {old_line}"
        fp.write_text(ft.replace(old_line, new_line, 1))
    print("PASS: applied 15 upstream AdrenoMetal patches + PanVK v11 floor/slab adaptations", flush=True)

    # Assemble the 4 required AIR fixtures via llvm-as
    bridge_dir = work / "bridge-v2"
    if bridge_dir.exists():
        shutil.rmtree(bridge_dir)
    bridge_dir.mkdir(parents=True)
    air = bridge_dir / "runtime_examples.air"
    fc_air = bridge_dir / "function_constant.air"
    scanout_air = bridge_dir / "scanout_convert.air"
    ycbcr_air = bridge_dir / "ycbcr_convert.air"
    for ll_src, air_dst in (
        (m2v_src / "crates/metal2vulkan-validation/fixtures/public/examples/runtime_examples.ll", air),
        (m2v_src / "crates/metal2vulkan-validation/fixtures/public/kernel_function_constant_gate_fold.ll", fc_air),
        (adreno_src / "shaders/scanout_convert.ll", scanout_air),
        (adreno_src / "shaders/ycbcr_convert.ll", ycbcr_air),
    ):
        assert ll_src.is_file(), f"Missing LLVM IR fixture: {ll_src}"
        run([llvm_as, "-o", air_dst, ll_src])

    (bridge_dir / "Cargo.toml").write_text(
        '[package]\n'
        'name = "adreno-metal-bridge"\n'
        'version = "0.1.0"\n'
        'edition = "2024"\n\n'
        '[workspace]\n\n'
        '[lib]\n'
        'crate-type = ["staticlib"]\n'
        f'path = {json.dumps(str(adreno_src / "bridge/NativeMetalBridge.rs"))}\n\n'
        '[dependencies]\n'
        f'metal2vulkan = {{ path = {json.dumps(str(m2v_src / "crates/metal2vulkan"))}, features = ["ash"] }}\n'
        f'metal2vulkan-runtime = {{ path = {json.dumps(str(m2v_src / "crates/metal2vulkan-runtime"))} }}\n'
        'libc = "0.2"\n'
        'sha2 = { version = "0.10", features = ["asm"] }\n\n'
        '[profile.release]\n'
        'panic = "unwind"\n'
        'debug = 1\n'
        'lto = "fat"\n'
        'codegen-units = 1\n'
    )
    component_id = read(["git", "-C", str(adreno_src), "rev-parse", "HEAD"])
    runtime_id = hashlib.sha256(f"{M2V_COMMIT}\ntb375fc-panvk-v11".encode()).hexdigest()[:32]
    rust_env = os.environ.copy()
    rust_env.update(
        SDKROOT=sdk,
        RUSTC_BOOTSTRAP="1",
        MACOSX_DEPLOYMENT_TARGET="15.0",
        NMB_COMPONENT_ID=component_id,
        NMB_RUNTIME_ID=runtime_id,
        NMB_FIXTURE_AIR=str(air),
        NMB_FC_AIR=str(fc_air),
        NMB_SCANOUT_AIR=str(scanout_air),
        NMB_YCBCR_AIR=str(ycbcr_air),
    )
    run([
        "cargo", "-Z", "build-std=std,panic_unwind",
        "build", "--release", "--target", "arm64e-apple-darwin",
    ], cwd=bridge_dir, env=rust_env)
    bridge_a = bridge_dir / "target/arm64e-apple-darwin/release/libadreno_metal_bridge.a"
    assert bridge_a.is_file(), f"Missing {bridge_a}"
    print(f"PASS: built {bridge_a} ({bridge_a.stat().st_size:,} B)", flush=True)

    # 4. Link arm64e NativeAdrenoMetal.bundle + PAC rewrite + 4 KiB codesign + TrustCache v2
    print("=== [4/4] Linking, PAC-Rewriting & 4K-Signing NativeAdrenoMetal.bundle ===", flush=True)
    frontend_txt = (adreno_src / "NativeBridgeMetalFrontend.mm").read_text()
    # Apply memoryless -> private + pread() fallback patches (from build_inproc_bundle.py)
    old_blk = (
        ' if(singleSample() && out->samples>1) {\n'
        '  out->samples=1;\n'
        '  if(out->type==MTLTextureType2DMultisample)out->type=MTLTextureType2D;\n'
        '  if(out->type==MTLTextureType2DMultisampleArray)out->type=MTLTextureType2DArray;\n'
        '  // A preserved attachment may be copied to its resolve target after the pass.\n'
        '  if((out->options&MTLResourceStorageModeMask)==MTLResourceStorageModeMemoryless)\n'
        '   out->options=(out->options&~MTLResourceStorageModeMask)|MTLResourceStorageModePrivate;\n'
        ' }'
    )
    new_blk = (
        ' if(singleSample() && out->samples>1) {\n'
        '  out->samples=1;\n'
        '  if(out->type==MTLTextureType2DMultisample)out->type=MTLTextureType2D;\n'
        '  if(out->type==MTLTextureType2DMultisampleArray)out->type=MTLTextureType2DArray;\n'
        ' }\n'
        ' if((out->options&MTLResourceStorageModeMask)==MTLResourceStorageModeMemoryless)\n'
        '  out->options=(out->options&~MTLResourceStorageModeMask)|MTLResourceStorageModePrivate;'
    )
    if old_blk in frontend_txt:
        frontend_txt = frontend_txt.replace(old_blk, new_blk, 1)
    old_lib = (
        '- (id<MTLLibrary>)newLibraryWithFile:(NSString *)path error:(NSError **)error {\n'
        ' NSData *bytes=path?[NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:error]:nil;'
    )
    new_lib = (
        'static NSData *nbReadLibraryFile(NSString *path, NSError **error) {\n'
        ' NSData *bytes=path?[NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:error]:nil;\n'
        ' if(bytes && bytes.length>0)return bytes;\n'
        ' if(!path)return nil;\n'
        ' const int fd=open(path.fileSystemRepresentation,O_RDONLY);\n'
        ' if(fd<0)return nil;\n'
        ' struct stat st={};\n'
        ' if(fstat(fd,&st)!=0 || st.st_size<=0){close(fd);return nil;}\n'
        ' NSMutableData *buf=[NSMutableData dataWithLength:(NSUInteger)st.st_size];\n'
        ' if(!buf){close(fd);return nil;}\n'
        ' uint8_t *dst=(uint8_t *)buf.mutableBytes;\n'
        ' off_t off=0;\n'
        ' while(off<st.st_size){\n'
        '  size_t want=(size_t)MIN((off_t)(1<<20),st.st_size-off);\n'
        '  ssize_t got=pread(fd,dst+off,want,off);\n'
        '  if(got<=0){close(fd);return nil;}\n'
        '  off+=got;\n'
        ' }\n'
        ' close(fd);\n'
        ' if(error)*error=nil;\n'
        ' return buf;\n'
        '}\n'
        '- (id<MTLLibrary>)newLibraryWithFile:(NSString *)path error:(NSError **)error {\n'
        ' NSData *bytes=nbReadLibraryFile(path,error);'
    )
    if old_lib in frontend_txt:
        frontend_txt = frontend_txt.replace(old_lib, new_lib, 1)
    frontend_mm = work / "NativeBridgeMetalFrontend_patched.mm"
    frontend_mm.write_text(frontend_txt)
    plugin_src_txt = (mali / "userspace/metal-plugin/NativeAdrenoMetalPlugin.mm").read_text()
    old_mali_inc = '#include "../mali-panvk/Tb375fcMaliABI.h"'
    assert old_mali_inc in plugin_src_txt, "Expected Tb375fcMaliABI.h include in NativeAdrenoMetalPlugin.mm"
    plugin_mm = work / "NativeAdrenoMetalPlugin_patched.mm"
    plugin_mm.write_text(plugin_src_txt.replace(old_mali_inc, '#include "Tb375fcMaliABI.h"', 1))
    # NativeAdrenoMetalPlugin.mm includes "adreno-metal-src/..."
    adreno_link = work / "adreno-metal-src"
    if adreno_link.is_symlink() or adreno_link.exists():
        adreno_link.unlink()
    adreno_link.symlink_to(adreno_src)

    bundle = out / "NativeAdrenoMetal.bundle"
    if bundle.exists():
        shutil.rmtree(bundle)
    contents = bundle / "Contents"
    macos_dir = contents / "MacOS"
    res_dir = contents / "Resources"
    macos_dir.mkdir(parents=True)
    res_dir.mkdir(parents=True)

    pac_renames = {
        "_pthread_create": "_nmb_pac_pthread_create",
        "__tlv_atexit": "_nmb_pac_tlv_atexit",
        "_atexit": "_nmb_pac_atexit",
        "___cxa_atexit": "_nmb_pac_cxa_atexit",
        "__dyld_register_func_for_add_image": "_nmb_pac_dyld_register_func_for_add_image",
        "__Unwind_Backtrace": "_nmb_pac_Unwind_Backtrace",
        "_dlsym": "_nmb_pac_dlsym",
    }
    pac_bridge = work / "libadreno_metal_bridge_pac.a"
    run([objcopy, *[f"--redefine-sym={a}={b}" for a, b in pac_renames.items()], bridge_a, pac_bridge])

    vulkan_inc = mesa_src / "include"
    boundary_o = work / "RustPacBoundary.o"
    run([
        "xcrun", "clang", "-target", "arm64e-apple-macos15.0", "-isysroot", sdk,
        "-O2", "-g", "-std=c11", "-fstack-protector-strong",
        f"-I{vulkan_inc}", "-c", adreno_src / "bridge/RustPacBoundary.c", "-o", boundary_o,
    ])

    exe = macos_dir / "NativeAdrenoMetal"
    link_map = work / "NativeAdrenoMetal.map"
    run([
        "xcrun", "clang++", "-target", "arm64e-apple-macos15.0", "-isysroot", sdk,
        "-O2", "-DNDEBUG", "-std=gnu++17", "-fobjc-arc", "-fstack-protector-strong",
        "-Wno-deprecated-declarations", "-Wno-unused-parameter",
        '-DNATIVE_METAL_BUILD_ID="tb375fc-mali-panvk-inproc-87a869f"',
        "-bundle",
        f"-I{work}", f"-I{mali / 'drivers/gpu'}", f"-I{adreno_src}", f"-I{adreno_src / 'bridge'}", f"-I{vulkan_inc}",
        "-x", "objective-c++", plugin_mm, frontend_mm,
        "-x", "none", boundary_o, pac_bridge,
        f"-Wl,-map,{link_map}", "-Wl,-dead_strip", "-lobjc",
        "-framework", "Foundation", "-framework", "Metal", "-framework", "IOSurface",
        "-framework", "IOKit", "-framework", "CoreFoundation",
        "-F", f"{sdk}/System/Library/PrivateFrameworks", "-framework", "IOGPU",
        "-o", exe,
    ])
    run([sys.executable, fw / "scripts/rust-pac-rewrite.py", exe, link_map, "libadreno_metal_bridge_pac.a"])
    run(["strip", "-x", exe])

    panvk_dst = macos_dir / "libvulkan_panfrost.dylib"
    shutil.copyfile(panvk_dylib, panvk_dst)
    run(["strip", "-x", panvk_dst])
    run([sys.executable, fw / "scripts/macho-self-bind-weak-imports.py", panvk_dst])
    run(["codesign", "--force", "--sign", "-", "--pagesize", "4096", "--identifier", "org.tb375fc.panvk", panvk_dst])
    run(["codesign", "--verify", "--strict", panvk_dst])
    panvk_detail = subprocess.run(["codesign", "--display", "--verbose=4", str(panvk_dst)], capture_output=True, text=True, check=True).stderr
    panvk_cdhash = re.search(r"^CDHash=([a-f0-9]{40})$", panvk_detail, re.M)[1]

    (res_dir / "gpu-build.json").write_text(json.dumps({"runtime": "m2v-87a869f-inproc", "driver": "mesa-panvk-arm64e"}, indent=2) + "\n")
    (contents / "Info.plist").write_bytes(plistlib.dumps(dict(
        CFBundleIdentifier="org.blu-sharky.NativeAdrenoMetal",
        CFBundleExecutable="NativeAdrenoMetal",
        CFBundlePackageType="BNDL",
        CFBundleVersion="1",
        CFBundleShortVersionString="1",
        NSPrincipalClass="NativeAdrenoMetalDevice",
        LSMinimumSystemVersion="15.0",
    ), fmt=plistlib.FMT_XML))
    run(["codesign", "--force", "--sign", "-", "--pagesize", "4096", "--identifier", "org.blu-sharky.NativeAdrenoMetal", bundle])
    run(["codesign", "--verify", "--strict", bundle])
    bundle_detail = subprocess.run(["codesign", "--display", "--verbose=4", str(bundle)], capture_output=True, text=True, check=True).stderr
    bundle_cdhash = re.search(r"^CDHash=([a-f0-9]{40})$", bundle_detail, re.M)[1]
    assert re.search(r"^Page size=4096$", panvk_detail, re.M), "libvulkan_panfrost.dylib not 4K-signed"
    assert re.search(r"^Page size=4096$", bundle_detail, re.M), "NativeAdrenoMetal.bundle not 4K-signed"

    # Verify arm64e Mach-O headers on both executable and PanVK ICD
    for bin_p in (exe, panvk_dst):
        hdr = bin_p.read_bytes()[:16]
        magic, cputype, subtype = struct.unpack_from("<III", hdr, 0)
        assert (magic, cputype, subtype & 0xFFFFFF) == (0xFEEDFACF, 0x0100000C, 2), f"Not arm64e: {bin_p}"

    write_trustcache_v2([bundle_cdhash, panvk_cdhash], out / "panvk-metal.trustcache.v2")
    (out / "trust.json").write_text(json.dumps({
        "bundle_cdhash": bundle_cdhash,
        "panvk_cdhash": panvk_cdhash,
        "exe_bytes": exe.stat().st_size,
        "panvk_bytes": panvk_dst.stat().st_size,
    }, indent=2) + "\n")
    print(f"PASS: NativeAdrenoMetal.bundle ({bundle_cdhash}) + libvulkan_panfrost.dylib ({panvk_cdhash})", flush=True)


if __name__ == "__main__":
    main()
