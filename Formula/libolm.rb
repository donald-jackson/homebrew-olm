class Libolm < Formula
  desc "Implementation of the Double Ratchet cryptographic ratchet"
  homepage "https://gitlab.matrix.org/matrix-org/olm"
  url "https://gitlab.matrix.org/matrix-org/olm/-/archive/3.2.16/olm-3.2.16.tar.gz"
  # Upstream is an archived project on self-hosted infrastructure. The mirror is a
  # byte-identical copy of the same tarball, kept so the formula survives that
  # instance going away.
  mirror "https://github.com/donald-jackson/homebrew-olm/releases/download/v3.2.16-source/olm-3.2.16.tar.gz"
  sha256 "1e90f9891009965fd064be747616da46b232086fe270b77605ec9bda34272a68"
  license "Apache-2.0"

  livecheck do
    skip "Upstream is archived and frozen at 3.2.16"
  end

  depends_on "cmake" => :build

  # Two independent breakages keep stock 3.2.16 from building on current macOS.
  # Upstream is archived, so neither can be fixed at the source.
  #
  # 1. CMake 4 removed compatibility with `cmake_minimum_required(VERSION 3.4)`.
  #    Bumped to 3.10; the project sets no policies, so nothing else shifts.
  # 2. Apple Clang 21 rejects `List::operator=`, which increments a `T * const`
  #    and dereferences the `List` itself rather than the cursor. The method is
  #    dead code (never instantiated anywhere in libolm), so older compilers
  #    deferred diagnosis to instantiation and never saw it. Clang 21 diagnoses
  #    at template-definition time because no valid instantiation exists.
  #
  # Upstream's own suite (15 binaries, 357 assertions, `test_list` included)
  # passes against the patched tree.
  patch :DATA

  def install
    system "cmake", "-S", ".", "-B", "build", "-DOLM_TESTS=OFF", *std_cmake_args
    system "cmake", "--build", "build"
    system "cmake", "--install", "build"
  end

  test do
    (testpath/"test.cpp").write <<~CPP
      #include <iostream>
      #include <vector>
      #include <stdlib.h>

      #include "olm/olm.h"

      using std::cout;

      int main() {
        void * utility_buffer = malloc(::olm_utility_size());
        ::OlmUtility * utility = ::olm_utility(utility_buffer);

        uint8_t output[44];
        ::olm_sha256(utility, "Hello, World", 12, output, 43);
        output[43] = '\0';
        cout << output;
        return 0;
      }
    CPP

    system ENV.cc, "test.cpp", "-L#{lib}", "-lolm", "-lstdc++", "-o", "test"
    assert_equal "A2daxT/5zRU1zMffzfosRYxSGDcfQY3BNvLRmsH76KU", shell_output("./test").strip
  end
end

__END__
--- a/CMakeLists.txt
+++ b/CMakeLists.txt
@@ -1,4 +1,4 @@
-cmake_minimum_required(VERSION 3.4)
+cmake_minimum_required(VERSION 3.10)
 
 project(olm VERSION 3.2.16 LANGUAGES CXX C)
 
--- a/include/olm/list.hh
+++ b/include/olm/list.hh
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
