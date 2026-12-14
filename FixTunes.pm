#!/usr/bin/perl -w
use strict;
use utf8;
use open   qw/:utf8/;
use Encode qw/decode encode/;
use File::Basename;
use File::Copy;
use MP3::Tag;

#
#   Converter script to preserve rhythmbox star ratings & playlists
#
#   File path naming convention:  I use the following names in
#   the internal variables/keys to identify parts of a filepath:
#
#                                                                                   extension
#                                                                                           |
#                                                              +------ Leaf ------------+ +-+
#                                                              |                        | | |
#   Path: /home/steve/Tunes/Sinister/The Carnage Ending (2012)/Sinister - Crown Of Thorns.mp3
#         |                |                                  |                             |
#         |                +------------ Stem ----------------+----------- Name ------------+
#         +----- Head -----+---------------------------- Tail ------------------------------+
#
# TODO List:
#   If no info but have a YTID, look it up
#   If still no info, fingerprint it thru musicbrainz

#         ------- Local main for testing -------
package main;

# Only continue if we're run directly
my $me  = __FILE__;
my $ran = $0;
return 1 unless $ran =~ m{/?$me$};
binmode(STDOUT, ':encoding(UTF-8)');

# Test with one file for now...
my $fnam = $ARGV[0] || die "*** Give filename\n";

my $a = FixTunes::analyze_fnam($fnam);
die "*** " . $a->{err} . "\n" if $a->{err};

# Show results  *** Use @FixTunes::ATTRS
print "Album     = <$a->{album}>\n";
print "Artist    = <$a->{artist}>\n";
print "Comment   = <$a->{comment}>\n";
print "Composer  = <$a->{composer}>\n";
print "Subalbum  = <$a->{subalbum}>\n";
print "Subtitle  = <$a->{subtitle}>\n";
print "Title     = <$a->{title}>\n";
print "Track     = <$a->{track}>\n";
print "Tracks    = <$a->{tracks}>\n";
print "YTID      = <$a->{ytid}>\n";
print "File Tail = <$a->{oldtail}>\n";
print "File Name = <$a->{oldname}>\n";
print "Extension = <$a->{oldextn}>\n";

$a->{newextn} = $a->{oldextn};
$a->{newhead} = '/somehead';
$a->{newname} = build_newpath($a);
if ($fnam eq $a->{newtail}) {
    print "No name change\n";
}
else {
    print "Would rename\n" . "  from '$fnam'\n" . "    to '$a->{newtail}'\n";
}
exit 0;

#                       ------- o -------
package FixTunes;

use Const::Fast;

BEGIN {
    const our @EXTS => qw/mp3 m4a ogg wav/;
    const our @ATTRS => qw/
        err
        _album
        _artist
        _comment
        _genre
        _title
        _track
        _year
        oldpath
        oldtail
        oldname
        oldextn
        album
        artist
        comment
        composer
        genre
        sequence
        subalbum
        subtitle
        title
        track
        tracks
        year
        ytid
        /;
}

sub analyze {
    my $oldpath   = shift;    # Full path to file, eg /home/alice/Music/Motörhead/1916.mp3
    my $oldtail   = shift;    # Portion relative to the library head, eg Motörhead/1916.mp3
    my ($oldname) = File::Basename::fileparse($oldtail);

    # Partial analysis
    my $f = analyze_fnam($oldtail);
    my $m = analyze_metadata($oldpath);
    return {
        err     => "Unrecognized",
        oldpath => $oldpath,
        oldtail => $oldtail,
        oldname => $oldname,
        newtail => "Unrecognized/$oldname",    #***TEMP
        newname => $oldname,                   #***TEMP
        }
        if $f->{err} || $m->{err};

    # Merge the partial analyses
    my $d = {                                  # d = numeric defaults
        track  => 0,
        tracks => 0,
        year   => 0,
    };
    my $a = {
        oldpath => $oldpath,
        oldtail => $oldtail,
        oldname => $oldname,
    };
    foreach my $attr (@FixTunes::ATTRS) {
        $a->{$attr} = $m->{$attr} || $f->{$attr} || $d->{$attr} // q{};
    }

    # Fix dumb stuff
    dumb_stuff($a);

    # Build new name with this format: A/B (Y)/A - T (S).x
    # *** TEMP - this doesn't belong here, should be in the caller,
    #   using some pattern string to construct it
    $a->{newextn} = $a->{oldextn};
    my $newname = $a->{artist};
    $newname .= " - ";
    $newname .= $a->{title};
    $newname .= " ($a->{subtitle})" if $a->{subtitle};
    $newname .= '.' . $a->{newextn};
    $a->{newname} = $newname;

    my $newtail = $a->{artist};
    $newtail .= '/';
    $newtail .= $a->{album};
    $newtail .= " ($a->{year})" if $a->{year};
    $newtail .= '/';
    $newtail .= $newname;
    $a->{newtail} = $newtail;

    return $a;
}

