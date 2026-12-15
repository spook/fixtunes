package TuneUp;

# TuneUp: normalization rules for the tuneup library organizer.
#   Pure functions only: text cleanup, title/album/comment parsing, genre mapping,
#   artist keys, path sanitizing and rating scales.  No file I/O.
use v5.36;
use utf8;
use Unicode::Normalize qw/NFD NFC/;
use Encode             ();
use List::Util         ();

our @EXTS = qw/mp3 m4a ogg wav flac wma/;

# Canonical genre list; a "/" marks a subgenre
our @GENRES = (
    'Rock',              'Rock/Progressive',  'Rock/Classic',      'Rock/Instrumental',
    'Hard Rock',         'Metal',             'Metal/Thrash',      'Metal/Death',
    'Metal/Black',       'Metal/Power',       'Metal/Doom',        'Metal/Gothic',
    'Metal/Progressive', 'Metal/Symphonic',   'Punk',              'Punk/Horror',
    'Alternative',       'Blues',             'Country',           'Folk',
    'Pop',               'R&B-Soul',          'Hip-Hop',           'Electronic',
    'Jazz',              'Classical',         'New Age',           'Soundtrack',
    'Children',          'Comedy',            'Spoken Word',       'Holiday',
    'Holiday/Christmas', 'Holiday/Halloween', 'Holiday/Patriotic', 'Haunt',
    'Haunt/Background',  'Haunt/SFX',         'Haunt/Radio Ad',    'AI',
    'AI/Pop',            'AI/Electronic',     'AI/Comedy',         'AI/Country',
);

# Genre token rules, first match wins: [regex, canonical genre]
our @GENRE_RULES = (
    [qr/haunt.*\bads?\b|radio ad|radio spot/i,                             'Haunt/Radio Ad'],
    [qr/haunt.*sfx|haunt.*sound ?effect/i,                                 'Haunt/SFX'],
    [qr/^sfx\b|sound ?effects?/i,                                          'Haunt/SFX'],
    [qr/haunt|haunted house/i,                                             'Haunt/Background'],
    [qr/halloween/i,                                                       'Holiday/Halloween'],
    [qr/christmas|xmas|holiday|noel/i,                                     'Holiday/Christmas'],
    [qr/patriotic|march(es)?$/i,                                           'Holiday/Patriotic'],
    [qr/horror ?punk|psychobilly|deathrock/i,                              'Punk/Horror'],
    [qr/neo.?classical metal|symphonic metal|orchestral metal/i,           'Metal/Symphonic'],
    [qr/thrash|speed metal|crossover/i,                                    'Metal/Thrash'],
    [qr/death ?metal|deathcore|grind|death\/thrash|brutal/i,               'Metal/Death'],
    [qr/black metal|blackened/i,                                           'Metal/Black'],
    [qr/power metal|epic metal/i,                                          'Metal/Power'],
    [qr/doom|sludge|stoner/i,                                              'Metal/Doom'],
    [qr/goth(ic)? metal|dark metal|melanchol/i,                            'Metal/Gothic'],
    [qr/prog\w* metal|djent|tech\w* metal/i,                               'Metal/Progressive'],
    [qr/metal|nwobhm|hard'?n'?heavy/i,                                     'Metal'],
    [qr/prog\w* rock|^prog$|art rock|symphonic rock|krautrock/i,           'Rock/Progressive'],
    [qr/classic rock|oldies rock|album rock/i,                             'Rock/Classic'],
    [qr/instrumental (guitar )?rock|guitar virtuos|shred|guitar rock/i,    'Rock/Instrumental'],
    [qr/hard rock|arena rock|glam rock|aor|heavy rock|boogie rock/i,       'Hard Rock'],
    [qr/punk|hardcore|oi!|ska/i,                                           'Punk'],
    [qr/alternative|grunge|indie|emo|post.?rock|industrial|shoegaze/i,     'Alternative'],
    [qr/blues/i,                                                           'Blues'],
    [qr/country|bluegrass|americana|western|honky|outlaw/i,                'Country'],
    [qr/folk|celtic|irish|singer.?songwriter|acoustic|sea shant|pirate/i,  'Folk'],
    [qr/hip.?hop|rap|trap|grime/i,                                         'Hip-Hop'],
    [qr/r&b|rnb|rhythm (and|&|n) blues|soul|funk|motown|gospel|doo.?wop/i, 'R&B-Soul'],
    [qr/jazz|swing|big band|bebop|bossa|lounge/i,                          'Jazz'],
    [qr/new age|meditat|relax|healing|spa\b|easy listening/i,              'New Age'],
    [   qr/soundtrack|score|\bost\b|musical|show ?tunes|stage|game|anime|film|movie|cinema|trailer/i,
        'Soundtrack'
    ],
    [   qr/classical|baroque|romantic|opera|orchestra|chamber|symphon|concerto|choral|neoclassical/i,
        'Classical'
    ],
    [   qr/electro|techno|house|trance|edm|dance|disco|synth|ambient|darkwave|dubstep|drum/i,
        'Electronic'
    ],
    [qr/child|kids|nursery|lullab/i,                                        'Children'],
    [qr/comedy|parody|novelty|humou?r|funny/i,                              'Comedy'],
    [qr/spoken|speech|audiobook|podcast|radio show|talk|poetry|interview/i, 'Spoken Word'],
    [qr/pop|ballad|vocal|top 40|adult contemporary|crooner|cabaret/i,       'Pop'],
    [qr/rock|rock'?n'?roll|rockabilly|surf|southern|instrumental/i,         'Rock'],
);


