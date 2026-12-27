# ABOUTME: The deparser spells a loop's AliasList as references to its scalars, taken once before the loop:
# ABOUTME: a store through the iterator is the aggregate's, and moving the aggregate moves nothing walked.
use v5.42.0;
use Test2::V0;
use FindBin ();
use lib "$FindBin::Bin/lib";
use WireText;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

my $dir = tempdir( CLEANUP => 1 );
sub run_perl ($src) {
    open my $fh, '>', "$dir/r.pl" or die $!; print $fh $src; close $fh;
    return scalar qx(timeout 10 $^X $dir/r.pl 2>/dev/null);
}
for my $c (
    [ 'a store, over a reverse',          'for my $x (reverse @a) { $x .= "y"; $o .= $x }' ],
    [ 'a store, over a sort',             'for my $x (sort { $a <=> $b } @a) { $x .= "y"; $o .= $x }' ],
    [ 'a store, over a reverse of a sort', 'for my $x (reverse sort { $a <=> $b } @a) { $x .= "y"; $o .= $x }' ],
    [ 'a callee that stores',             'sub f { $_[0] .= "z" } for my $x (sort { $a <=> $b } @a) { f($x); $o .= $x }' ],
    [ 'an element stored by name, over a sort',    'for my $x (sort { $a <=> $b } @a) { $a[0] = 9; $o .= "$x;" }' ],
    [ 'an element stored by name, over a reverse', 'for my $x (reverse @a) { $a[1] = 9; $o .= "$x;" }' ],
    [ q(an element of a package array stored by name, over a sort), q(our @p = (3, 1, 2); for my $x (sort { $a <=> $b } @p) { $p[0] = 9; $o .= "$x;" } $o .= "@p";) ],
    [ 'a value stored by name, over a sort',       'for my $x (sort { $a <=> $b } values %h) { $h{p} = 9; $o .= "$x;" }' ],
    [ 'values, sorted, each stored',      'for my $x (sort { $a <=> $b } values %h) { $x++; $o .= $x }' ],
    [ 'stored by a callee and the body, over a reverse', 'sub g { $a[$_]++ for 0 .. 2 } for my $x (reverse @a) { g(); print $x; $x = 0 }' ],
    [ 'stored by a callee and the body, over a slice', 'sub g { $a[$_]++ for 0 .. 2 } for my $x (@a[2, 0]) { g(); $x *= 2; print $x }' ],
    [ 'stored by a callee and the body, over sorted values', 'sub g { $h{$_}++ for qw(p q) } for my $x (sort { $a <=> $b } values %h) { g(); print $x; $x = 0 }' ],
    [ 'in a loop, its list made again',   'for my $n (1, 2) { for my $x (reverse @a) { $x += $n; $o .= "$x;" } }' ],
    [ 'a map over a shifted array',       '$o = join ",", map { shift @a; $_ } @a;' ],
) {
    my ( $name, $body ) = @$c;
    my $src = qq{my \@a = (3, 1, 2); my \%h = (p => 7, q => 5); my \$o = "";\n$body\nprint "\$o|\@a|\$h{p}\$h{q}\\n";\n};
    my $want = run_perl($src);
    my $j    = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $dir/r.pl 2>$dir/err);
    like wire_text($j), qr/"AliasList"/, "$name: the wire walks an AliasList";
    my $d   = SoN::Deparse->new;
    my $out = $j ? $d->render( Sereal::Decoder->new->decode($j) ) : undef;
    is defined $out ? run_perl($out) : 'GAP: ' . ( $d->gap // '' ), $want, $name or diag $out // '';
}
done_testing;
