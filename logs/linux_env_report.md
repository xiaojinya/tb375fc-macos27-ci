# Linux / WSL2 Build Environment Report

- **Timestamp (UTC)**: `2026-12-29T15:07:21Z`
- **Distribution**: Ubuntu 24.04.5 LTS
- **Kernel**: `6.18.58.1-microsoft-standard-WSL2` (`x86_64`, WSL2: `yes`)
- **CPU / RAM**: 6 cores / 7.72 GiB
- **Native Linux Filesystem (`/`)**: 939G free of 1007G (2% used)
- **Recommended Native ext4 Worktree**: `/root/lenovo-appleos-work`
- **UniXNU Cross Toolchain Prefix**: `/opt/unixnu-linux`

## CLI Tools Matrix

| Tool | Status | Path | Version |
| :--- | :--- | :--- | :--- |
| `git` | FOUND | `/usr/bin/git` | git version 2.43.0 |
| `git-lfs` | MISSING | - | - |
| `python3` | FOUND | `/usr/bin/python3` | Python 3.12.3 |
| `pip3` | FOUND | `/usr/bin/pip3` | pip 24.0 from /usr/lib/python3/dist-packages/pip (python 3.12) |
| `cmake` | FOUND | `/usr/bin/cmake` | cmake version 3.28.3 |
| `ninja` | FOUND | `/usr/bin/ninja` | 1.11.1 |
| `clang` | MISSING | - | - |
| `clang++` | MISSING | - | - |
| `ld.lld` | MISSING | - | - |
| `llvm-config` | MISSING | - | - |
| `llvm-ar` | MISSING | - | - |
| `llvm-objcopy` | MISSING | - | - |
| `gcc` | FOUND | `/usr/bin/gcc` | gcc (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| `g++` | FOUND | `/usr/bin/g++` | g++ (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| `aarch64-linux-gnu-gcc` | MISSING | - | - |
| `rustc` | MISSING | - | - |
| `cargo` | MISSING | - | - |
| `make` | FOUND | `/usr/bin/make` | GNU Make 4.3 |
| `dtc` | MISSING | - | - |
| `fdtget` | MISSING | - | - |
| `fdtput` | MISSING | - | - |
| `mformat` | MISSING | - | - |
| `mcopy` | MISSING | - | - |
| `fsck.fat` | MISSING | - | - |
| `bison` | FOUND | `/usr/bin/bison` | bison (GNU Bison) 3.8.2 |
| `flex` | FOUND | `/usr/bin/flex` | flex 2.6.4 |
| `unifdef` | MISSING | - | - |
| `tcsh` | MISSING | - | - |
| `cpio` | MISSING | - | - |
| `rsync` | FOUND | `/usr/bin/rsync` | rsync  version 3.2.7  protocol version 31 |
| `xz` | FOUND | `/usr/bin/xz` | xz (XZ Utils) 5.4.5 |
| `zstd` | MISSING | - | - |
| `curl` | FOUND | `/usr/bin/curl` | curl 8.5.0 (x86_64-pc-linux-gnu) libcurl/8.5.0 OpenSSL/3.0.13 zlib/1.3 brotli/1.1.0 zstd/1.5.5 libidn2/2.3.7 libpsl/0.21.2 (+libidn2/2.3.7) libssh/0.10.6/openssl/zlib nghttp2/1.59.0 librtmp/2.3 OpenLDAP/2.6.10 |
| `wget` | FOUND | `/usr/bin/wget` | GNU Wget 1.21.4 built on linux-gnu. |
| `jq` | MISSING | - | - |

## UniXNU XNU Linux Toolchain (`/opt/unixnu-linux`)

- [ ] `/opt/unixnu-linux/llvm/bin/clang` (NOT BUILT — run `scripts/linux/setup_environment.sh --with-xnu-toolchain`)
- [ ] `/opt/unixnu-linux/CommandLineTools/usr/bin/ld` (NOT BUILT — run `scripts/linux/setup_environment.sh --with-xnu-toolchain`)
- [ ] `/opt/unixnu-linux/CommandLineTools/usr/libexec/migcom` (NOT BUILT — run `scripts/linux/setup_environment.sh --with-xnu-toolchain`)
- [ ] `/opt/unixnu-linux/XcodeDefault.xctoolchain/usr/bin/iig` (NOT BUILT — run `scripts/linux/setup_environment.sh --with-xnu-toolchain`)
- [ ] `/opt/unixnu-linux/bin/lzfse` (NOT BUILT — run `scripts/linux/setup_environment.sh --with-xnu-toolchain`)
