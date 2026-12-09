#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = [
#   # Same pin as make_factory_uf2.py: must read the disk format pico-vfs writes.
#   "littlefs-python==0.18.0",
# ]
# ///
"""Check that a DRUM data partition dump holds the factory sample set.

Mounts the littlefs in a dump of the data partition (read with
`picotool save -r`) and checks every factory slot file against the PCM that
make_factory_uf2.py writes for the factory sample WAVs. Other files
(sequencer state, settings) are ignored, so a used board passes as long as
its factory samples are intact.

The firmware reformats a data partition it cannot mount on boot, which
leaves a running DRUM without samples while its firmware still verifies.
This catches that.

The dump may cover only the start of the partition: reading the whole 4 MB
takes about 9 s, while the littlefs metadata in its first two blocks is
enough to see which sample files exist and how big they are. The rest is
treated as erased. A short dump is checked by file size only; when the
metadata points into the part that was not read, the check cannot decide.

Exit status: 0 all samples present (and identical, for a full dump),
1 samples missing or wrong, 2 undecided: read the full partition and retry.

Usage:
  uv run tools/check_factory_samples.py data.bin [--samples samples/factory_kit]
"""

import argparse
import pathlib
import re
import sys

from littlefs import LittleFS, LittleFSError, UserContext

from make_factory_uf2 import BLOCK_SIZE, PROG_SIZE, partition_offsets, wav_to_pcm

UNDECIDED = 2


def check(fs, wavs, full):
  """Return (missing slots, wrong slots). Raises LittleFSError when the
  metadata cannot be read."""
  missing, wrong = [], []
  for wav_path in wavs:
    slot = int(re.match(r"(\d+)", wav_path.stem).group(1))
    path = f"/{slot:02d}.pcm"
    expected = wav_to_pcm(wav_path)
    try:
      size = fs.stat(path).size
    except LittleFSError as error:
      if error.code != LittleFSError.Error.LFS_ERR_NOENT:
        raise
      missing.append(slot)
      continue
    if size != len(expected):
      wrong.append(slot)
    elif full:
      with fs.open(path, "rb") as f:
        if f.read() != expected:
          wrong.append(slot)
  return missing, wrong


def main():
  repo_root = pathlib.Path(__file__).resolve().parent.parent
  parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
  parser.add_argument("dump", help="data partition dump (.bin), from its start")
  parser.add_argument("--samples", default=str(repo_root / "samples/factory_kit"),
                      help="directory of NN_name.wav factory samples")
  parser.add_argument("--partition-table",
                      default=str(repo_root / "drum/partition_table.json"))
  args = parser.parse_args()

  _, data_size = partition_offsets(args.partition_table)[-1]
  data = pathlib.Path(args.dump).read_bytes()
  if len(data) > data_size or len(data) % BLOCK_SIZE != 0:
    print(f"Dump size {len(data)} does not fit the {data_size}-byte data partition")
    return 1
  full = len(data) == data_size

  wavs = sorted(pathlib.Path(args.samples).glob("*.wav"))
  if not wavs:
    print(f"No .wav files in {args.samples}")
    return 1

  # mount=False: the constructor's own mount formats the image on failure.
  image = bytearray(data + b"\xFF" * (data_size - len(data)))
  fs = LittleFS(context=UserContext(buffer=image), mount=False,
                block_size=BLOCK_SIZE, block_count=data_size // BLOCK_SIZE,
                prog_size=PROG_SIZE, read_size=PROG_SIZE)
  try:
    fs.mount()
    missing, wrong = check(fs, wavs, full)
  except LittleFSError as error:
    if not full:
      return UNDECIDED
    print(f"Data partition is unreadable: {error}")
    return 1

  if len(missing) == len(wavs):
    print("No factory samples at all: the data partition was likely "
          "reformatted on boot.")
  elif missing:
    print(f"Missing samples: {len(missing)} of {len(wavs)} "
          f"(slots {', '.join(map(str, missing))})")
  if wrong:
    print(f"Wrong samples: slots {', '.join(map(str, wrong))}")
  if missing or wrong:
    return 1
  print(f"All {len(wavs)} factory samples present.")
  return 0


if __name__ == "__main__":
  sys.exit(main())
