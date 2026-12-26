# ABOUTME: A class's ADJUST block (and field initialiser) closes over the file's `my` variables
# ABOUTME: as a method does: the program reads such a `my` as shared storage, not as its constant.

use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';
use Sereal::Decoder ();
use SoN::MOP::Type ();

# THE DEFECT (sixth final audit, U6, 13 probes: u/uj01, uj02, uj04, uj23,
# uj30, uf05, uf15, uo55, uo57, uo60, uo62, uo64): _file_lexicals_shared
# found the subs that close over the file's lexicals by stash and by phase,
# and an ADJUST block is in neither -- it hangs off the class. The block's
# graph said `shared`; the program read `my $n = 0` as the Constant 0 after
# `P->new` ran `$n++`. Capture is by OUTSIDE, whatever made the CV.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub nodes ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o "use v5.38; use experimental 'class'; $src";
    close $o;
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) );
    return $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
}

for my $c (
    [ 'my $n = 0; class P { ADJUST { $n++ } } P->new for 1..3; say $n;',                    'n' ],
    [ 'my $log = ""; class P { ADJUST { $log .= "a" } } P->new; say $log;',                 'log' ],
    [ 'my $top = 5; class P { field $v; ADJUST { $v = $top } method v { $v } } say P->new->v;', 'top' ],
    [ 'class P { my $next = 1; field $id; ADJUST { $id = $next++ } method id { $id } } say P->new->id;', 'next' ],
) {
    ok( ( grep { $_->{op} eq 'LexicalAccess' && $_->{fields}{symbol} eq $c->[1] && $_->{fields}{shared} } nodes( $c->[0] ) ),
        "\$$c->[1] is shared: $c->[0]" );
}

done_testing;