sub analyze_fnam {
    my $tail     = shift;    # $tail is relative to the source library
    my $err      = q{};
    my $doubt    = q{};
    my $extn     = q{};
    my $artist   = q{};
    my $title    = q{};
    my $subtitle = q{};
    my $album    = q{};
    my $subalb   = q{};
    my $seq      = 0;
    my $track    = 0;
    my $year     = 0;

    # Split the path
    my ($fnam, $stem) = ::fileparse($tail);    # Extension handled specially below
    $stem = q{} if $stem eq "./";
    my @dirs = split('/', $stem);

    # If a path, it MUST be given relative to the top of the library.
    #   For example, if the full file path is
    #     /home/alice/Music/The Doors — An American Prayer (1978)/22. Bird of Prey (bonus).mp3
    #   then we should be given just
    #                       The Doors — An American Prayer (1978)/22. Bird of Prey (bonus).mp3
    # without the .../Music/ part.  Other functions in this utility will do that for us,
    # but not here.
    if (@dirs == 0) {

        # No path
    }
    elsif (@dirs == 1) {

        # Warning: these patterns will break after the year 2099 ;^)
        if ($dirs[-1]
            =~ m{\s*(?<artist>.+?)\s*—\s*(?<album>.+?)\s+[\(\[](?<year>19\d\d|20\d\d)[\)\]]$}
            || $dirs[-1]
            =~ m{\s*(?<artist>.+?)\s*--\s*(?<album>.+?)\s+[\(\[](?<year>19\d\d|20\d\d)[\)\]]$}
            || $dirs[-1]
            =~ m{\s*(?<artist>.+?)\s+\-\s+(?<album>.+?)\s+[\(\[](?<year>19\d\d|20\d\d)[\)\]]$})
        {
            $artist = $+{artist};
            $album  = $+{album};
            $year   = int($+{year});
        }
        elsif ($dirs[-1] =~ m{\s*(?<artist>.+?)\s*—\s*(?<album>.+?)\s*$}
            || $dirs[-1] =~ m{\s*(?<artist>.+?)\s*--\s*(?<album>.+?)\s*$}
            || $dirs[-1] =~ m{\s*(?<artist>.+?)\s+\-\s+(?<album>.+?)\s*$})
        {
            $artist = $+{artist};
            $album  = $+{album};
        }
        else {
            $artist = $dirs[-1];
        }
    }
    else {
        # two or more
        $artist = $dirs[-2];
        $album  = $dirs[-1];
        if ($album =~ s{\s+[\(\[](19\d\d|20\d\d)[\)\]]\s*$}{}) {
            $year = $1;
        }
    }

    # Fixup and extract extension
    foreach my $ex (@FixTunes::EXTS) {

        # Remove multiple extensiones
        while ($fnam =~ s{\.$ex\.$ex$}{.$ex}i) { }

        # Correct the case of the extension
        $fnam =~ s{\.$ex$}{.$ex}i;

        # Is this the extension used?
        if ($fnam =~ m{\.$ex$}) {
            $extn = $ex;
            last;
        }
    }

    return {err => "No recognized tunes extension"} unless $extn;

    # Leading sequence number? 3+ digits. Ex: "026 - Abba - Ring Ring.mp3"
    if ($fnam =~ s/^(\d\d\d)(\s?)-\g{-1}//) {$seq = int($1)}

    # Leading track number?  2 digits.  Take the last if there's multiple
    while ($fnam =~ s/^(\d\d)(\s?)-\g{-1}// || $fnam =~ s/^(\d\d)\.(\s?)//) {$track = int($1)}

    # YouTube ID?  Extract and remove
    my $ytid
        = $fnam =~ s/\s\[([a-zA-Z0-9_-]{11})\]\.$extn$/.$extn/     ? $1
        : $fnam =~ s/([^\s])-([a-zA-Z0-9_-]{11})\.$extn$/$1.$extn/ ? $2
        :                                                            '';

    # Nospace delimiting:
    # if no spaces in the name, but there are underscores and dashes,
    # like this: "rachel_portman-suite.mp3"
    # then convert the dash to space-dash-space
    #  and the underscore to a single space
    #  resulting in this: "rachel portman - suite.mp3"
    if (($fnam !~ m{\s}) && ($fnam =~ m{_}) && ($fnam =~ m{-})) {
        $fnam =~ s{-}{ - }mg;
        $fnam =~ s{_}{ }mg;
    }

    # Delimiters
    my $prefer = "a-b-t";                # Prefer artist-title-album
    $fnam =~ s{\s_\s}{ - }mg;            # Underscore to space-dash-space
    $fnam =~ s{\s?\|\s?}{ - }mg;         # Pipe to space-dash-space
    $fnam =~ s{\s?\｜\s?}{ - }mg;         # utf-8 vbar to space-dash-space
    $fnam =~ s{\s–\s}{ - }mg;            # utf-8 en-dash (–) to ascii space-dash-space ( - )
    $fnam =~ s{\s?—\s?}{ - }mg;          # utf-8 em-dash (—) to ascii space-dash-space ( - )
    if ($fnam =~ s{\s*：\s*}{ - }mg) {    # utf-8 colon (：) to ascii space-dash-space ( - )
        $prefer = "t-b-a";               # ... and prefer title-album-artist interpretation
    }
    while ($fnam =~ s{\s\s}{ }) { };     # Double spaces to single

    # Parts
    my $leaf = $fnam;
    $leaf =~ s{\.$extn}{};               # Remove extension

    # (this regex matches a space-dash-space that's NOT inside parenthesis)
    my $re    = qr{\s-(?!(?:[^()]|\([^\)]*\))*\))\s};
    my @parts = split($re, $leaf, 3);
    if (@parts == 1) {
        $title = $parts[0];

        # Is it "title (artist)" format?
        # But not if "title (from album)" format
        if ($title =~ s{\s\((?!from)(.+?)\)\s*$}{}ix) {$artist = $1;}

        # If one part and it has OST (original sound track) in the middle,
        # then we'll treat it as album - title format
        if ($title =~ s{(.+?\sOST)\s+(?!\-)(.+?)\s*$}{$2}x) {
            $album = $1;
        }
    }
    elsif (@parts == 2) {

        #<<<
        # This is ambiguous - how do we know?
        #   Most times its artist - title,
        #     ex: Blue Swede - Hooked On A Feeling
        #   othertimes its title - album,
        #     ex: Boogie Woogie Bugle Boy - Wartime Radio Revue
        # One rare clue:  If part 0 contains \(.+?\) at the end,
        #   then it may be title - album
        #   But sometimes that's wrong too!
        #     ex: 00 - Pentatonix： It's the Most Wonderful Time of the Year (studio live) [ohzX3ZS5Xtw].mp3.mp3
        #>>>
        if ($parts[0] =~ m{\s\(.+?\)$}) {
            $title = $parts[0];
            $album = $parts[1];
        }
        else {
            $artist = $parts[0];
            $title  = $parts[1];
        }
        $doubt = "2part";
    }
    elsif (@parts == 3) {

        #<<<
        # artist - album - title format
        # Sometimes, tho, it's title : album - artist
        #   ex: 00 - Ori and the Will of the Wisps： Original Soundtrack (Full Album) - Gareth Coker [eCbyqm9jcBA].mp3.mp3
        #   so we go by the $prefer setting
        #>>>
        if ($prefer eq "t-b-a") {
            $title  = $parts[0];
            $album  = $parts[1];
            $artist = $parts[2];
        }
        else {
            $artist = $parts[0];
            $album  = $parts[1];
            $title  = $parts[2];
        }
    }

    # Cleanups
    my $f = {
        err      => $err,
        oldtail  => $tail,
        oldextn  => $extn,
        album    => $album,
        artist   => $artist,
        comment  => q{},
        composer => q{},
        genre    => q{},
        sequence => $seq,
        subalbum => q{},
        subtitle => $subtitle,
        title    => $title,
        track    => $track,
        tracks   => 0,
        year     => $year,
        ytid     => $ytid,
    };
    common_munge($f);

    # Return results
    return $f;
}

