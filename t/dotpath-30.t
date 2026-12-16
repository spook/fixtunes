#!/usr/bin/perl -w
# A leading dot stays in the tags but never starts a file or folder name,
#   where it would make the file hidden
use strict;
use utf8;
use open qw(:utf8);
binmode(STDOUT, ':utf8');
binmode(STDERR, ':utf8');

use Test::More;
use FixTunes;

my @cases = (
    {   test  => "Album folder drops the dots, tag keeps them",
        a     => {artist => 'Metallica', album => '...And Justice for All', year => 1988, title => 'One'},
        path  => q{/L/Metallica/And Justice for All (1988)/Metallica - One.mp3},
        album => '...And Justice for All',
    },
    {   test  => "Single dot, as in .5: The Gray Chapter",
        a     => {artist => 'Slipknot', album => '.5: The Gray Chapter', year => 2014, title => 'AOV'},
        path  => q{/L/Slipknot/5: The Gray Chapter (2014)/Slipknot - AOV.mp3},
        album => '.5: The Gray Chapter',
    },
    {   test  => "Unknown-artist file name drops the dots",
        a     => {artist => '', album => '', title => '...Ready for It'},
        path  => q{/L/Unknown Artist/Singles/Ready for It.mp3},
        album => '',
    },
);

for my $c (@cases) {
    my $a = {%{$c->{a}}, newhead => '/L', oldextn => 'mp3'};
    FixTunes::build_newpath($a, '%H/%a/%l%Y/%A%t.%e');
    is($a->{newpath}, $c->{path},  "$c->{test}: path");
    is($a->{album},   $c->{album}, "$c->{test}: album value untouched");
    unlike($a->{newpath}, qr{/\.}, "$c->{test}: no part starts with a dot");
}
done_testing();
