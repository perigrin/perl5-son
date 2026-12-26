# ABOUTME: A ?: a foreach, map or grep aliases (OPf_MOD) is a place-select on the wire: a TernaryExpr,
# ABOUTME: stamped List, of each arm's places -- an element a vivifying Subscript place, an array itself.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::Wire ();
use lib 'lib';

my $dir = tempdir( CLEANUP => 1 );
sub wire ($src) {
    my $f = "$dir/p.pl";
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    open my $e, '<', "$f.err" or die $!;
    return ( ( $json ? SoN::Wire::by_name(Sereal::Decoder->new->decode($json)) : undef ), join( '', <$e> ) );
}
# (FOUND SELF-HOSTING: chalk's WireReads.pm, `... for grep { defined } ref $in->[$i] ? $in->[$i]->@* : $in->[$i]`)
my ( $w, $err ) = wire('use v5.36; my @a = (1, 2); my $c = shift // 1; for my $x ($c ? @a : $a[0]) { $x .= "!" } print "@a\n";');
unlike $err, qr/GAP/, 'a foreach over a ?: of an array and its element: translates';
my $g = $w->{methods}{'main::__PROGRAM__'};
ok $g, 'the program has a graph';
my %by = map { $_->{id} => $_ } $g->{nodes}->@*;
my @sel = grep { $_->{op} eq 'TernaryExpr' && ( $_->{stamp} // '' ) eq 'List'
    && grep { defined && $by{$_} && $by{$_}{op} eq 'Subscript' && $by{$_}{fields}{place} && $by{$_}{fields}{vivify} } $_->{inputs}->@[ 1, 2 ] } $g->{nodes}->@*;
is scalar @sel, 1, 'one place-select: its element arm a vivifying place, stamped List';

($w, $err) = wire('use v5.36; my %c; my $in = [2, [3]]; for my $i (0, 1) { push $c{$_}->@*, $i for grep { defined } ref $in->[$i] ? $in->[$i]->@* : $in->[$i] } print join(",", sort keys %c), "\n";');
unlike $err, qr/GAP/, 'the WireReads shape (a foreach over a grep over one, the body pushing): translates';

($err) = ( wire('use v5.36; my @a = (1, 2); my $c = shift // 1; my $r = \($c ? $a[0] : $a[1]); $$r = 9; print "@a\n";') )[1];
like $err, qr/GAP: a ternary whose arm stores an element is an lvalue/, 'an lvalue ?: no loop aliases (a reference): still refused';
done_testing;
