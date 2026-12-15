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
`URI::Escape` from CPAN (Debian: `libmp3-tag-perl libjson-xs-perl
libconst-fast-perl liburi-perl`). `ffmpeg` converts to MP3; `tuneup catalog`
reads `exiftool` JSON dumps.

## Build

Everything is driven by `./build` (Perl). `./build help` lists the commands.

```bash
./build test       # syntax check and run the test suite
./build man        # man pages into dist/man
./build deb        # dist/fixtunes_VERSION_all.deb   (needs dpkg-deb, fakeroot)
./build rpm        # dist/*.rpm                      (needs rpmbuild)
./build tarball    # dist/fixtunes-VERSION.tar.gz from committed files
./build all        # test, man, deb, and rpm if rpmbuild is installed
```

The version is in the `VERSION` file. Package metadata is under `packaging/`,
and the `ft-hash` man page source is `man/ft-hash.pod`; the other man pages
are generated from the POD in `fixtunes` and `tuneup`. The RPM spec has not
been built on a Fedora/RHEL system yet.

## Install

Debian/Ubuntu:

```bash
sudo apt install ./dist/fixtunes_0.1.0_all.deb
```

Fedora/RHEL:

```bash
sudo dnf install ./dist/fixtunes-0.1.0-1.noarch.rpm
```

From a checkout, without a package (default prefix `/usr/local`):

```bash
sudo ./build install
sudo PREFIX=/usr PERLLIB=/usr/share/perl5 ./build install   # to choose locations
```

Or run the tools straight from the checkout; they find `FixTunes.pm` and
`TuneUp.pm` beside themselves. The packages put the commands in `/usr/bin`,
the modules in the system Perl library and the man pages in `man1`.

## Usage

Always try a test run first. It changes nothing and writes a dated YAML
log of what would happen:

```bash
fixtunes -t ~/Music ~/SortedMusic
```

Then copy into a new tree, or move (`-m`), converting non-MP3 files with `-c`:

```bash
fixtunes ~/Music ~/SortedMusic
fixtunes -m -c ~/Music ~/SortedMusic
```

Rebuilding a de-duplicated library with `tuneup` goes step by step, and the
sources are never modified (set `TUNEUP_MUSIC` to change the working folder,
default `~/Music`):

```bash
tuneup catalog && tuneup parse && tuneup lookup
tuneup plan && tuneup apply && tuneup verify
```

Documentation: `man fixtunes`, `man tuneup`, `man ft-hash`, or the `--help`
option of each.

## Tests

```bash
prove -I. t/
```

## License

MIT; see [LICENSE](LICENSE).