# Known record labels, used to spot label/catalog noise in album names
our $LABELS = qr/(?:Atlantic|Columbia|EMI|Polydor|Polygram|PolyGram|Mercury|Reprise|Epic|Capitol
    |Elektra|Warner(?:\sBros\.?)?|Geffen|RCA|Sony|Virgin|Island|Roadrunner|Nuclear\sBlast
    |Century\sMedia|Metal\sBlade|SPV|Steamhammer|Brain|Vertigo|Chrysalis|Arista|MCA|A&M
    |Motown|Decca|Deutsche\sGrammophon|Philips|Telarc|Naxos|CBS|Music\sfor\sNations|Noise
    |Combat|Megaforce|Earache|Relapse|Napalm|AFM|Frontiers|Shrapnel|Mausoleum|Atco|Def\sJam
    |Interscope|Universal|Parlophone|Harvest|Charisma|Jive|Sire|Asylum|Capricorn|Casablanca)/x;

# A record catalog number: digits and capitals, at least three digits, no lowercase
our $CATNO
    = qr/^(?=(?:.*\d){3})(?=.*(?:[A-Z]|\d[ .\/-]\d|\d{5}))(?!(?:19|20)\d\d$)[A-Z0-9][A-Z0-9 .\/-]{2,24}$/;

# Release countries seen in catalog notes
our $COUNTRY
    = qr/^(?:japan(?:ese)?|usa|us|uk|eu|europe|germany|france|holland|netherlands|canada|brazil|korea|russia|italy|spain|sweden|australia|japan press)$/i;

# Parenthetical title noise from video rips, dropped outright
our $JUNK_PAREN
    = qr/^(?!.*(?:remix|remaster|acoustic|unplugged|session|cover|version\s+(?!officielle)))
    (?=.*\b(?:official|video|lyrics?|visuali[sz]er|audio|hd|hq|4k|1080p|720p|explicit|clean
    |full\s+song|full\s+album|out\s+now|free\s+download|high\s+quality|clip|mv)\b).*$/xi;

# Parenthetical or dash-suffix words that mark an edition or version: these become sub fields
our $EDITION = qr/remaster|deluxe|edition|anniversary|expanded|bonus|live|acoustic|demo
    |version|mix|edit|mono|stereo|instrumental|unplugged|reissue|single|ep\b|soundtrack
    |original\s+(?:motion\s+picture|movie|broadway|cast|score)|score|recording|session
    |radio|extended|re-?record|karaoke|cover|orchestral|piano|bootleg|tour/xi;

