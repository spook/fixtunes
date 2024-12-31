#!/usr/bin/perl -w
use strict;
use utf8;
use open qw(:utf8);
use File::Basename;
use MP3::Tag;

#         ------- Local main for testing -------
package main;

# Only continue if we're run directly
my $me  = __FILE__;
my $ran = $0;
return 1 unless $ran =~ m{/?$me$};
binmode(STDOUT, ':encoding(UTF-8)');

# Test with one file for now...
my $fnam = $ARGV[0] || die "*** Give filename\n";

my $ret = FixTunes::analyze_fnam($fnam);
die "*** " . $ret->{err} . "\n" if $ret->{err};

# Show results
my $out    = $ret->{out}    || q{};
my $artist = $ret->{artist} || q{};
my $title  = $ret->{title}  || q{};
my $subttl = $ret->{subttl} || q{};
my $album  = $ret->{album}  || q{};
my $suf    = $ret->{suf}    || q{};
my $track  = $ret->{track}  || q{};
my $ytid   = $ret->{ytid}   || q{};
print "Artist = <$artist>\n";
print "Title  = <$title>\n";
print "Subttl = <$subttl>\n";
print "Album  = <$album>\n";
print "YT ID  = <$ytid>\n";
print "Track  = <$track>\n";
print "Suffix = <$suf>\n";

if ($fnam eq $out) {
    print "No name change\n";
}
else {
    print "Would rename\n" . "  from '$fnam'\n" . "    to '$out'\n";
}
exit 0;

#                       ------- o -------
package FixTunes;

use Const::Fast;
BEGIN {
const our @SUFS => qw/mp3 m4a wav/;
print "Set SUFS\n";
}

# Cleanup and adjust attributes common to all methods.
#   Applies fixes in-place to the hashref values.
sub common_munge {
    my $a = shift;

    # Get "title (from 'album')"
    if (  !$a->{album}
        && $a->{title} =~ s{\s\(From '(.+?)'\)$}{}i)
    {
        $a->{album} = $1;
    }

    # Get "title (subttl)" and cleanup
    if ($a->{title} =~ s{\s\((.+?)\)$}{}) {
        $a->{subttl} = $1;
    }
    $a->{subttl} = q{} if lc($a->{subttl}) eq "audio";
    $a->{subttl} = q{} if $a->{subttl} =~ m{\saudio$}i;
    $a->{subttl} = q{} if lc($a->{subttl}) eq "video";
    $a->{subttl} = q{} if $a->{subttl} =~ m{\svideo$}i;

    # Extract subalbum
    if ($a->{album} =~ s{\s*\((.+?)\)\s*$}{}g) {$a->{subalbum} = $1;}
    if ($a->{album} =~ s{\s*\[(.+?)\]\s*$}{}g) {
        $a->{subalbum} .= " - " if $a->{subalbum};
        $a->{subalbum} .= $1;
    }

    # Remove quotes, translate slashes
    foreach my $attr (qw/album subalbum artist composer title subttl/) {
        $a->{$attr} =~ s{^''(.+?)''$}{$1};    # Remove ''double single'' quotes
        $a->{$attr} =~ s{^'(.+?)'$}{$1};      # Remove single quotes
        $a->{$attr} =~ s{^"(.+?)"$}{$1};      # Remove double quotes
        $a->{$attr} =~ y{/}{-};               # Might be used in a filename
    }

    # If the album begins with the artist and a delimiter, remove it
    $a->{album} =~ s{\Q$a->{artist}\E\s*[:*|-]\s*}{}i;

    # Track prefix in title?
    if ($a->{title} =~ s{^(\d\d)\s+}{}) {    # this removes it
        ($a->{track}, $a->{tracks}) = parse_tracks($1)
            unless $a->{track};              # Unless we already read the track from the metatag
    }

    # Suffix in title?  If so, remove it
    foreach my $suf (@FixTunes::SUFS) {
        $a->{title} =~ s{\.$suf$}{}i;
    }

    # YTID in comment?  Copy it but leave it there
    if (  !$a->{ytid}
        && $a->{comment} =~ m{\b([a-zA-Z0-9_-]{11})\b}i)
    {
        $a->{ytid} = $1;
    }

    return $a;
}

