#!/usr/bin/env python3
"""Extract one LibriSpeech test-clean utterance per speaker and a paced subset."""
import argparse
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    with tarfile.open(args.archive, "r:gz") as archive:
        files = {member.name: member for member in archive if member.isfile()}
        speakers = {}
        for name in sorted(files):
            parts = name.split("/")
            if len(parts) == 5 and parts[:2] == ["LibriSpeech", "test-clean"] and name.endswith(".trans.txt"):
                speakers.setdefault(parts[2], name)
        if len(speakers) != 40:
            sys.exit("Expected the 40 LibriSpeech test-clean speakers.")
        lines = []
        for name in speakers.values():
            with archive.extractfile(files[name]) as transcript:
                utterance, reference = transcript.readline().decode("utf-8").strip().split(" ", 1)
            if any(not part.isdecimal() for part in utterance.split("-")):
                raise ValueError("Invalid utterance identifier")
            filename = utterance + ".flac"
            audio = name.rsplit("/", 1)[0] + "/" + filename
            with archive.extractfile(files[audio]) as source, (args.output / filename).open("wb") as target:
                shutil.copyfileobj(source, target)
            wav = filename.removesuffix(".flac") + ".wav"
            subprocess.run([
                "/usr/bin/afconvert", "-f", "WAVE", "-d", "LEI16@16000",
                str(args.output / filename), str(args.output / wav),
            ], check=True)
            (args.output / filename).unlink()
            lines.append(f"{wav}\t{reference}\n")
    (args.output / "references.tsv").write_text("".join(lines))
    (args.output / "paced.tsv").write_text("".join(lines[:3]))


if __name__ == "__main__":
    main()
