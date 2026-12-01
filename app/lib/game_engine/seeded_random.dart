/// SplitMix64, bit-identical to SortLab.Engine.SeededRandom on the server.
///
/// Dart native ints are 64-bit two's complement and wrap on overflow, so the
/// arithmetic matches C# `ulong`. Use `>>>` (logical shift) to match unsigned shifts.
class SeededRandom {
  SeededRandom(int seed) : _state = seed;

  int _state;

  static const int _gamma = 0x9E3779B97F4A7C15;
  static const int _m1 = 0xBF58476D1CE4E5B9;
  static const int _m2 = 0x94D049BB133111EB;

  int nextUInt64() {
    _state += _gamma;
    var z = _state;
    z = (z ^ (z >>> 30)) * _m1;
    z = (z ^ (z >>> 27)) * _m2;
    return z ^ (z >>> 31);
  }

  /// Uniform integer in [0, maxExclusive), using unsigned modulo like the server.
  int nextInt(int maxExclusive) {
    final x = nextUInt64();
    if (x >= 0) return x % maxExclusive;
    return (BigInt.from(x).toUnsigned(64) % BigInt.from(maxExclusive)).toInt();
  }
}