# Look at the tags
sub analyze_metadata {
    my $path   = shift;
    my $tracks = 0;
    my $mp3    = MP3::Tag->new($path);
    return {err => "Cannot probe metadata: $?"} unless $mp3;
    $mp3->config(autoinfo => "ParseData", "ID3v2", "ID3v1", "LastResort")
        ; # Default: ParseData, ID3v2, ID3v1, ImageExifTool, CDDB_File, Inf, Cue, ImageSize, filename, LastResort
    my ($title, $track, $artist, $album, $comment, $year, $genre) = $mp3->autoinfo();
    my $oldtrack = $track;
    ($track, $tracks) = parse_tracks($track) if $track;

    # Fields with underscore are "original" tag values,
    #   so we can tell if they're changed, and we need to update the tag.
    my $m = {
        err      => q{},
        oldpath  => $path,
        oldextn  => q{},
        _album   => $album,
        _artist  => $artist,
        _comment => $comment,
        _genre   => $genre,
        _title   => $title,
        _track   => $oldtrack,
        _year    => $year,
        album    => $album,
        artist   => $artist,
        comment  => $comment,
        composer => q{},
        genre    => $genre,
        sequence => 0,
        subalbum => q{},
        subtitle => q{},
        title    => $title,
        track    => $track,
        tracks   => $tracks,
        year     => $year,
        ytid     => q{},
    };
    common_munge($m);
    return $m;
}

