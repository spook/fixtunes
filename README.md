# fixtunes

Perl tools for cleaning up a music library: consistent tags, consistent
file and folder names, and duplicates removed.

## The tools

**`fixtunes`** — corrects the file names, folder layout and ID3 tags of a
library in place or into a new tree. It reads the existing tags, fills gaps
from the file name and path, and renames to a pattern.

```bash
fixtunes -t ~/Music ~/SortedMusic     # test mode: report only, write a YAML log
fixtunes -m ~/Music ~/SortedMusic     # move the files into the new layout
```

**`tuneup`** — builds a new, de-duplicated library by copying from one or
more old ones. It is a pipeline of commands: `catalog`, `parse`, `lookup`
(MusicBrainz and YouTube metadata), `plan`, `apply`, `rhythmbox` (writes
a Rhythmbox database and playlists for the new library) and `verify`.
Sources are never modified. See `tuneup --help`.

**`ft-hash`** — prints an MD5 hash of each file's audio only, skipping the
tags, so two copies that differ only in their tags hash the same. `tuneup`
uses it to find duplicates.

`FixTunes.pm` and `TuneUp.pm` hold the shared code, so both tools name files
and capitalize titles the same way.

## Naming

The default layout:

```
Album Artist/Album (Year)/Album Artist - Title.mp3
Artist/Singles/Artist - Title.mp3
Compilations/Album (Year)/Track Artist - Title.mp3
```

- Titles and albums use Chicago Manual of Style title case.
- A subtitle such as "(Live)" stays in the tags and goes in the file name
  only when two files in a folder would otherwise share a name.
- On a compilation, the file is named for the track's artist: two names as
  "A and B", three or more as the first name only.

The `fixtunes` pattern and most of these choices are options; see
`fixtunes --help`.

## Requirements

Perl 5.36 or later, plus `MP3::Tag`, `JSON::XS`, `Const::Fast` and
`URI::Escape` from CPAN. `ffmpeg` converts to MP3; `tuneup catalog` reads
`exiftool` JSON dumps.

## Tests

```bash
prove -I. t/
```

## License

MIT; see [LICENSE](LICENSE).
