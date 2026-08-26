# homebrew-olm

Homebrew formulae for **libolm**, the Matrix Double Ratchet library, and for a
prebuilt macOS **python-olm** wheel.

```sh
brew tap donald-jackson/olm
brew trust --tap donald-jackson/olm    # Homebrew 6+ requires this for third-party taps
brew install libolm python-olm
```

## Why this tap exists

`brew install libolm` stopped working. The formula was deprecated in
homebrew-core on 2024-08-01, disabled on 2025-08-03, and then removed outright —
all because upstream archived the project in favour of
[vodozemac](https://github.com/matrix-org/vodozemac). Plenty of software still
depends on libolm, and a good deal of documentation still tells macOS users to
run that command.

Resurrecting the old formula verbatim does not work either, because libolm 3.2.16
no longer builds on current macOS. Two independent breakages:

**1. CMake 4 rejects the project outright.**

```
CMake Error at CMakeLists.txt:1 (cmake_minimum_required):
  Compatibility with CMake < 3.5 has been removed from CMake.
```

**2. Apple Clang 21 rejects `List::operator=`.**

```
include/olm/list.hh:106:13: error: cannot assign to variable 'other_pos' with const-qualified type 'T *const'
  106 |             ++other_pos;
include/olm/list.hh:102:19: note: variable 'other_pos' declared const here
```

That method increments a `T * const` and dereferences the `List` itself rather
than the cursor — it has never been correct. It is dead code that nothing
instantiates, so older compilers deferred the diagnosis to instantiation and
never saw it. Clang 21 diagnoses it at template-definition time, because no
valid instantiation of it exists.

Both fixes are carried as patches here. Upstream is archived, so there is
nowhere to send them. libolm's own test suite — 15 binaries, 357 assertions,
including `test_list` — passes against the patched tree.

## Why there is a separate `python-olm` formula

Installing libolm does **not** make `pip install python-olm` work. python-olm
never looks for a system libolm; `olm_build.py` unconditionally compiles its own
vendored copy, with the paths hardcoded:

```python
compile_args = ["-Ilibolm/include"]
subprocess.run(["cmake", ".", "-Bbuild", "-DBUILD_SHARED_LIBS=NO"], cwd="libolm", check=True)
ffibuilder.set_source("_libolm", ..., libraries=["olm"],
                      library_dirs=[os.path.join("libolm", "build")], ...)
```

That vendored build hits the same two errors and aborts on `check=True` before
linking is ever attempted. Since python-olm publishes manylinux wheels only,
macOS has no escape hatch at all.

So the `python-olm` formula patches the vendored tree and builds a wheel:

```
$(brew --prefix python-olm)/share/python-olm/
├── python_olm-3.2.16-cp311-abi3-macosx_*.whl
├── cffi-2.1.1-cp311-*.whl
└── pycparser-3.0-py3-none-any.whl
```

It deliberately does *not* install python-olm into Homebrew's Python — the whole
point is to get it into **your** virtualenv. Point uv or pip at the directory:

```sh
export UV_FIND_LINKS="$(brew --prefix python-olm)/share/python-olm"
export PIP_FIND_LINKS="$(brew --prefix python-olm)/share/python-olm"
```

Now `uv pip install python-olm` resolves to the wheel instead of trying — and
failing — to compile the sdist. Or scope it to one environment:

```sh
uv pip install --find-links "$(brew --prefix python-olm)/share/python-olm" python-olm
```

### One wheel, every Python

The extension is genuinely limited-API — cffi emits `_libolm.abi3.so` — but
setuptools does not label the wheel as such, so the formula retags it
`cp311-abi3`. A single wheel therefore covers Python 3.11 through 3.14+;
verified by installing it into 3.11, 3.12, 3.13 and 3.14 virtualenvs and running
a full Double Ratchet round-trip in each.

The formula builds against `python@3.11` specifically, and that pin matters: cffi
defines `Py_LIMITED_API` without a version, so the extension is only guaranteed
for the building interpreter and newer. Building on 3.13 would produce a
`cp313-abi3` wheel that silently excludes every 3.11 and 3.12 virtualenv.

libolm is statically linked into the extension — `otool -L` shows only `libc++`
and `libSystem` — so the wheel does not depend on the `libolm` formula, or on
Homebrew at all, at runtime.

### Matrix E2EE (Hermes Agent, mautrix, matrix-nio)

`mautrix[encryption]` pulls in `python-olm`, which is why enabling Matrix
end-to-end encryption has been failing on macOS with a compiler traceback. With
this tap installed and `UV_FIND_LINKS` exported, that install resolves to the
prebuilt wheel and E2EE works, with no compiler invoked.

## A word of warning

libolm is **deprecated and unmaintained upstream**, and receives no security
fixes. Matrix has moved to vodozemac. This tap restores *availability*, not
maintenance — the patches here fix compile errors in dead code, nothing more.
Use it because something you depend on still requires libolm, not as a reason to
build anything new on it.

## Licence

The formulae in this repository are MIT-licensed. libolm and python-olm are
Apache-2.0 and are unmodified apart from the build fixes described above.
