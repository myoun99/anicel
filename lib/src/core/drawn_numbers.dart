/// WHAT A PIXEL IS THROWN BY — three numbers of 32 bits for three, each as
/// likely as another and none telling the next (pcg3d — Jarzynski and
/// Olano, Hash Functions for GPU Rendering, 2020).
///
/// 🚨STEP FOR STEP WITH THE ENGINE'S `drawn.wgsl`, so a pixel is thrown
/// alike whoever draws it: what is redrawn under a stroke is what lay
/// there, and the eyedropper reads what is shown.
library;

const int _word = 0xFFFFFFFF;

/// The three for [x], [y] and [z], whose last 32 bits alone count.
(int, int, int) drawnNumbers(int x, int y, int z) {
  int begun(int v) => (v.toUnsigned(32) * 1664525 + 1013904223) & _word;
  var (a, b, c) = (begun(x), begun(y), begun(z));
  void stirred() {
    a = (a + b * c) & _word;
    b = (b + c * a) & _word;
    c = (c + a * b) & _word;
  }

  stirred();
  a ^= a >> 16;
  b ^= b >> 16;
  c ^= c >> 16;
  stirred();
  return (a, b, c);
}
