#!/usr/bin/env python3
"""What mpv runs instead of yt-dlp: always anonymous, and not at all while YouTube wants to be left alone.

mpv's arguments are not passed on. Only the video is taken from them, so that no option, setting or environment of mpv
can bring in cookies or a login.
"""

import os
import signal
import subprocess
import sys

sys.dont_write_bytecode = True

from backoff import Backoff
from names import video_id

ANONYMOUS = ["--ignore-config", "--no-cookies", "--no-cookies-from-browser"]
# visionos returns direct HTTPS Opus (fmt 251) in ~1.2s with no skippable-ad hold;
# fall back to yt-dlp's default clients (with bgutil-pot when installed) if it fails.
FAST_EXTRACTOR_ARGS = "youtube:player_client=visionos;skip=hls,dash,translated_subs"
FALLBACK_EXTRACTOR_ARGS = "youtube:skip=hls,dash,translated_subs"


def command(video, extractor_args=FAST_EXTRACTOR_ARGS):
    return [os.environ.get("MUSICD_YTDLP", "yt-dlp"), *ANONYMOUS, "--no-playlist", "--no-warnings", "--no-progress",
            "--socket-timeout", "15", "--retries", "2", "--extractor-retries", "1",
            "--extractor-args", extractor_args,
            "--format", "bestaudio/best", "--dump-single-json", "--", f"https://www.youtube.com/watch?v={video}"]


def _run(video, extractor_args):
    process = subprocess.Popen(command(video, extractor_args), stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    signal.signal(signal.SIGTERM, lambda *_: (process.terminate(), sys.exit(143)))  # mpv skipped to another song
    output, errors = process.communicate()
    return process.returncode, output, errors


def main(arguments):
    video = video_id(arguments[-1]) if arguments else None
    if not video:
        print("ERROR: Only YouTube videos are played this way", file=sys.stderr)
        return 2
    backoff = Backoff(os.environ["MUSICD_BLOCK_FILE"])
    if backoff.until():
        print("ERROR: Waiting before asking YouTube again", file=sys.stderr)
        return 3
    code, output, errors = _run(video, FAST_EXTRACTOR_ARGS)
    if code != 0 and not backoff.refused(errors):
        code, output, errors = _run(video, FALLBACK_EXTRACTOR_ARGS)
    sys.stdout.write(output)
    sys.stderr.write(errors)
    if code == 0:
        backoff.worked()
    elif backoff.refused(errors):
        backoff.strike()
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
