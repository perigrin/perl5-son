# ABOUTME: A string Constant holding a character above U+007F reaches the wire with exactly its
# ABOUTME: characters: a decoded literal, a byte string, and an escape that is no valid UTF-8.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

# strings($src) -> the string Constants of the program $src (its bytes)
sub strings ($src) {
    state $n = 0;
    my $f = "$dir/w" . ++$n . '.pl';
    open my $fh, '>:raw', $f or die $!;
    print $fh $src;
    close $fh;
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal,package=main $f 2>/dev/null) );
    return [ grep { /[^\x00-\x7f]/ } map { $_->{fields}{value} // '' } grep { $_->{op} eq 'Constant' } $w->{methods}{'main::__PROGRAM__'}{nodes}->@* ];
}

is strings(qq{use utf8; my \$s = "caf\xc3\xa9"; print length(\$s), "\\n";}), ["caf\x{e9}"], 'a literal under use utf8 is characters';
is strings(qq{use utf8; my \$s = "\xe2\x98\xba"; print length(\$s), "\\n";}), ["\x{263a}"], '... above U+00FF too';
is strings(qq{my \$s = "caf\xc3\xa9"; print length(\$s), "\\n";}), ["caf\xc3\xa9"], 'without it, the bytes of the source';
# (perl's own t/comp/parser.t holds one, and its point is the bytes)
is strings(q{my $s = "q\xff\x80"; print length($s), "\n";}), ["q\x{ff}\x{80}"], 'a string that is no valid UTF-8 keeps its characters';

done_testing;
