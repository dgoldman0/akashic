\ Signed little-endian audio samples in integer PCM units.
PROVIDED akashic-pcm16
: PCM16-LE@ ( address -- sample ) W@ 32768 XOR 32768 - ;
