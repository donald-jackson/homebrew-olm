class PythonOlm < Formula
  include Language::Python::Virtualenv

  desc "Prebuilt macOS wheel for python-olm, the Matrix E2EE CFFI bindings"
  homepage "https://gitlab.matrix.org/matrix-org/olm/-/tree/master/python"
  url "https://files.pythonhosted.org/packages/b8/eb/23ca73cbdc8c7466a774e515dfd917d9fbe747c1257059246fdc63093f04/python-olm-3.2.16.tar.gz"
  sha256 "a1c47fce2505b7a16841e17694cbed4ed484519646ede96ee9e89545a49643c9"
  license "Apache-2.0"

  livecheck do
    skip "Upstream is archived and frozen at 3.2.16"
  end

  # Linux does not need this formula at all -- python-olm publishes manylinux
  # wheels, so `pip install python-olm` already works there. This exists solely
  # because there is no macOS wheel and the sdist cannot build on current Xcode.
  depends_on "cmake" => :build
  depends_on :macos
  # Deliberately pinned, NOT floated to the current default python. CFFI defines
  # Py_LIMITED_API without a version, so the extension is only guaranteed for the
  # building interpreter and newer. Building on 3.11 yields a cp311-abi3 wheel
  # that covers 3.11 through 3.14+; building on 3.13 would silently exclude any
  # 3.11 or 3.12 virtualenv.
  depends_on "python@3.11"

  resource "cffi" do
    url "https://files.pythonhosted.org/packages/9e/ef/008a1939e372c06329a3fce4279c02f328488f3526744906eeec3da7ad5f/cffi-2.1.1.tar.gz"
    sha256 "dd31f52ea1086513bb9df30f8fcee9b8918323ae067a3d5b78bc826a000712be"
  end

  resource "pycparser" do
    url "https://files.pythonhosted.org/packages/1b/7d/92392ff7815c21062bea51aa7b87d45576f649f16458d78b7cf94b9ab2e6/pycparser-3.0.tar.gz"
    sha256 "600f49d217304a5902ac3c37e1281c9fe94e4d0489de643a9504c5cdfdfc6b29"
  end

  resource "setuptools" do
    url "https://files.pythonhosted.org/packages/6d/44/f5da03a8ef95d369145c5bb53050e7877c9f3d312e128605fd9504829143/setuptools-84.0.0.tar.gz"
    sha256 "f4695c21257f0d9b537ec2692c941d02ee143b7cc1276941349a546573b2ef73"
  end

  resource "wheel" do
    url "https://files.pythonhosted.org/packages/d0/20/50ed6bdf27dec98b568a8ae25dc599f35baa3d9709f9e83fd1edb56b9a90/wheel-0.48.0.tar.gz"
    sha256 "94800765601e9171bf5d58d066e640662842bcedcbab982b2c90787a2c987322"
  end

  # python-olm vendors its own copy of libolm and builds it unconditionally --
  # olm_build.py hardcodes `-Ilibolm/include` and library_dirs=["libolm/build"],
  # and never looks for a system libolm. So a `libolm` formula cannot help here;
  # the vendored tree has to be patched instead. Same two upstream breakages as
  # the libolm formula: CMake 4 rejects `cmake_minimum_required(VERSION 3.4)`,
  # and Apple Clang 21 rejects the dead `List::operator=`.
  patch :DATA

  def install
    venv = virtualenv_create(buildpath/"venv", "python3.11")
    venv.pip_install resources
    python = venv.root/"bin/python"

    wheelhouse = buildpath/"wheelhouse"

    # The build sandbox has no network, so nothing may be resolved from PyPI:
    # python-olm declares setuptools + cffi>=1.0.0 as build requirements and both
    # come from the staged resources above.
    system python, "-m", "pip", "wheel", "--no-deps", "--no-build-isolation",
           "--wheel-dir", wheelhouse, "."

    # The platform tag tracks the OS that brew's python@3.11 was built for, so a
    # machine on macOS 26 gets macosx_26_0_arm64. That is correct for a formula
    # built on the host that consumes it -- pip and uv accept any platform tag at
    # or below the running macOS version -- and is not worth forcing lower.
    #
    # Retag cp311-cp311 -> cp311-abi3. The extension really is limited-API (cffi
    # emits `_libolm.abi3.so`); setuptools just does not label the wheel as such.
    built = Dir[wheelhouse/"python_olm-*.whl"].first
    system python, "-m", "wheel", "tags", "--abi-tag", "abi3", "--remove", built

    # Stage python-olm's own runtime dependency chain alongside it so the
    # directory works as a self-contained --find-links source with no network.
    %w[pycparser cffi].each do |dep|
      resource(dep).stage do
        system python, "-m", "pip", "wheel", "--no-deps", "--no-build-isolation",
               "--wheel-dir", wheelhouse, "."
      end
    end

    (share/"python-olm").install Dir[wheelhouse/"*.whl"]
  end

  def caveats
    <<~EOS
      This formula does not install python-olm into Homebrew's Python. It stages a
      prebuilt wheel for your own virtualenvs to consume:

        #{opt_share}/python-olm

      To let uv or pip find it -- add to ~/.zshrc:

        export UV_FIND_LINKS="$(brew --prefix python-olm)/share/python-olm"
        export PIP_FIND_LINKS="$(brew --prefix python-olm)/share/python-olm"

      Then `uv pip install python-olm` resolves to this wheel instead of trying to
      compile the sdist, which cannot build on macOS. This is what makes Matrix
      end-to-end encryption work in tools like Hermes Agent.

      Or install it into one specific virtualenv without touching your shell:

        uv pip install --find-links "$(brew --prefix python-olm)/share/python-olm" python-olm
    EOS
  end

  test do
    wheel = Dir[share/"python-olm/python_olm-*.whl"].first
    assert_match "abi3", File.basename(wheel)

    # A regression to dynamic linking would make the wheel non-portable.
    system "unzip", "-o", "-q", wheel, "-d", testpath/"unpacked"
    linkage = shell_output("otool -L #{testpath}/unpacked/_libolm.abi3.so")
              .lines.drop(1).join
    refute_match(/libolm/, linkage)

    # Full offline install from the staged directory, then a real Double Ratchet
    # round-trip through the bindings.
    system formula_opt_bin("python@3.11")/"python3.11", "-m", "venv", testpath/"venv"
    system testpath/"venv/bin/pip", "install", "--quiet", "--no-index",
           "--find-links", share/"python-olm", "python-olm"

    (testpath/"roundtrip.py").write <<~PYTHON
      import olm

      alice, bob = olm.Account(), olm.Account()
      bob.generate_one_time_keys(1)
      otk = list(bob.one_time_keys["curve25519"].values())[0]

      session = olm.OutboundSession(alice, bob.identity_keys["curve25519"], otk)
      message = session.encrypt("hello from brew test")
      assert olm.InboundSession(bob, message).decrypt(message) == "hello from brew test"
      print("ok")
    PYTHON

    assert_equal "ok", shell_output("#{testpath}/venv/bin/python #{testpath}/roundtrip.py").strip
  end
end

__END__
--- a/libolm/CMakeLists.txt
+++ b/libolm/CMakeLists.txt
@@ -1,4 +1,4 @@
-cmake_minimum_required(VERSION 3.4)
+cmake_minimum_required(VERSION 3.10)
 
 project(olm VERSION 3.2.16 LANGUAGES CXX C)
 
--- a/libolm/include/olm/list.hh
+++ b/libolm/include/olm/list.hh
@@ -99,9 +99,9 @@
             return *this;
         }
         T * this_pos = _data;
-        T * const other_pos = other._data;
+        T const * other_pos = other._data;
         while (other_pos != other._end) {
-            *this_pos = *other;
+            *this_pos = *other_pos;
             ++this_pos;
             ++other_pos;
         }
