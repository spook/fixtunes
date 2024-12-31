#!/usr/bin/perl -w
use strict;
use utf8;
use open qw(:utf8);
binmode(STDOUT, ':utf8');
binmode(STDERR, ':utf8');

use Test::More;
use FixTunes;
my $ntests = 0;

my @fnams = (
    {   test    => "Already ok, should not change",
        in      => q{Steve Goodman - City Of New Orleans.mp3},
        newname => q{Steve Goodman - City Of New Orleans.mp3},
        ytid    => q{},
        track   => 0,
        err     => q{},
    },
    {   test    => "Short title only with YTID",
        in      => q{00 - Joi-HtyB5Wiq_Mw.mp3},
        newname => q{Joi.mp3},
        ytid    => q{HtyB5Wiq_Mw},
        track   => 0,
        err     => q{},
    },
    {   test    => "Has an accented character",
        in      => q{00 - José Feliciano - Feliz Navidad (Official Audio) [N8NcQzMQN_U].mp3},
        newname => q{José Feliciano - Feliz Navidad.mp3},
        ytid    => q{N8NcQzMQN_U},
        track   => 0,
        err     => q{},
    },
    {   test    => "Using 'title (artist)' format plus other stuff",
        in      => q{00 - Firebirds soundtrack (David Newman) [IymNRIlyvxk].mp3},
        newname => q{David Newman - Firebirds soundtrack.mp3},
        ytid    => q{IymNRIlyvxk},
        track   => 0,
        err     => q{},
    },
    {   test => "Multiple track numbers, title-artist-album, double suffix",
        in   =>
            q{00 - 09 - There's No Goodbye... Only Love - James Horner - The Perfect Storm.mp3.mp3},
        newname => q{There's No Goodbye... Only Love - James Horner - The Perfect Storm.mp3},
        ytid    => q{},
        track   => 9,
        err     => q{},
    },
    {   test    => "double track plus mixed case double suffix",
        in      => q{00 - 01 - Coming Home From The Sea - James Horner - The Perfect Storm.MP3.mP3},
        newname => q{Coming Home From The Sea - James Horner - The Perfect Storm.mp3},
        ytid    => q{},
        track   => 1,
        err     => q{},
    },
    {   test    => "track plus tight YTID, double suffix",
        in      => q{00 - State Finals-ZIbXRq3d6sM.mp3.mp3},
        newname => q{State Finals.mp3},
        ytid    => q{ZIbXRq3d6sM},
        track   => 0,
        err     => q{},
    },
    {   test => "long names plus tight YTID format",
        in   =>
            q{00 - 'Fire On The Mountain' _ Bluegrass Cover On An Incredible Thompson Guitar!-cfm0Hb25VN4.mp3.mp3},
        newname => q{Fire On The Mountain - Bluegrass Cover On An Incredible Thompson Guitar!.mp3}
        ,    # more to fixup
        ytid  => q{cfm0Hb25VN4},
        track => 0,
        err   => q{},
    },
    {   test    => "numeric title with tight YTID format",
        in      => q{00 - 2049-d3clrkLNTSA.mp3.mp3},
        newname => q{2049.mp3},
        ytid    => q{d3clrkLNTSA},
        track   => 0,
        err     => q{},
    },
    {   test    => "A title that looks like a YTID",
        in      => q{00 - Albannach - ALBACADABRA.mp3.mp3},
        newname => q{Albannach - ALBACADABRA.mp3},
        ytid    => q{},
        track   => 0,
        err     => q{},
    },
    {   test    => "Nospace format artist side",
        in      => q{rachel_portman-suite.mp3},
        newname => q{rachel portman - suite.mp3},
        ytid    => q{},
        track   => 0,
        err     => q{},
    },
    {   test    => "Nospace format title side",
        in      => q{00 - Flicka-End_Title.mp3.mp3},
        newname => q{Flicka - End Title.mp3},
        ytid    => q{},
        track   => 0,
        err     => q{},
    },
    {   test => "space-underscore-space delimiter ",
        in   =>
            q{03 - American Bluegrass Music with Beautiful Views of the Appalachian Mountains _ Scenic Relaxation-OM-EX7c0Ovc.mp3.mp3},
        newname =>
            q{American Bluegrass Music with Beautiful Views of the Appalachian Mountains - Scenic Relaxation.mp3},
        ytid  => q{OM-EX7c0Ovc},
        track => 3,
        err   => q{},
    },
    {   test => "em-dash delimiter",
        in   => q{08 - Ariana Grande – Santa Tell Me [_2p2pFUoS5c].mp3.mp3}
        ,    # Note em-dash between artist and title
        newname => q{Ariana Grande - Santa Tell Me.mp3},
        ytid    => q{_2p2pFUoS5c},
        track   => 8,
        err     => q{},
    },
    {   test => "ascii pipe delimiter",
        in   =>
            q{00 - E3 2017 Trailer Music | Ori and the Will of the Wisps OST [xxEvOjwhKxx].mp3.mp3},
        newname => q{E3 2017 Trailer Music - Ori and the Will of the Wisps OST.mp3}
        ,    # note above is a pipe (|) delimiter
        ytid  => q{xxEvOjwhKxx},
        track => 0,
        err   => q{},
    },
    {   test => "utf-8 vbar delimiter",
        in   =>
            q{00 - E3 2017 Trailer Music ｜ Ori and the Will of the Wisps OST [2SEvOjwhK2E].mp3.mp3},
        newname => q{E3 2017 Trailer Music - Ori and the Will of the Wisps OST.mp3}
        ,    # note above is a utf-8 vbar not a pipe (|)
        ytid  => q{2SEvOjwhK2E},
        track => 0,
        err   => q{},
    },
    {   test => "title： album - artist format with utf-8 colon delimiter",
        in   =>
            q{00 - Ori and the Will of the Wisps： Original Soundtrack (Full Album) - Gareth Coker [eCbyqm9jcBA].mp3.mp3},
        newname => q{Gareth Coker - Ori and the Will of the Wisps - Original Soundtrack.mp3}
        ,    # note the utf-8 colon
        ytid  => q{eCbyqm9jcBA},
        track => 0,
        err   => q{},
    },
    {   test => "artist: title format with utf-8 colon delimiter",
        in   =>
            q{00 - Pentatonix： It's the Most Wonderful Time of the Year (studio live) [ohzX3ZS5Xtw].mp3.mp3},
        newname => q{Pentatonix - It's the Most Wonderful Time of the Year (studio live).mp3}
        ,    # note above is a utf-8 colon
        ytid  => q{ohzX3ZS5Xtw},
        track => 0,
        err   => q{},
    },
    {   test    => "Format: title (From 'album')",
        in      => q{00 - Arctic Refugees (From 'Our Planet')-w5KStDccnlE.mp3.mp3},
        newname => q{Arctic Refugees - Our Planet.mp3},
        ytid    => q{w5KStDccnlE},
        track   => 0,
        err     => q{},
    },
    {   test    => "audio subtitle",
        in      => q{00 - Demi Lovato - Made in the USA (Audio)-jQl46pqUrU0.mp3.mp3},
        newname =>
            q{Demi Lovato - Made in the USA.mp3},    # note, we pull the (Audio) subtitle on purpose
        ytid  => q{jQl46pqUrU0},
        track => 0,
        err   => q{},
    },
    {   test    => "wordy audio subtitle",
        in      => q{00 - Demi Lovato - Made in the USA (Original Audio)-jQl46pqUrU0.mp3.mp3},
        newname => q{Demi Lovato - Made in the USA.mp3}
        ,    # note, we pull the (Original Audio) subtitle on purpose
        ytid  => q{jQl46pqUrU0},
        track => 0,
        err   => q{},
    },
    {   test    => "video subtitle",
        in      => q{00 - Dean Martin - Winter Wonderland (Video) [q1HhpSNprro].mp3.mp3},
        newname =>
            q{Dean Martin - Winter Wonderland.mp3},    # note, we pull the video subtitle on purpose
        ytid  => q{q1HhpSNprro},
        track => 0,
        err   => q{},
    },
    {   test => "wordy video subtitle",
        in => q{00 - Dean Martin - Winter Wonderland (Official Lyric Video) [q1HhpSNprro].mp3.mp3},
        newname =>
            q{Dean Martin - Winter Wonderland.mp3},    # note, we pull the video subtitle on purpose
        ytid  => q{q1HhpSNprro},
        track => 0,
        err   => q{},
    },
    {   test => "wordy dashed video subtitle",
        in   =>
            q{00 - Daryl Hall & John Oates - Jingle Bell Rock (John's Version - Video) [ZhHD2ARORHQ].mp3.mp3},
        newname => q{Daryl Hall & John Oates - Jingle Bell Rock.mp3}
        ,                                              # note, we pull the video subtitle on purpose
        ytid  => q{ZhHD2ARORHQ},
        track => 0,
        err   => q{},
    },
    {   test    => "Leading sequence number",
        in      => q{026 - Abba - Ring Ring.mp3},
        newname => q{Abba - Ring Ring.mp3},
        ytid    => q{},
        track   => 0,
        err     => q{},
    },
    {   test    => "Treat OST as a delimiter, and flip to 'artist - album', if one part",
        in      => q{00 - The Dark Knight OST A Little Push-9JLzndpY8RI.mp3.mp3},
        newname => q{A Little Push - The Dark Knight OST.mp3},
        ytid    => q{9JLzndpY8RI},
        track   => 0,
        err     => q{},
    },
);

my $builder = Test::More->builder;
binmode $builder->output,         ":encoding(utf8)";
binmode $builder->failure_output, ":encoding(utf8)";
binmode $builder->todo_output,    ":encoding(utf8)";

my $fnum = 0;
foreach my $t (@fnams) {
    ++$fnum;
    my $ret = FixTunes::analyze_fnam($t->{in});
    my $tag = $t->{test};

    is($ret->{err}, $t->{err}, "Name $fnum - errvalue - $tag");
    if ($t->{err}) {

        # Error expected, so skip the rest of this test
        skip 3;
    }
    is($ret->{newname}, $t->{newname}, "Name $fnum - New name - $tag");
    is($ret->{track},   $t->{track},   "Name $fnum - Track    - $tag");
    is($ret->{ytid},    $t->{ytid},    "Name $fnum - YT ID    - $tag");
}

done_testing(4 * $fnum);
