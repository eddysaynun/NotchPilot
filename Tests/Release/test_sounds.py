import array
import sys
import unittest
import wave
from pathlib import Path


class SoundTests(unittest.TestCase):
    def test_notification_clips(self):
        sounds = Path(__file__).resolve().parents[2] / "Sources/NotchPilot/Sounds"
        names = {"Bell", "Drop", "Porcelain", "Pulse", "Rise", "Wood"}
        names.update(pack + event for pack in ("Pixel", "Glow")
                     for event in ("Done", "Waiting", "Failed", "Stopped", "Approval"))
        self.assertEqual({p.stem for p in sounds.glob("*.wav")}, names)
        self.assertEqual(len({p.read_bytes() for p in sounds.glob("*.wav")}), len(names))
        for name in sorted(names):
            with self.subTest(name=name), wave.open(str(sounds / f"{name}.wav")) as clip:
                self.assertEqual((clip.getnchannels(), clip.getsampwidth()), (1, 2))
                seconds = clip.getnframes() / clip.getframerate()
                self.assertTrue(0.1 < seconds < 1.5)
                frames = array.array("h", clip.readframes(clip.getnframes()))
                if sys.byteorder != "little":
                    frames.byteswap()
                self.assertEqual(len(frames), clip.getnframes())
                self.assertTrue(1000 < max(map(abs, frames)) < 32767)
                self.assertGreater(max(map(abs, frames[: clip.getframerate() // 10])), 100)
                self.assertLess(max(map(abs, frames[-100:])), 50)
