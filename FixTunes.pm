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
use TuneUp ();

# Naming options, set by the caller (fixtunes) before analyze()
#   (In BEGIN: this file returns early at run time when used as a module)
our %OPT;
BEGIN {
    %OPT = (
    artist_dir   => q{album},             # folder per album artist (album) or track artist (track)
    compilations => q{Compilations},      # folder for various-artist albums; blank to file by artist
    singles      => q{Singles},           # album folder for tracks with no album; blank for <No-Album>
    unknown      => q{Unknown Artist},    # folder name when the artist is unknown (none in file names)
    subtitle     => 0,                    # put "(subtitle)" in file names; else only on a clash
    case_artists => 0,                    # title-case artist names too
    split_parens => q{edition},           # "(...)" to subtitle: edition-like only, or all
    trust_tags   => 1,                    # a tagged file's blank album etc. stay blank
    whole        => "$ENV{HOME}/Music/db/whole-artists.txt",    # acts known to be one name
    );
}

BEGIN {
    const our @EXTS => qw/mp3 m4a ogg wav/;
    const our @ATTRS => qw/
        err
        aartist
        comp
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

    # An MP3 that lost its extension, "09. E.vil N.ever D.ies": name it as one
    $f = analyze_fnam("$oldtail.mp3") if $f->{err} && is_mp3($oldpath);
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
    #   A tagged file (it has a title tag) is trusted: the file name may fill
    #   in its artist and title, but not an album, year, YTID or subtitle that
    #   the tags left blank on purpose -- a single has no album.
    my $tagged = $OPT{trust_tags} && length($m->{_title} // q{});
    my %fromname = map {$_ => 1} qw/artist title oldextn oldtail oldname/;

    # The Compilations, Unknown Artist or Various Artists folder is not an artist
    $f->{artist} = q{}
        if grep {length && lc($f->{artist} // q{}) eq lc} $OPT{compilations} // q{},
        $OPT{unknown} // q{}, 'Various Artists', 'Unknown Artist', 'Unknown';
    foreach my $attr (@FixTunes::ATTRS) {
        my $fv = !$tagged || $fromname{$attr} ? $f->{$attr} : q{};

        # A tagged file's name supplies an artist only if its title part is
        #   the tagged title: "Finale - He's Back" is a title, not an artist
        $fv = q{}
            if $tagged
            && $attr eq 'artist'
            && lc($f->{title} // q{}) ne lc($m->{title} // q{});
        $a->{$attr} = $m->{$attr} || $fv || $d->{$attr} // q{};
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
    #   A tight "-xxxxxxxxxxx" must look like an id, not "Serenade-prestissimo"
    my $ytid = q{};
    if ($fnam =~ s/\s\[([a-zA-Z0-9_-]{11})\]\.$extn$/.$extn/) {
        $ytid = $1;
    }
    elsif ($fnam =~ m/[^\s]-([a-zA-Z0-9_-]{11})\.$extn$/ && TuneUp::ytid_like($1)) {
        $ytid = $1;
        $fnam =~ s/([^\s])-\Q$ytid\E\.$extn$/$1.$extn/;
    }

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
    common_munge($f, 'name');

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
    my ($aartist, $comp) = (q{}, 0);
    $mp3->get_tags();
    if (my $v2 = $mp3->{ID3v2}) {
        $aartist = $v2->get_frame(q{TPE2}) // q{};
        $comp    = ($v2->get_frame(q{TCMP}) // q{}) =~ /^1/ ? 1 : 0;
        $aartist = q{} if ref $aartist;

        # The title is TIT2 alone: autoinfo appends a TIT3 subtitle, "Ukor, Yurabarber"
        my $t2 = $v2->get_frame(q{TIT2});
        $title = $t2 if defined $t2 && !ref $t2;
    }
    ($track, $tracks) = parse_tracks($track) if $track;

    # Fields with underscore are "original" tag values,
    #   so we can tell if they're changed, and we need to update the tag.
    my $m = {
        err      => q{},
        oldpath  => $path,
        aartist  => $aartist,
        comp     => $comp,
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
    common_munge($m, 'tag');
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
#     H => head of dest library (eg /home/alice/Music)
#
# Known one-name acts, from the list tuneup writes ($OPT{whole})
my $WHOLE;

# Does the file hold MPEG audio?  An ID3v2 tag or an MPEG frame sync at the start
sub is_mp3 {
    my $path = shift;
    open(my $fh, '<:raw', Encode::encode('UTF-8', $path)) or return 0;
    read($fh, my $b, 3) == 3 or return 0;
    return $b eq 'ID3' || (ord($b) == 0xFF && (ord(substr($b, 1)) & 0xE0) == 0xE0);
}

sub whole {
    return $WHOLE //= length($OPT{whole} // q{}) ? TuneUp::read_whole($OPT{whole}) : {};
}

sub build_newpath {
    my $a        = shift;
    my $template = shift || '%H/%a/%l%Y/%A%t.%e';

    # If any of the *values* have %-escapes in them,
    # we must prevent these replacement values from
    # getting altered themselves.
    # We do this by double-%-ing them; which will get
    # put back at the last step below.
    #   Folder artist (%a): "Compilations" for a various-artists album, else the
    #   album artist (or the track artist, per $OPT{artist_dir}).  File artist
    #   (%A): the track artist on a compilation, else the folder artist.
    #   No album: the "Singles" folder, with no year.
    my $tartist = $a->{artist} || $a->{aartist} || q{};
    my $dartist = $OPT{artist_dir} eq 'track' ? $tartist : ($a->{aartist} || $tartist);
    $dartist =~ y{/}{-};
    my $comp   = $a->{comp} && $OPT{compilations};
    #   A compilation track is filed under its credited artist, two names as
    #   "A and B", more as the lead name only (TuneUp::file_artist)
    my $fartist = $comp ? TuneUp::file_artist($a->{artist} // q{}, whole()) : $dartist;
    $fartist = q{} if $fartist eq ($OPT{unknown} // q{}) || $fartist =~ m{^Unknown(?:\s+Artist)?$}i;
    my $single = $OPT{singles} && !$a->{album};
    my $title    = length($a->{title} // q{}) ? $a->{title} : '<Untitled>';
    my $subtitle = $a->{subtitle} || q{};
    $title .= " ($subtitle)" if $subtitle && ($OPT{subtitle} || $a->{withsub});
    my $artist = $comp ? $OPT{compilations} : ($dartist || $OPT{unknown} || '<Unknown>');
    my $album  = $single ? $OPT{singles} : ($a->{album} || '<No-Album>');
    my $subalbum = $a->{subalbum} || q{};
    my $year     = $single ? 0 : ($a->{year} || 0);
    my $genre    = $a->{genre}    || q{};
    my $comment  = $a->{comment}  || q{};
    my $track    = $a->{track}    || 0;
    my $extn     = $a->{newextn} // $a->{oldextn} // '.zzz';    # Can be blank extension
    my $newhead  = $a->{newhead} || q{SOMEHEAD};
    # A slash in a value is a dash in the path ("AC/DC" files under "AC-DC");
    #   the tags keep the slash
    y{/}{-} for $title, $subtitle, $artist, $album, $subalbum, $fartist;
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
    $fartist =~ s{\%}{\%\%}g;
    $fartist ? $newpath =~ s{\%A}{$fartist - }g : $newpath =~ s{\%A}{}g;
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

    # Make each part below the head a safe path component, as tuneup does:
    #   no leading dots, no trailing dots or spaces, slashes made dashes
    my $hd   = $template =~ m{\%H} && $newpath =~ m{^\Q$newhead\E/} ? "$newhead/" : q{};
    my @part = split m{/}, substr($newpath, length $hd), -1;
    for my $i (0 .. $#part) {
        if ($i == $#part && $part[$i] =~ m{^(.+)\.([^.]+)$}) {
            $part[$i] = TuneUp::path_part($1, 200) . ".$2";
        }
        else {
            $part[$i] = TuneUp::path_part($part[$i]);
        }
    }
    $newpath = $hd . join '/', @part;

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
    my $a   = shift;
    my $src = shift // 'tag';    # where the values came from: tag or (file) name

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

    # Parse "title (subtitle)" and cleanup.  By default only an edition-like
    #   parenthetical ("Live", "Remix", "Bonus Track") is a subtitle; others,
    #   as in "Heavy Metal (We Salute You)", are part of the title.
    if (   !$a->{subtitle}
        && $a->{title} =~ m{\s\(([^()]+)\)$}
        && ($OPT{split_parens} eq 'all' || $1 =~ $TuneUp::EDITION || $1 =~ $TuneUp::JUNK_PAREN))
    {
        $a->{title} =~ s{\s\(([^()]+)\)$}{};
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

    # Extract subalbum if in ()'s or []'s; by default only edition-like ones,
    #   so "(What's the Story) Morning Glory?" keeps its name
    my @subs;
    $a->{album} =~ s{\s*[\(\[](.+?)[\)\]]\s*}{
        my $x = $1;
        ($OPT{split_parens} eq 'all' || $x =~ $TuneUp::EDITION || $x =~ $TuneUp::JUNK_PAREN) ? do {push @subs, $x; ' '} : $&
    }ge;
    $a->{album} =~ s{\s+}{ }g;
    for my $x (@subs) {
        $a->{subalbum} .= " - " if $a->{subalbum};
        $a->{subalbum} .= $x;
    }

    # Trim, Remove quotes, translate slashes
    foreach my $attr (qw/album subalbum artist composer title subtitle/) {
        $a->{$attr} =~ s{^\s*(.+?)\s*$}{$1};           # Trim leading and trailing spaces
        $a->{$attr} =~ s{^[\s\-]*(.+?)[\s\-]*$}{$1}    #   and dashes, in a file name ("-Silent-"
            if $src eq 'name';                         #   as a tag is a title)
        $a->{$attr} =~ s{^''(.+?)''$}{$1};             # Remove ''double single'' quotes
        $a->{$attr} =~ s{^'(.+?)'$}{$1};               # Remove single quotes
        $a->{$attr} =~ s{^"(.+?)"$}{$1};               # Remove double quotes
    }

    # If the album parsed from a file name begins with the artist and a
    #   delimiter, remove it.  A tagged album keeps its name.
    $a->{album} =~ s{^\Q$a->{artist}\E\s*[:*|-]\s*}{}i
        if $src eq 'name' && length $a->{artist};

    # Track prefix in title?
    #   Only when it agrees with the track tag, or there is none:
    #   "22 Acacia Avenue" on track 3 is a title, not a track number
    if (   $a->{title} =~ m{^(\d\d)\s+\S}
        && (!$a->{track} || int($1) == int($a->{track})))
    {
        $a->{title} =~ s{^(\d\d)\s+}{};
        ($a->{track}, $a->{tracks}) = parse_tracks($1)
            unless $a->{track};    # Unless we already read the track from the metatag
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
    if (!$a->{ytid} && $a->{comment} =~ m{YTID:\s*([A-Za-z0-9_-]{11})\b}) {
        $a->{ytid} = $1;
    }
    if (!$a->{ytid} && $a->{comment} !~ m{^[\w-]+: }m) {    # not "Key: value" lines
        my ($id) = grep {TuneUp::ytid_like($_)} $a->{comment} =~ m{(?<![\w-])([A-Za-z0-9_-]{11})(?![\w-])}g;
        $a->{ytid} = $id if $id;
    }

    # Title-casing
    #   Artist names are proper names: as tagged, they keep their own casing
    #   (LOUDNESS, Sir Mix-A-Lot) unless all lowercase.  Parsed from a file
    #   name, or with --case-artists, they are title-cased like titles.
    $a->{artist} = title_case($a->{artist})
        if $OPT{case_artists} || $src eq 'name';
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
    
    # Genre
    $a->{genre} = q{} if $a->{genre} =~ m{^www?\.}i;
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

    my $tags = tag_changes($a);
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

# The tags that differ from how we want them: {tag => new value}.
#   Used by set_tags, and by test mode to report what would be re-tagged.
sub tag_changes {
    my $a = shift;

    # Setup tags how we want them
    my $w = {};
    $w->{album} = $a->{album};
    $w->{album} .= " --- $a->{subalbum}" if $a->{subalbum};
    $w->{artist} = $a->{artist} || $a->{composer} || $a->{_artist} // q{};
    $w->{title}  = $a->{title};
    $w->{title} .= " --- $a->{subtitle}" if $a->{subtitle};
    $w->{year}    = $a->{year} || q{};                  # Don't set "0" as year
    $w->{genre}   = $a->{genre};
    $w->{comment} = $a->{comment};
    $w->{comment} = "YTID: $a->{ytid}  $a->{comment}"
        if $a->{ytid} && $a->{comment} !~ m{YTID:\s*\Q$a->{ytid}\E(?:\s|$)};
    $w->{track} = $a->{track} || q{};                   # Don't set "0" as the track number
    $w->{track} .= "/$a->{tracks}" if $a->{track} && $a->{tracks};

    # The changed tags
    my $tags = {};
    foreach my $attr (qw/album artist comment genre title track year/) {

        # "Untitled" and "Untitled (2)" are file-name stand-ins for no title
        next
            if $attr eq 'title'
            && !length($a->{_title} // q{})
            && $w->{title} =~ m{^Untitled(?: \(\d+\))?$}i;
        if ($w->{$attr} ne ($a->{"_$attr"} // q{})) {
            $tags->{$attr} = $w->{$attr};
        }
    }
    return $tags;
}

# Make the filename safe for use on a bash/sh/csh etc shell
sub shell_safe_filename {
    my $fnam = shift || q{};
    $fnam =~ s{'}{'"'"'}mg;    # Ugly but works
    return "'$fnam'";
}

# Convert a string to Title Case, per the Chicago Manual of Style.
#   Shared with tuneup: the rules are documented at TuneUp::title_case.
sub title_case {
    my $str = shift // q{};
    $str =~ s{\s+}{ }g;
    $str =~ s{^ | $}{}g;
    return TuneUp::title_case($str);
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