sub dumb_stuff {
    my $a = shift;
    
    # Fix  dumb things in my library
    $a->{artist} =~ y{_}{&};                              # Underscore in artist is usually the ampersand
    $a->{artist} =~ s{BON JOVI}{Bon Jovi};                # Fix case
    $a->{artist} =~ s{Mettallica}{Metallica};             # Fix spelling
    $a->{artist} =~ s{Jeff Beck栀}{Jeff Beck};             # Fix trailing asian character
    $a->{artist} =~ s{Jeff Beck爀}{Jeff Beck};             # Fix trailing asian character
    $a->{artist} =~ s{Jeff Beck最啕}{Jeff Beck};            # Fix trailing asian characters
    $a->{title}  =~ s{(J)ig\s*\-\s*Saw}{$1igsaw}ig;       # Jigsaw is not hyphenated
    $a->{title}  =~ s{\`}{'}g;                            # Reverse tic is usually forward apostrophe
    $a->{title}  =~ s{\b(d)ont'}{$1on't}ig;               # Dont' to Don't
    $a->{subttl} =~ s{\b(d)ont'}{$1on't}ig;               # Dont' to Don't
    $a->{subttl} =~ s{bonus track}{Bonus Track}ig;        # Consistent case
    $a->{album}  =~ s{Les Mis<E9>rables}{Les Misérables}; # Restore proper French char
}


sub new_name {
    my $full = shift;
    my $path = shift;

    # Analyze it
    my $f = analyze_fnam($path);
    my $m = analyze_metadata($full);
    if ($f->{err} || $m->{err}) {
        my ($base) = ::fileparse($path);
        return "Unrecognizable/$base";
    }

    # Get the part we'll use
    my $artist = $m->{artist} || $f->{artist} || "Unknown";
    my $album  = $m->{album}  || $f->{album}  || "No Album";
    my $title  = $m->{title}  || $f->{title}  || "No Title";
    my $subttl = $m->{subttl} || $f->{subttl} || q{};
    my $year   = $m->{year}   || $f->{year}   || 0;
    my $suffix = $f->{suffix} || "mp3";

    # Build new name with this format: A/B (Y)/A - T (S).x
    my $newname = $artist;
    $newname .= '/';
    $newname .= $album;
    $newname .= " ($year)" if $year;
    $newname .= '/';
    $newname .= $artist;
    $newname .= " - ";
    $newname .= $title;
    $newname .= " ($subttl)" if $subttl;
    $newname .= '.' . $suffix;

    return $newname;
}

sub analyze_fnam {
    my $path   = shift;
    my $err    = q{};
    my $doubt  = q{};
    my $suf    = q{};
    my $artist = q{};
    my $title  = q{};
    my $subttl = q{};
    my $album  = q{};
    my $subalb = q{};
    my $seq    = 0;
    my $track  = 0;
    my $year   = 0;

    # Split the path
    my ($fnam, $dirz) = ::fileparse($path);    # Suffix handled specially below
    $dirz = q{} if $dirz eq "./";
    my @dirs = split('/', $dirz);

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
        if (   $dirs[-1] =~ m{\s*(?<artist>.+?)\s*—\s*(?<album>.+?)\s+\((?<year>19\d\d|20\d\d)\)$}
            || $dirs[-1] =~ m{\s*(?<artist>.+?)\s*--\s*(?<album>.+?)\s+\((?<year>19\d\d|20\d\d)\)$}
            || $dirs[-1] =~ m{\s*(?<artist>.+?)\s+\-\s+(?<album>.+?)\s+\((?<year>19\d\d|20\d\d)\)$})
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
        if ($album =~ s{\s+\((19\d\d|20\d\d)\)\s*$}{}) {
            $year = $1;
        }
    }

    # Fixup and extract suffix
    foreach my $sx (@FixTunes::SUFS) {
        # Remove multiple suffixes
        while ($fnam =~ s{\.$sx\.$sx$}{.$sx}i) { }

        # Correct the case of the suffix
        $fnam =~ s{\.$sx$}{.$sx}i;

        # Is this the suffix used?
        if ($fnam =~ m{\.$sx$}) {
            $suf = $sx;
            last;
        }
    }

    return {err => "No recognized tunes suffix"} unless $suf;

    # Leading sequence number? 3+ digits. Ex: "026 - Abba - Ring Ring.mp3"
    if ($fnam =~ s/^(\d\d\d)(\s?)-\g{-1}//) {$seq = int($1)}

    # Leading track number?  2 digits.  Take the last if there's multiple
    while ($fnam =~ s/^(\d\d)(\s?)-\g{-1}// || $fnam =~ s/^(\d\d)\.(\s?)//) {$track = int($1)}

    # YouTube ID?  Extract and remove
    my $ytid
        = $fnam =~ s/\s\[([a-zA-Z0-9_-]{11})\]\.$suf$/.$suf/     ? $1
        : $fnam =~ s/([^\s])-([a-zA-Z0-9_-]{11})\.$suf$/$1.$suf/ ? $2
        :                                                          '';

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
    my $prefer = "a-t-b";                # Prefer artist-title-album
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
    my $base = $fnam;
    $base =~ s{\.$suf}{};                # Remove suffix

    # (this regex matches a space-dash-space that's NOT inside parenthesis)
    my $re    = qr{\s-(?!(?:[^()]|\([^\)]*\))*\))\s};
    my @parts = split($re, $base, 3);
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
        # artist - title - album format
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
            $title  = $parts[1];
            $album  = $parts[2];
        }
    }

    # Cleanups
    my $f = {
        err      => $err,
        album    => $album,
        artist   => $artist,
        comment  => q{},
        composer => q{},
        sequence => $seq,
        subalbum => q{},
        subttl   => $subttl,
        suffix   => $suf,
        title    => $title,
        track    => $track,
        tracks   => 0,
        year     => $year,
        ytid     => $ytid,
    };
    common_munge($f);

    # Reconstruct name ***TEMP for testing
    my $out = $f->{artist};
    if ($f->{title}) {
        $out .= " - " if $out;
        $out .= $f->{title};
    }
    if ($f->{subttl}) {
        $out .= " ($f->{subttl})";
    }
    if ($f->{album}) {
        $out .= " - " if $out;
        $out .= $f->{album};
    }
    $out .= ".$f->{suffix}";

    # Return results
    $f->{out} = $out;
    return $f;
}

# Make the filename safe for use on a bash/sh/csh etc shell
sub shell_safe_filename {
    my $fnam = shift;
    $fnam =~ s{'}{'"'"'}mg;    # Ugly but works
    return "'$fnam'";
}

# Parses a track number as "3" or "3/14", where the latter includes the total tracks
sub parse_tracks {
    my $str = shift;
    if ($str =~ m{(\d+)/(\d+)}) {
        return (int($1), int($2));
    }
    return (int($str), 0);
}

sub analyze_metadata {
    my $path  = shift;
    my $err   = q{};
    my $doubt = q{};

    my $artist   = q{};
    my $album    = q{};
    my $composer = q{};
    my $comment  = q{};
    my $genre    = q{};
    my $title    = q{};
    my $subttl   = q{};
    my $track    = 0;
    my $tracks   = 0;
    my $year     = 0;
    my $ytid     = q{};

    my $mp3 = MP3::Tag->new(
        $path,
        {   id3v2_unicode  => 1,
            id3v2_encoding => 'UTF-8',
            encoding       => 'utf8'
        }
    );
    return {err => "Cannot probe metadata: $?"} unless $mp3;
    ($title, $track, $artist, $album, $comment, $year, $genre) = $mp3->autoinfo();
    ($track, $tracks) = parse_tracks($track) if $track;

    #    my $ssf = shell_safe_filename($path);
    #    my @out = qx(ffprobe $ssf 2>&1);
    #    return {err => "Cannot probe metadata: $?"}
    #        if $?;
    #    foreach my $line (@out) {
    #              $line =~ m{\salbum\s*:\s+(.+?)\s*$}smi    ? $album    = $1
    #            : $line =~ m{\sartist\s*:\s+(.+?)\s*$}smi   ? $artist   = $1
    #            : $line =~ m{\scomposer\s*:\s+(.+?)\s*$}smi ? $composer = $1
    #            : $line =~ m{\sgenre\s*:\s+(.+?)\s*$}smi    ? $genre    = $1
    #            : $line =~ m{\stitle\s*:\s+(.+?)\s*$}smi    ? $title    = $1
    #            : $line =~ m{\strack\s*:\s+(.+?)\s*$}smi ? ($track, $tracks) = parse_tracks($1)
    #            : $line =~ m{\syear\s*:\s+(.+?)\s*$}smi     ? $year     ||= int($1)
    #            : $line =~ m{\sdate\s*:\s+(.+?)\s*$}smi     ? $year     ||= int($1)
    #            : $line =~ m{\scomment\s*:\s+([a-zA-Z0-9_-]{11})\s*$}smi ? $ytid = $1
    #            :                                                          0;
    #    }

    # Misc fixes
    $artist   =~ s{^'(.+?)'$}{$1};        # Remove single quotes
    $artist   =~ s{^"(.+?)"$}{$1};        # Remove double quotes
    $artist   =~ y{/}{-};                 # Translate slashes
    $composer =~ s{^'(.+?)'$}{$1};        # Remove single quotes
    $composer =~ s{^"(.+?)"$}{$1};        # Remove double quotes
    $composer =~ y{/}{-};                 # Translate slashes
    $title    =~ s{^'(.+?)'$}{$1};        # Remove single quotes
    $title    =~ s{^"(.+?)"$}{$1};        # Remove double quotes
    $title    =~ y{/}{-};                 # Translate slashes
    $album    =~ s{\s*\(.+?\)\s*$}{}g;    # Remove (subalbum) info, we don't use it
    $album    =~ s{\s*\[.+?\]\s*$}{}g;    # Remove [subalbum] info, we don't use it
    $album    =~ y{/}{-};                 # Translate slashes

    if (!$album && $title =~ s{\s\(From '(.+?)'\)$}{}i) {

        # Get "title (from 'album')"
        $album = $1;
        $album =~ s{\s*\(.+?\)\s*$}{}g;    # Remove (subalbum) info, we don't use it
        $album =~ s{\s*\[.+?\]\s*$}{}g;    # Remove [subalbum] info, we don't use it
        $album =~ y{/}{-};                 # Translate slashes
    }

    # If the album begins with the artist and a delimiter, remove it
    $album =~ s{\Q${artist}\E\s*[:*|-]\s*}{}i;

    # Track prefix in title?
    if ($title =~ s{^(\d\d)\s+}{}) {    # this removes it
        $track = ($track, $tracks) = parse_tracks($1)
            unless $track;              # Unless we already read the track from the metatag
    }

    # Suffix in title?
    $title =~ s{\.mp3$}{}i;             # TODO: other suffixes too

    # YTID in comment?
    if (!$ytid && $comment =~ m{\b([a-zA-Z0-9_-]{11})\b}i) {$ytid = $1;}

    # Other trims...
    if ($title =~ s{\s\((.+?)\)$}{}) {$subttl = $1}    # Get "title (subttl)"
    $subttl = q{} if lc($subttl) eq "audio";
    $subttl = q{} if $subttl =~ m{\saudio$}i;
    $subttl = q{} if lc($subttl) eq "video";
    $subttl = q{} if $subttl =~ m{\svideo$}i;
    $subttl =~ y{/}{-};                                # Translate slashes

    # What did we get?
    return {
        err      => $err,
        album    => $album,
        artist   => $artist,
        comment  => $comment,
        composer => $composer,
        sequence => 0,
        subalbum => q{},
        subttl   => $subttl,
        suffix   => q{},
        title    => $title,
        track    => $track,
        tracks   => $tracks,
        year     => $year,
        ytid     => $ytid,
    };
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


