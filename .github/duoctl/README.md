# duoctl (copied in)

Folds, unfolds and rotates the iPhone Duo simulator, and takes pictures of whichever screen is showing.
The iPhone build uses it to play Crystal Invasion on both of the iPhone Duo's screens (.github/ios-test.sh).

Copied unchanged from https://github.com/skarol/duoctl at commit c6ff3e961a9858fb061907448e702d7d1617dc4a
(version 0.2.1, MIT licence, see LICENSE). It was read through before copying: it only runs Apple's own
simctl and devicectl tools, and a small helper inside the simulator that sends the hinge and rotation
events Xcode's Device Hub sends. It makes no network connections and writes no files of its own.
