# Relinking Cryo @VERSION@ against another glibc

The Linux `cryoc` and `cryolsp` of this release are linked statically against
the GNU C Library (glibc), which is licensed under the GNU Lesser General
Public License, version 2.1. This kit lets you link them against a different
or modified glibc. The third program, `cryo`, loads the glibc of the system it
runs on.

It holds:

- `cryoc.o` and `cryolsp.o`: each program linked with everything except the
  C library (its own code, LLVM, libclang, the C++ runtime, zlib, zstd and
  libxml2), as one relocatable object;
- `relink.sh`: the link line that finishes each program, naming the C
  library's parts as the release link did;
- `LICENSE` and `THIRD_PARTY_LICENSES/`: the licences of what the objects
  hold.

## Use

You need a C driver (`gcc` or `clang`) for x86-64 Linux with a static C
library (`libc.a`) to link against.

```sh
./relink.sh out
```

links `out/cryoc` and `out/cryolsp` against the glibc the driver finds. `CC`
names the driver, and `LDFLAGS` reaches it ahead of the objects. For a glibc
installed under `/opt/glibc`:

```sh
LDFLAGS="-B/opt/glibc/lib -L/opt/glibc/lib" ./relink.sh out
```

Put the programs in the `bin/` directory of a Cryo @VERSION@ install, in place
of the ones there.

## What changes

A relinked compiler carries no build stamp: `cryo version` prints `+unknown`
after the version, and the compiler builds its standard library and runtime
archives the first time it needs them, instead of using the ones the
install ships. Everything else behaves as the released programs do.