# Returns the newpath given a template.
#   Default template is %R/%a/%l%Y/%a - %t.%e
#   SHOULD set {newhead} and {newextn} before calling.
#
#     % => literal '%'
#     t => title
#     i => subtitle
#     a => artist
#     A => "artist - " or blank if unknown
#     l => album
#     L => " - album" or blank if unknown
#     b => subalbum
#     y => year
#     Y => " (year)" or blank if none
#     g => genre
#     c => comment
#     n => track (just the first number if n/m)
#     e => extension without the leading dot eg "mp3"
#     H => head of library (eg /home/alice/Music)
#
sub build_newpath {
    my $a        = shift;
    my $template = shift || '%H/%a/%l%Y/%A%t.%e';

    # If any of the *values* have %-escapes in them,
    # we must prevent these replacement values from
    # getting altered themselves.
    # We do this by double-%-ing them; which will get
    # put back at the last step below.
    my $title    = $a->{title}    || '<Untitled>';
    my $subtitle = $a->{subtitle} || q{};
    my $artist   = $a->{artist}   || '<Unknown>';
    my $album    = $a->{album}    || '<No-Album>';
    my $subalbum = $a->{subalbum} || q{};
    my $year     = $a->{year}     || 0;
    my $genre    = $a->{genre}    || q{};
    my $comment  = $a->{comment}  || q{};
    my $track    = $a->{track}    || 0;
    my $extn     = $a->{newextn} // $a->{oldextn} // '.zzz';    # Can be blank extension
    my $newhead  = $a->{newhead} || q{SOMEHEAD};
    $title    =~ s{\%}{\%\%}g;
    $subtitle =~ s{\%}{\%\%}g;
    $artist   =~ s{\%}{\%\%}g;
    $album    =~ s{\%}{\%\%}g;
    $subalbum =~ s{\%}{\%\%}g;
    $year     =~ s{\%}{\%\%}g;
    $genre    =~ s{\%}{\%\%}g;
    $comment  =~ s{\%}{\%\%}g;
    $track    =~ s{\%}{\%\%}g;
    $extn     =~ s{\%}{\%\%}g;
    $newhead  =~ s{\%}{\%\%}g;

    # Do token replacements in the template
    my $newpath = $template;
    $newpath                =~ s{\%t}{$title}g;
    $newpath                =~ s{\%i}{$subtitle}g;
    $newpath                =~ s{\%a}{$artist}g;
    $a->{artist} ? $newpath =~ s{\%A}{$artist - }g : $newpath =~ s{\%A}{}g;
    $newpath                =~ s{\%l}{$album}g;
    $a->{album} ? $newpath  =~ s{\%L}{ - $album}g  : $newpath =~ s{\%L}{}g;
    $newpath                =~ s{\%b}{$subalbum}g;
    $year ? $newpath =~ s{\%y}{$year}g      : $newpath =~ s{\%y}{0000}g;
    $year ? $newpath =~ s{\%Y}{ \($year\)}g : $newpath =~ s{\%Y}{}g;
    $newpath =~ s{\%g}{$genre}g;
    $newpath =~ s{\%c}{$comment}g;
    $newpath =~ s{\%n}{$track}g;
    $newpath =~ s{\%e}{$extn}g;
    $newpath =~ s{\%H}{$newhead}g;
    $newpath =~ s{\%\%}{\%}g;        # Do after all token replacements
    $newpath =~ s{//}{/}g;           # Fix double slashes

    # Update values
    $a->{newpath} = $newpath;
    $a->{newtail} = $newpath;
    $a->{newtail} = $1 if $template =~ m{\%H} && $newpath =~ m{^\Q$newhead\E/(.+)$};
    $a->{newname} = $1 if $newpath =~ m{/?([^/]+)$};
    $a->{newextn} = $1 if $newpath =~ m{\.([^\.]+)$};

    # Done
    return $newpath;
}

# Cleanup and adjust attributes common to all methods.
#   Applies fixes in-place to the hashref values.
sub common_munge {
    my $a = shift;

    # Artist - remove "featuring..." etc
    if (   ($a->{artist} =~ s{\s+((feat\.?|featuring)\s.+?$)}{}i)
        || ($a->{artist} =~ s{\s+((with\s)?vocals\sby\s.+?)}{}i))
    {
        $a->{comment} .= " - " if $a->{comment};
        $a->{comment} .= $1;
    }

    # Blank out "Unknown Artist"
    if ($a->{artist} =~ m{^Unknown(\s+Artist)?$}i) {
        $a->{artist} = q{};    # We'll put in a default later
    }

    # Parse "title (from 'album')"
    if (  !$a->{album}
        && $a->{title} =~ s{\s\(From '(.+?)'\)$}{}i)
    {
        $a->{album} = $1;
    }

    # Parse 'title --- subtitle' format.
    #   We encode in this format when storing back the tag
    if ($a->{title} =~ s{^\s*(.+?)\s+---\s+(.+?)\s*$}{$1}) {
        $a->{subtitle} .= $2;
    }

    # Parse "title (subtitle)" and cleanup
    if ($a->{title} =~ s{\s\((.+?)\)$}{}) {
        $a->{subtitle} = $1;
    }
    $a->{subtitle} = q{} if lc($a->{subtitle}) eq "audio";
    $a->{subtitle} = q{} if $a->{subtitle} =~ m{\saudio$}i;
    $a->{subtitle} = q{} if lc($a->{subtitle}) eq "video";
    $a->{subtitle} = q{} if $a->{subtitle} =~ m{\svideo$}i;

    # Parse 'album --- subalbum' format.
    #   We encode in this format when storing back the tag
    if ($a->{album} =~ s{^\s*(.+?)\s+---\s+(.+?)\s*$}{$1}) {
        $a->{subalbum} .= $2;
    }

    # Extract Publishing House Label strings from album
    # Examples:
    #   [1988 EMI CDP 7 46733 2] Germany
    #   [1987 Polygram 824 151-2 M-1] USA
    #   [1985 EMI CDP 7 46025 2] Japan
    #   [1987 Brain 825 739-2] Germany
    #   [1987 Polydor 825 090-2] Germany
    #   [1987 Brain 825 739-2] Germany
    #   [1983 Mercury ‎814 297-2 M-1] USA
    #   [1987 Polygram 824 146-2 M-1] Germany
    #   [2004 Steamhammer SPV 085-69532 CD] Germany
    #   [1989 Mercury PPD-8011] Japan
    #   [1989 Reprise 7599-26074-2] Germany
    # These are exceptions to the format, they're not caught here
    #   .32VD-1122.Japan
    #   [Japan 1st Press,32DP 453,CBS-SONY Inc)
    if ($a->{album} =~ s{\s(\[(18|19|20)\d\d\s+\w+(\s+[\w\d\-]+)+\]\s+\w+)}{}i) {
        $a->{comment} .= " - " if $a->{comment};
        $a->{comment} .= $1;
    }

    # Extract common subalbum strings
    if ($a->{album} =~ s{[\s\-]+((The\s)?Original (Motion Picture|Movie) Sound\s?Track)}{}i) {
        $a->{subalbum} .= " - " if $a->{subalbum};
        $a->{subalbum} .= $1;
    }

    # Extract subalbum if in ()'s or []'s
    while ($a->{album} =~ s{\s*[\(\[](.+?)[\)\]]\s*}{}g) {
        $a->{subalbum} .= " - " if $a->{subalbum};
        $a->{subalbum} .= $1;
    }

    # Trim, Remove quotes, translate slashes
    foreach my $attr (qw/album subalbum artist composer title subtitle/) {
        $a->{$attr} =~ s{^[\s\-]*(.+?)[\s\-]*$}{$1};   # Trim leading and trailing spaces and dashes
        $a->{$attr} =~ s{^''(.+?)''$}{$1};             # Remove ''double single'' quotes
        $a->{$attr} =~ s{^'(.+?)'$}{$1};               # Remove single quotes
        $a->{$attr} =~ s{^"(.+?)"$}{$1};               # Remove double quotes
        $a->{$attr} =~ y{/}{-};                        # Might be used in a filename
    }

    # If the album begins with the artist and a delimiter, remove it
    $a->{album} =~ s{\Q$a->{artist}\E\s*[:*|-]\s*}{}i;

    # Track prefix in title?
    if ($a->{title} =~ s{^(\d\d)\s+}{}) {    # this removes it
        ($a->{track}, $a->{tracks}) = parse_tracks($1)
            unless $a->{track};              # Unless we already read the track from the metatag
    }

    # Extension in title?  If so, remove it
    foreach my $extn (@FixTunes::EXTS) {
        $a->{title} =~ s{\.$extn$}{}i;
    }

    # If the year is prior to 1857, it's bogus
    $a->{year} = 0
        if $a->{year} && "$a->{year}" lt "1857"; # Do string compare on year!

    # YTID in comment?  Copy it but leave it there
    #   ***TODO: Reconcile with format m{YTID:\s$a->{ytid}\s};
    #   Also, GUIDs incorrectly match: {18e62602-2687-450a-8222-6fa9cf756a58}
    #     results in: YTID: -2687-450a-  {18e62602-2687-450a-8222-6fa9cf756a58}
    if (  !$a->{ytid}
        && $a->{comment} =~ m{\b([a-zA-Z0-9_-]{11})\b}i)
    {
        $a->{ytid} = $1;
    }

    # Title-casing
    $a->{artist}   = title_case($a->{artist});
    $a->{title}    = title_case($a->{title});
    $a->{subtitle} = title_case($a->{subtitle});
    $a->{album}    = title_case($a->{album});
    $a->{subalbum} = title_case($a->{subalbum});

    return $a;
}

# Convert an audio file using ffmpeg, including metadata tags.
# Returns the error if any:  '' on success, else the error string
sub convert_file {
    my $src = shift;
    my $dst = shift;
    return "Only conversions to .mp3 are supported"
        unless $dst =~ m{\.mp3$}i;

    # Encode UTF-8 for the shell & file system
    my $src8 = Encode::encode('UTF-8', $src);
    my $dst8 = Encode::encode('UTF-8', $dst);

    # Do the copy-conversion (original file is left as-is)
    my $cmd
        = "ffmpeg " . " -i "
        . shell_safe_filename($src8)
        . " -c:a libmp3lame -q:a 1 -ar 44100 -map_metadata 0 -map_metadata 0:s:0 -id3v2_version 3"
        . " -vn -y "
        . shell_safe_filename($dst8);
    my $out = qx($cmd 2>&1);
    if ($? == -1) {
        return "Cannot execute `$cmd`: $!\n";
    }
    elsif ($? & 127) {
        return sprintf "Conversion `%s`died with signal %d %s coredump\n",
            $cmd, ($? & 127), ($? & 128) ? 'with' : 'without';
    }
    elsif ($? >> 8) {
        return sprintf "Conversion `%s` has xstat %d\n", $cmd, $? >> 8;
    }

    return q{};
}

# Copy a file from old to new; returns the error string else q{} on success
sub copy_file {
    my $oldpath  = shift;                               # Would be already encoded
    my $newpath  = shift;
    my $newpath8 = Encode::encode('UTF-8', $newpath);
    if (!File::Copy::copy($oldpath, $newpath8)) {
        return "Cannot copy file: $!";
    }
    return q{};
}

# Fix  dumb things in my library
sub dumb_stuff {
    my $a = shift;

    $a->{artist} =~ y{_}{&};                         # Underscore in artist is usually the ampersand
    $a->{artist} =~ s{BON JOVI}{Bon Jovi};           # Fix case
    $a->{artist} =~ s{Lady GaGa}{Lady Gaga};         # Fix case
    $a->{artist} =~ s{Mettallica}{Metallica};        # Fix spelling
    $a->{artist} =~ s{John Micheal}{John Michael};   # Fix spelling
    $a->{artist} =~ s{Jeff Beck.*}{Jeff Beck};       # Fix trailing messed up characters for all
    $a->{title}  =~ s{(J)ig\s*\-\s*Saw}{$1igsaw}ig;  # Jigsaw is not hyphenated
    $a->{title}  =~ s{\`}{'}g;                       # Reverse tic is usually forward apostrophe
    $a->{title}  =~ s{\b(d)ont'}{$1on't}ig;          # Dont' to Don't
    $a->{subtitle} =~ s{\b(d)ont'}{$1on't}ig;                  # Dont' to Don't
    $a->{subtitle} =~ s{bonus track}{Bonus Track}ig;           # Consistent case
    $a->{album}    =~ s{Les Mis<E9>rables}{Les Misérables};    # Restore proper French char

    if ($a->{album} =~ m{Les Misérables}i) {
        $a->{artist}   = "Alain Boublil";
        $a->{composer} = "Claude‐Michel Schönberg";
        $a->{year}     = 1986;
    }

    if ($a->{artist} =~ m{^Yngwie\s}) {
        $a->{artist} = "Yngwie Malmsteen";
    }
    
    # These were tagged backwards
    if ($a->{album} =~ m{james horner}i
      && $a->{title} =~ m{perfect storm}i) {
      my $title = $a->{artist};
      my $artist = $a->{album};
      my $album = $a->{title};
      $a->{artist} = $artist;
      $a->{album} = $album;
      $a->{title} = $title;
    }
}

# Parses a track number as "3" or "3/14", where the latter includes the total tracks
sub parse_tracks {
    my $str = shift;
    if ($str =~ m{(\d+)/(\d+)}) {
        return (int($1), int($2));
    }
    if ($str =~ m{^\d+$}) {
        return (int($str), 0);
    }
    return (0, 0);
}

# Set metadata tags to match
#   $a->{newpath} must exist in the hash
#   Sets and returns $a->{err}, blank/false on success
sub set_tags {
    my $a = shift;

    # Check that newpath is set
    return $a->{err} = "Must provide 'newpath' to fix tags"
        if !$a->{newpath};

    # Setup tags how we want them
    my $w = {};
    $w->{album} = $a->{album};
    $w->{album} .= " --- $a->{subalbum}" if $a->{subalbum};
    $w->{artist} = $a->{artist} || $a->{composer};
    $w->{title}  = $a->{title};
    $w->{title} .= " --- $a->{subtitle}" if $a->{subtitle};
    $w->{year}    = $a->{year} || q{};                  # Don't set "0" as year
    $w->{genre}   = $a->{genre};
    $w->{comment} = $a->{comment};
    $w->{comment} = "YTID: $a->{ytid}  $a->{comment}"
        if $a->{ytid} && $a->{comment} !~ m{YTID:\s$a->{ytid}\s};
    $w->{track} = $a->{track} || q{};                   # Don't set "0" as the track number
    $w->{track} .= "/$a->{tracks}" if $a->{track} && $a->{tracks};

    # Update any changed tags
    my $tags = {};
    foreach my $attr (qw/album artist comment genre title track year/) {
        if ($w->{$attr} ne $a->{"_$attr"}) {
            $tags->{$attr} = $w->{$attr};
        }
    }
    if (keys %$tags) {
        my $newpath8 = Encode::encode('UTF-8', $a->{newpath});
        my $mp3      = MP3::Tag->new($newpath8);
        return $a->{err} = "Cannot open to re-tag" if !$mp3;
        $mp3->config(write_v24 => 1);
        return $a->{err} = "Tags not writeable" if !$mp3->can_write();
        eval {$mp3->update_tags($tags);};
        return $a->{err} = "Tag update fail: $@" if $@;
    }

    return q{};
}

# Make the filename safe for use on a bash/sh/csh etc shell
sub shell_safe_filename {
    my $fnam = shift || q{};
    $fnam =~ s{'}{'"'"'}mg;    # Ugly but works
    return "'$fnam'";
}

# Convert a string to Title Case
#   Mostly per Chicago Manual of Style, but it doesn't have a full list of prepositions
sub title_case {
    my $str   = shift;
    my @words = split /\s+/, $str;
    return q{} unless @words;

    @words = map {$_ eq uc($_) ? $_ : lc($_) =~ /^(and|but|for|nor|the|a|an|of|on|in|with)$/i ? lc($_) : ucfirst(lc($_))} @words;

    # Title-case first and last words only if lowercase
    $words[0]  = ucfirst lc $words[0]  if $words[0] eq lc $words[0];
    $words[-1] = ucfirst lc $words[-1] if $words[-1] eq lc $words[-1];

    return join ' ', @words;
}

1;

__END__

*** It may work better to build a bunch of pattern-match regex's,
*** which can include path names too.  
*** Use named groups too for the captures.  
***   Think about this...

Funky file names I've come across:

Order of parts interpreted wrong, and album name contains an artist prefix:
  Music/Dee Snider — Widowmaker: Blood And Bullets (1992)/07. Blood And Bullets (Pissin' Against The Wind).mp3
  
No delimiter, can we presume OST should have a delimiter after it?
  00 - The Dark Knight OST A Little Push-9JLzndpY8RI.mp3.mp3

Weird utf-8 double quote, just the one - is this just an error name?
  00 - Animals United - ＂Animal's Paradise - David Newman.mp3.mp3
  
Note the utf-8 double quotes:
  00 - Orquesta Sinfónica de Euskadi - Ya Me Hago Cargo Yo (from ＂El mal ajeno＂ OST) [h2i9yEA3mYI].mp3.mp3

Utf-8 colon-space delmiter in 'album [subalbum]: title (track) [YTID]' format
  00 - Flicka Soundtrack [Scores]： Main Title (01) [G2aAf1aFG_w].mp3.mp3
  
mid-dot delimiter:
  00 - Legends of the Fall • The Ludlows • James Horner-2Iio8QmZY8A.mp3.mp3
  00 - Kim Wilde - Kids In America (1981) • TopPop-8BYKpQ_6GbM.mp3.mp3

Single quotes around title, underscore delim, tight YTID
  00 - 'Fire On The Mountain' _ Bluegrass Cover On An Incredible Thompson Guitar!-cfm0Hb25VN4.mp3.mp3


***
*** Other problem files:
***
Bad tags?
becomes <Katy Perry - Last Friday Night (Almighty Mix Show Edit)/Last Friday Night/Katy Perry - Last Friday Night (Almighty Mix Show Edit) - Katy Perry - Last Friday Night (almighty Mix Show Edit).mp3