# Clean a text field: ASCII delimiters, straight quotes, single spaces
sub clean ($s) {
    $s //= q{};
    $s = NFC($s);
    $s =~ s/\p{Cf}//g;             # invisible marks (LRM, BOM, ZWJ)
    $s =~ s/[\x00-\x1f\x7f]/ /g;
    $s =~ s/\x{00A0}|\x{2002}|\x{2003}|\x{2009}|\x{200B}|\x{3000}/ /g;
    $s =~ tr/\x{2018}\x{2019}\x{201B}\x{2032}\x{FF07}\x{00B4}/'/;
    $s =~ tr/\x{201C}\x{201D}\x{201E}\x{2033}\x{FF02}/"/;
    $s =~ s/\x{29F8}|\x{2215}|\x{FF0F}|\x{2044}/\//g;
    $s =~ tr/\x{2010}\x{2011}/-/;
    $s =~ s/\s*[\x{2012}\x{2013}\x{2014}\x{2015}\x{2E3A}]\s*/ - /g;
    $s =~ s/\s*\x{FF1A}\s*/: /g;
    $s =~ s/\s*[\x{FF5C}\x{2022}\x{00B7}\x{2219}\x{25CF}]\s*/ - /g;
    $s =~ s/\x{FF1F}/?/g;
    $s =~ s/\x{FF01}/!/g;
    $s =~ s/\x{FF08}/(/g;
    $s =~ s/\x{FF09}/)/g;
    $s =~ s/\x{3010}/[/g;
    $s =~ s/\x{3011}/]/g;
    $s =~ s/\x{2026}/.../g;
    $s =~ s/\x{FF06}/&/g;
    $s =~ s/(\w)_ /$1: /g;         # "Saga_ Breaking Dawn" was a colon
    $s =~ s/\s+/ /g;
    $s =~ s/^\s+|\s+$//g;
    $s =~ s/^["'](.+)["']$/$1/;    # wholly quoted
    $s =~ s/\s+-$|^-\s+//g;
    return $s;
}

# Normalized comparison key: no case, accents, punctuation or leading "The"
sub key ($s) {
    $s = NFD(lc($s // q{}));
    $s =~ s/\p{Mn}//g;
    $s =~ s/&/ and /g;
    $s =~ s/^the\s+//;
    $s =~ s/,\s*the$//;
    $s =~ s/[^\p{L}\p{N}]+//g;
    return $s;
}

# True when a word is an all-caps acronym or roman numeral we should keep
sub keep_caps ($w) {
    return 1 if $w =~ /^[IVXLC]+[.,:;!?]?$/;
    return 1 if $w =~ /^\W*(?:[A-Z]\.){2,}\W*$/;    # U.S.A.
    return 1
        if $w =~ /^\W*[A-Z0-9&]{2,4}\W*$/ && $w !~ /^(?:THE|AND|OF|IN|ON|IS|IT|MY|ME|TO|A|AN)$/;
    return 0;
}

# Title case, Chicago Manual of Style (17th ed., 8.159), adapted for song titles:
#   * Capitalize the first and last word, the first word after a colon, dash,
#     "!", "?" or opening bracket, and the last word before a closing bracket.
#   * Lowercase articles (a, an, the), coordinating conjunctions (and, but, or,
#     nor, for), "to", "as", and prepositions of any length.
#   * A preposition that can also be an adverb (up, on, out...) is capitalized
#     when nothing follows for it to govern ("Come On Over", "Hold On to Me"),
#     and lowercased when a noun phrase follows ("Walk on the Wild Side").
#   * after/before/since/until/till are conjunctions before a subject pronoun
#     ("Until You Come Back") and prepositions otherwise ("Until the End").
#   * Hyphenated compounds capitalize each part ("Hip-Hop"), except small words
#     ("Up-to-Date") and the part after a prefix such as re- or anti-.
#   * Deliberate mixed case (iPhone, McCartney, AC/DC) is left alone; only
#     all-lowercase or Capitalized words change, so the result is idempotent.
our %ARTICLE = map {$_ => 1} qw/a an the/;
our %CONJ    = map {$_ => 1} qw/and but or nor for/;
our %PREP    = map {$_ => 1} qw/aboard about above across after against along amid among
    around as at atop before behind below beneath beside besides between beyond by
    despite down during except for from in inside into near of off on onto opposite out
    outside over past per since than through throughout till to toward towards under
    underneath until up upon versus via vs with within without/;
our %PARTICLE = map {$_ => 1} qw/about across along around by down in off on out over
    through up/;
our %SUBCONJ  = map {$_ => 1} qw/after before since until till/;
our %SUBJECT  = map {$_ => 1} qw/i you he she we they it i'm you're we're they're it's
    i've you've we've they've i'll you'll we'll they'll i'd you'd he's she's/;
# Name particles and contractions left exactly as written: "Chris de Burgh",
#   "Guns N' Roses", "Wendy O. Williams", "Viva la Vida"
our %KEEP     = map {$_ => 1} qw/da de del della der des di du la le n o van von y/;
our %PREFIX   = map {$_ => 1} qw/anti co de mid multi non post pre re semi sub un/;
our %SMALL    = (%ARTICLE, %CONJ, %PREP);

# Capitalize a word's first letter, leaving the rest alone
sub _cap ($w) {
    return $w =~ s/^([^\p{L}\p{N}]*)(\p{Ll})/$1\u$2/r;
}

# Case one hyphen-free word core; $small says it should be lowercase
sub _case_core ($core, $small) {
    return lc $core   if $small  && $core eq ucfirst lc $core;
    return _cap($core) if !$small && $core eq lc $core;
    return $core;
}

# Title-case a string, Chicago style, leaving deliberate mixed case alone
sub title_case ($s) {
    return $s unless length $s;
    my $letters = () = $s =~ /\p{L}/g;
    my $upper   = () = $s =~ /\p{Lu}/g;
    my $shouty  = $letters > 6 && $upper / $letters > 0.85 && $s =~ /\p{L}\s+\S*\p{L}/;    # one shouted word may be a name;
    my @w       = split / /, $s;
    my @parts   = map {[/^([^\p{L}\p{N}]*)(.*?)([^\p{L}\p{N}]*)$/s]} @w;
    my $brk     = 1;
    for my $i (0 .. $#w) {
        my ($pre, $core, $post) = @{$parts[$i]};
        if ($core eq q{}) {
            $brk = 1 if $w[$i] =~ /[-:(\[\/!?]/;
            next;
        }
        $core = lc $core
            if $shouty && $core !~ /^[IVXLC]+$/ && $core !~ /^(?:[A-Z]\.){2,}$/;
        $core = uc $core if $core =~ /^(?:\p{L}\.)+\p{L}?$/;    # U.S.A.
        my $lw   = lc $core;
        if ($KEEP{$lw} && !$brk) {
            $brk = 0;
            next;
        }
        my $last = $i == $#w || $post =~ /[)\]]/;
        my $next = $i < $#w ? lc($parts[$i + 1][1]) : q{};
        $next = q{} if $post =~ /[-:,;!?)\]]/ || ($i < $#w && $parts[$i + 1][0] =~ /[(\[]/);
        my $small = $SMALL{$lw} && !$brk && !$last && $pre !~ /[(\[]/;
        $small = 0 if $small && $PARTICLE{$lw} && ($next eq q{} || ($SMALL{$next} && !$ARTICLE{$next}));
        $small = 0 if $small && $SUBCONJ{$lw} && $SUBJECT{$next};
        # Each part of "Title/End Credits" is a word of its own
        my @s = split m{/}, $core, -1;
        for my $k (0 .. $#s) {
            my $sm = $k ? 0 : $small;
            my @h  = split /-/, $s[$k], -1;
            if (@h > 1 && $s[$k] !~ /^\d/) {
                my $pfx = $PREFIX{lc $h[0]};
                $h[0] = _case_core($h[0], $sm);
                for my $j (1 .. $#h) {
                    $h[$j] = _case_core($h[$j], $pfx || ($SMALL{lc $h[$j]} && $j < $#h));
                }
                $s[$k] = join '-', @h;
            }
            else {
                $s[$k] = _case_core($s[$k], $sm);
            }
        }
        $core = join '/', @s;
        $w[$i] = "$pre$core$post";
        $brk   = $post =~ /[:!?]$/ || $post =~ /[(\[]$/ ? 1 : 0;
    }
    return join q{ }, @w;
}

# Is this 11-char token plausibly a YouTube video id rather than a word?
sub ytid_like ($t) {
    return 0 unless $t =~ /^[A-Za-z0-9_-]{11}$/;
    return 0 if $t =~ /^[a-z]+$/ || $t =~ /^[A-Z][a-z]+$/ || $t =~ /^[A-Z]+$/;
    return 0 if $t =~ /^\d+$/;
    return 1 if $t =~ /\d|_|[a-z].*[A-Z]|[A-Z].*[A-Z]/;
    return 0;
}

# Pull a YouTube id off the end of a file stem; returns (stem, ytid)
sub ytid_from_stem ($stem) {
    return ($1, $2)
        if $stem =~ /^(.*?)\s*\[([A-Za-z0-9_-]{11})\]$/ && ytid_like($2);
    return ($1, $2)
        if $stem =~ /^(.*\S)-([A-Za-z0-9_-]{11})$/ && ytid_like($2);
    return ($stem, q{});
}

# Split a comment into ordered key/value pairs and free text
#   Returns {kv => [[k, v], ...], text => [lines], ytid => id}
sub parse_comment ($c) {
    my $r = {kv => [], text => [], ytid => q{}};
    $c //= q{};
    $c =~ s/\r//g;
    for my $line (split /\n|\s{2,}(?=[A-Z][\w-]{1,20}:\s)/, $c) {
        $line = clean($line);
        next unless length $line;
        next if $line =~ /^(?:[0-9A-F]{8}\s*){4,}/i;                      # iTunNORM / iTunSMPB
        next if $line =~ /^(?:none|null|comment|0|-|\.|track\s*\d+)$/i;
        next if $line =~ /^(?:https?:\/\/|www\.)\S+$/i;
        next
            if $line
            =~ /created by grip|exact ?audio ?copy|encoded (?:by|with)|ripped by|lame\s*\d|^\s*vbr\s*$/i;
        while ($line =~ s/\s*\bYTID:\s*([A-Za-z0-9_-]{11})\b\s*//i) {
            $r->{ytid} ||= $1;
        }
        while ($line =~ s/\s*\[([A-Za-z0-9_-]{11})\]\s*// && ytid_like($1)) {
            $r->{ytid} ||= $1;
        }
        if ($line =~ /^([A-Za-z0-9_-]{11})$/ && ytid_like($1)) {
            $r->{ytid} ||= $1;
            next;
        }
        next unless length $line;
        if ($line =~ /^([A-Z][\w -]{1,24}?):\s+(.+)$/i) {
            push @{$r->{kv}}, [ucfirst($1), $2];
            next;
        }
        push @{$r->{text}}, $line;
    }
    return $r;
}

# Split "title" into parts: (title, subtitle, featuring, year)
sub split_title ($t) {
    my $sub  = q{};
    my $feat = q{};
    my $year = q{};
    my @subs;
    $t = clean($t);
    if ($t =~ s/\s+---\s+(.+)$//) {    # our own subtitle marker
        push @subs, $1;
    }
    $t =~ s/^\d{1,3}\s*[-.]\s+(?=\S)//;                      # leading track number
    $t =~ s/^\d{2}\s+(?=\D)//;
    $t =~ s/(?:\.(?:mp3|m4a|ogg|wav|flac|wma))+$//i;         # one or more extensions
    $t =~ s/-[A-Za-z0-9_-]{11}$// if $t =~ /[-_][A-Za-z0-9_]*\d[A-Za-z0-9_-]*$/;    # yt id suffix
    $t =~ s/,?\s*www\.\S+\.(?:com|net|org|ru|info)\b//ig;    # download-site stamps
    $t =~ s/\s*#\w+//g;                                      # hashtags
    $t =~ s/\s+-\s*$//;

    while ($t =~ /^(.+)\s+-\s+([^-]+)$/) {
        my ($head, $tail) = ($1, $2);
        last unless $tail =~ $JUNK_PAREN;
        $t = $head;
    }
    if ($t =~ s/\s*[\(\[]\s*(?:feat\.?|ft\.?|featuring|with)\s+([^\)\]]+)[\)\]]//i) {
        $feat = $1;
    }
    elsif ($t =~ s/\s+(?:feat\.?|ft\.?|featuring)\s+(.+?)(?=\s*[\(\[]|\s+-\s|$)//i) {
        $feat = $1;
    }
    for (1 .. 4) {
        last unless $t =~ s/\s*[\(\[]([^\(\)\[\]]+)[\)\]]\s*$//;
        my $p = clean($1);
        next if $p =~ $JUNK_PAREN;
        if ($p =~ /^(?:19|20)\d\d$/) {
            $year ||= $p;
            next;
        }
        unshift @subs, $p;
    }
    if ($t =~ /^(.+?)\s+-\s+(.+)$/) {
        my ($head, $tail) = ($1, $2);
        if ($tail =~ $EDITION && length($tail) < 40) {
            $t = $head;
            unshift @subs, $tail;
        }
    }
    $t =~ s/\s*[\(\[]\s*\)?\s*$//;
    for my $i (reverse 0 .. $#subs) {
        next unless $subs[$i] =~ /^(?:feat\.?|ft\.?|featuring)\s+(.+)$/i;
        $feat ||= $1;
        splice(@subs, $i, 1);
    }
    @subs = grep {length && $_ !~ $JUNK_PAREN && lc ne 'audio' && lc ne 'video'} @subs;
    my %seen;
    @subs = grep {!$seen{lc $_}++} @subs;
    $sub  = join ' - ', @subs;
    return (clean($t), clean($sub), clean($feat), $year);
}

# Split an album string into its parts
#   Returns {album, subalbum, disc, discs, label, catalog, country, year, track}
sub split_album ($a) {
    my $r = {map {$_ => q{}} qw/album subalbum disc discs label catalog country year track/};
    my @subs;
    $a = clean($a);
    if ($a =~ /^\d{1,3}$/) {
        $r->{track} = int $a;
        return $r;
    }
    if ($a =~ s/\s+---\s+(.+)$//) {
        push @subs, $1;
    }
    #<<<
    if ($a =~ s/\s*\[\s*((?:18|19|20)\d\d)\s+($LABELS|[A-Z][\w&.']+)\s+([^\]]*\d[^\]]*)\]\s*(\w+)?\s*$//) {
        $r->{year}    ||= $1;
        $r->{label}   = $2;
        $r->{catalog} = $3;
        $r->{country} = $4 // q{};
    }
    #>>>
    if ($a =~ s/\s*[,\(\[]\s*($LABELS)\s*[,:]?\s*([A-Z]{0,6}[\s-]?\d[\w .\/-]*\d)\s*[\)\]]?\s*$//) {
        $r->{label}   = $1;
        $r->{catalog} = $2;
    }
    elsif ($a =~ s/,\s*([A-Z][\w&.' ]{1,25}?),\s*([A-Z]{0,6}[\s-]?\d[\d .\/-]{3,}\d(?:-\d)?)\s*$//)
    {
        $r->{label}   = $1;
        $r->{catalog} = $2;
    }
    if ($a
        =~ s/[\s,:-]*[\(\[]?\b(?:CD|Disc|Disk)\s*(\d{1,2})(?:\s*(?:of|\/)\s*(\d{1,2}))?\b[\)\]]?//i)
    {
        $r->{disc}  = int $1;
        $r->{discs} = $2 ? int $2 : q{};
    }
    for (1 .. 4) {
        if ($a =~ s/\s*[\(\[]\s*((?:18|19|20)\d\d)\s*[\)\]]\s*$//) {
            $r->{year} ||= $1;
            next;
        }
        last unless $a =~ s/\s*[\(\[]([^\(\)\[\]]+)[\)\]]\s*$//;
        my $p = clean($1);
        next if $p =~ $JUNK_PAREN;
        unshift @subs, $p;
    }
    if ($a =~ /^(.+?)\s*(?:\s-\s|:\s)\s*(.+)$/) {
        my ($head, $tail) = ($1, $2);
        if ($tail =~ $EDITION && length($tail) < 60) {
            $a = $head;
            unshift @subs, $tail;
        }
    }
    if ($a
        =~ s/[\s-]+((?:The\s)?Original\s(?:Motion\sPicture|Movie|Television)\s?Sound\s?track)$//i)
    {
        push @subs, $1;
    }
    $a =~ s/\s*[-,:]\s*$//;
    @subs = map {split / - /} @subs;
    my @keep;
    for my $s (@subs) {
        if ($s =~ /^CD\s*-?\s*(\d{1,2})$/i) {
            $r->{disc} ||= int $1;
            next;
        }
        my @c = map {clean($_)} split /\s*,\s*/, $s;
        if (@c && $c[-1] =~ $CATNO) {
            $r->{catalog} ||= pop @c;
            for my $x (@c) {
                if ($x =~ $COUNTRY) {
                    $r->{country} ||= $x;
                    next;
                }
                $r->{label} ||= $x;
            }
            next;
        }
        push @keep, $s;
    }
    $r->{album}    = clean($a);
    $r->{subalbum} = clean(join ' - ', grep {length} @keep);
    return $r;
}

# Split "Artist feat. Guest" into (artist, featuring)
sub split_artist ($a) {
    $a = clean($a);
    return ($1, $2)
        if $a
        =~ /^(.+?)\s*[\(\[]?\s*\b(?:feat\.\s*|feat\s+|ft\.\s*|ft\s+|featuring\s+|with vocals by\s+|vocals by\s+)(.+?)[\)\]]?$/i;
    return ($a, q{});
}

# The leading credited artist of "A & B", "A, B and C", "A x B"
sub lead_artist ($a) {
    my @p = split /\s*(?:\s&\s|\s+and\s+|,\s*|;\s*|\s+x\s+|\s+vs\.?\s+|\s+with\s+|\s*\/\s*)\s*/i,
        $a;
    return $p[0] // $a;
}

# The artist for a compilation track's file name: a known act whole, two
#   credited names as "A and B", three or more as the lead name alone.
#   $whole is a hashref of key()s of acts known to be one name.
sub file_artist ($a, $whole = {}) {
    return $a if !length $a || $whole->{key($a)};
    my @p = grep {length} map {s/^(?:and|und|&)\s+//ir}
        split /\s*(?:\s&\s|\s+and\s+|\s+und\s+|,\s*|;\s*|\s+x\s+|\s+vs\.?\s+|\s+with\s+|\s*\/\s*)\s*/i,
        $a;
    return $a    if @p < 2;
    return $p[0] if @p > 2;
    return "$p[0] and $p[1]";
}

# Read the known-act list tuneup writes, one artist name per line
sub read_whole ($file) {
    my %w;
    open(my $fh, '<:utf8', $file) or return \%w;
    while (my $l = <$fh>) {
        chomp $l;
        $w{key($l)} = 1 if length $l && $l !~ /^#/;
    }
    return \%w;
}

# Map one free-form genre token to a canonical genre, or ''
sub map_genre ($tok) {
    $tok = clean($tok);
    return q{}
        if $tok =~ /^(?:unknown|other|misc\w*|none|genre|default|\(\d+\)|\d+|www\..*|.*\.com)$/i;
    return q{} unless length $tok;
    return q{} if $tok =~ /^(?:instrumental|world|vocal)$/i;
    for my $r (@GENRE_RULES) {
        return $r->[1] if $tok =~ $r->[0];
    }
    return q{};
}

# Split a raw genre string into tokens
sub genre_tokens ($g) {
    $g //= q{};
    return grep {length} map {clean($_)} split /\s*(?:\||;|,|\/|\x00)\s*/, $g;
}

# Rhythmbox 1-5 stars to POPM byte (Windows Media Player scale)
sub stars_to_popm ($s) {
    return (0, 1, 64, 128, 196, 255)[$s] // 0;
}

# POPM byte to 0-5 stars
sub popm_to_stars ($p) {
    return 0 unless $p;
    return $p < 32 ? 1 : $p < 96 ? 2 : $p < 160 ? 3 : $p < 224 ? 4 : 5;
}

# Make a string safe as one path component
sub path_part ($s, $max = 180) {
    $s = clean($s);
    $s =~ s/\//-/g;
    $s =~ s/[\x00-\x1f]//g;
    $s =~ s/^\.+//;
    $s =~ s/[.\s]+$//;
    $s = '_' unless length $s;
    while (length(Encode::encode('UTF-8', $s)) > $max) {
        chop $s;
    }
    $s =~ s/[.\s]+$//;
    return $s;
}

# Split on " - " that is not inside parentheses or brackets
sub split_top ($s) {
    my @p;
    my $depth = 0;
    my $cur   = q{};
    my @c     = split //, $s;
    for (my $i = 0; $i < @c; $i++) {
        $depth++ if $c[$i] =~ /[(\[]/;
        $depth-- if $c[$i] =~ /[)\]]/ && $depth > 0;
        if (!$depth && substr($s, $i, 3) eq q{ - }) {
            push @p, $cur;
            $cur = q{};
            $i += 2;
            next;
        }
        $cur .= $c[$i];
    }
    push @p, $cur;
    return grep {length} @p;
}

# Parse a file stem with no tags: returns (artist, album, title)
#   Handles "Artist - Title", "Artist - Album - Title" and YouTube's "Title - Blurb | Channel"
sub parse_name ($raw) {
    my $s    = $raw;
    my $chan = q{};
    if ($s =~ /^(.*\S)\s*[\x{FF5C}|]\s*([^\x{FF5C}|]+)$/) {
        my ($h, $t) = ($1, $2);
        my @w = split /\s+/, $t;
        if (@w <= 5 && $t !~ /official|video|lyric|audio|remaster|live|cover|#/i) {
            $chan = clean($t);
            $s    = $h;
        }
    }
    $s = clean($s);
    $s =~ s/^\d{1,3}\s*[-.]\s+//;
    my @p = split_top($s);
    return ($chan, q{},   $p[0]) if $chan;
    return (q{},   q{},   $p[0]) if @p == 1;
    return ($p[0], q{},   $p[1]) if @p == 2;
    return ($p[0], $p[1], join(q{ - }, @p[2 .. $#p]));
}

# Artist strings that are clearly not an artist: broken parses of old file names
sub bad_artist ($a) {
    if ($a =~ m{/}) {
        for my $part (split m{\s*/\s*}, $a) {
            return 1 if bad_artist($part);
        }
    }
    return 1 if ($a =~ tr/(//) != ($a =~ tr/)//) || ($a =~ tr/[//) != ($a =~ tr/]//);
    return 1 if $a =~ /\.(?:mp3|m4a|ogg|wav)$/i;
    return 1 if $a =~ /^(?:feat\.?|ft\.?|featuring)\b/i;
    return 1 if $a =~ /^[^(]*\)|\([^)]*$|^[^\[]*\]|\[[^\]]*$/;
    return 1
        if $a
        =~ /^(?:\d{4}\s+)?(?:soundtrack|score|remaster(?:ed)?|instrumental|theme|version|ost|original score|end credits|main title|bonus track)(?:\s+(?:version|album|theme))?$/i;
    return 1 if $a =~ /^(?:(?:19|20)\d\d\s+)?(?:\d{4}\s+)?remaster(?:ed)?$/i;
    return 1 if $a =~ /^(?:score|film|movie|trailer) version$/i;
    return 0;
}

# Edit distance between two short strings
sub lev ($s, $t) {
    my @d = (0 .. length $t);
    for my $i (1 .. length $s) {
        my @n = ($i);
        for my $j (1 .. length $t) {
            my $c = substr($s, $i - 1, 1) eq substr($t, $j - 1, 1) ? 0 : 1;
            push @n, List::Util::min($d[$j] + 1, $n[$j - 1] + 1, $d[$j - 1] + $c);
        }
        @d = @n;
    }
    return $d[-1];
}

1;
