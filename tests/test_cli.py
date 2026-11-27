"""End-to-end checks using generated images, Node.js and the MoonBit CLI."""

import os
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest
import zlib


ROOT = Path(__file__).resolve().parents[1]
SIGNATURE = bytes.fromhex("89504e470d0a1a0a")
NOTE = b"fixture-private-note"


def chunk(kind, payload):
    checksum = zlib.crc32(kind + payload)
    return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", checksum)


def sample(*, metadata=False, color=True, pixels=b"\x10\x20\x30\x80\x40\x50\x60\xff"):
    header = struct.pack(">IIBBBBB", 2, 1, 8, 6, 0, 0, 0)
    blocks = [chunk(b"IHDR", header)]
    if color:
        blocks.append(chunk(b"sRGB", b"\0"))
    if metadata:
        blocks.extend([
            chunk(b"tEXt", b"Author\0" + NOTE),
            chunk(b"zTXt", b"Comment\0\0" + zlib.compress(NOTE)),
            chunk(b"iTXt", b"Title\0\0\0en\0Title\0" + NOTE),
            chunk(b"eXIf", bytes.fromhex("49492a0008000000000000000000")),
        ])
    # This private ancillary block should survive cleaning unchanged.
    blocks.append(chunk(b"vpAg", b"fixture-v1"))
    blocks.extend([chunk(b"IDAT", zlib.compress(b"\0" + pixels)), chunk(b"IEND", b"")])
    return SIGNATURE + b"".join(blocks)


def decode_fixture(png):
    """Decode the sole scanline of the test format (filter 0, RGBA, depth 8)."""
    compressed = bytearray()
    offset = len(SIGNATURE)
    while offset < len(png):
        length = struct.unpack_from(">I", png, offset)[0]
        if png[offset + 4:offset + 8] == b"IDAT":
            compressed.extend(png[offset + 8:offset + 8 + length])
        offset += length + 12
    decoded = zlib.decompress(compressed)
    if len(decoded) != 9 or decoded[0] != 0:
        raise ValueError("unexpected scanline format")
    return decoded[1:]


class SubmissionWorkflow(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)
        self.original = self.directory / "poster source.png"
        self.candidate = self.directory / "delivery.png"
        self.original.write_bytes(sample(metadata=True))

    def cli(self, *args, success=True):
        result = subprocess.run(
            [os.environ.get("MOON_BIN", "moon"), "run", "cmd/main", "--target", "js", "--",
             *map(str, args)], cwd=ROOT, capture_output=True, timeout=60,
        )
        output = result.stdout + result.stderr
        self.assertNotIn(NOTE, output)
        self.assertEqual(result.returncode == 0, success, output.decode(errors="replace"))
        return output

    def test_strip_preserves_pixels_alpha_and_every_retained_byte(self):
        source = self.original.read_bytes()
        self.cli("strip", self.original, "-o", self.candidate)
        cleaned = self.candidate.read_bytes()
        self.assertEqual(cleaned, sample())
        self.assertEqual(decode_fixture(cleaned), decode_fixture(source))
        self.assertEqual(self.original.read_bytes(), source)
        self.cli("verify", self.original, self.candidate)

    def test_rules_have_independent_effects_and_combine(self):
        self.cli("check", self.original)
        self.cli("check", self.original, "--no-metadata", success=False)
        self.candidate.write_bytes(sample())
        bound = len(sample())
        self.cli("check", self.candidate, "--max-bytes", bound, "--size", "2x1", "--no-metadata")
        self.cli("check", self.candidate, "--max-bytes", bound - 1, success=False)
        self.cli("check", self.candidate, "--size", "1x2", success=False)
        self.cli("check", self.candidate, "--max-bytes", "-1", success=False)

    def test_verify_detects_changes_even_when_both_containers_are_valid(self):
        for alternate in [sample(color=False), sample(pixels=bytes(8)), sample(metadata=True)]:
            with self.subTest(candidate_bytes=len(alternate)):
                self.candidate.write_bytes(alternate)
                self.cli("verify", self.original, self.candidate, success=False)

    def test_invalid_input_does_not_create_a_partial_output(self):
        damaged = bytearray(sample())
        damaged[-1] ^= 1
        self.original.write_bytes(damaged)
        self.cli("strip", self.original, "-o", self.candidate, success=False)
        self.assertFalse(self.candidate.exists())

    def test_existing_input_and_output_are_never_overwritten(self):
        self.candidate.write_bytes(b"keep this draft")
        self.cli("strip", self.original, "-o", self.candidate, success=False)
        self.assertEqual(self.candidate.read_bytes(), b"keep this draft")
        self.cli("strip", self.original, "-o", self.original, success=False)
        self.assertEqual(self.original.read_bytes(), sample(metadata=True))


if __name__ == "__main__":
    unittest.main()
