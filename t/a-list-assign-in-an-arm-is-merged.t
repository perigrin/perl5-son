# ABOUTME: `if ( $n && ( my ( $c, $l ) = f() ) )`: where the arm did not run $c is undef, so what is
# ABOUTME: read after it is a merge. Also: references to arrays made each pass, and evals over loops.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub translate ($src) {
    my $f = "$dir/g.pl";
    open my $fh, '>', $f or die $!; print $fh "use v5.42;\n$src"; close $fh;
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    open my $e, '<', "$dir/err" or die $!;
    my $w = eval { Sereal::Decoder->new->decode($wire) };
    return ( $w ? ( $w->{methods}{'main::f'} // {} )->{nodes} : undef, join '', <$e> );
}
my $two = "sub two (\$p) { return ( \$p, [ 1, 2 ] ) }\n";

# The variables merged with an undef where the arm was skipped.
sub merged ($nodes) {
    my %by = map { $_->{id} => $_ } ( $nodes // [] )->@*;
    my %v;
    for my $phi ( grep { $_->{op} eq 'Phi' } values %by ) {
        my @in = map { $by{$_} } $phi->{inputs}->@*;
        next unless grep { $_->{op} eq 'Constant' && $_->{fields}{const_type} eq 'undef' } @in;
        $v{ $_->{fields}{symbol} } = 1 for grep { $_->{op} eq 'LexicalAccess' } @in;
    }
    return join ' ', sort keys %v;
}
for my $src (
    # (an elsif's condition is a statement of its own; its `my` is written again only where it ran)
    'sub f ($n) { my @o; if ( $n == 9 ) { @o = 1 } elsif ( $n && ( my ( $c, $l ) = two($n) ) ) { @o = map { $_ + 1 } @$l; push @o, $c } return "@o" } f(1)',
) {
    my ( $nodes, $err ) = translate("$two$src;\n");
    is merged($nodes), 'c l', $src or diag $err;
}
{
    my ( $nodes, $err ) = translate("$two" . 'sub f ($n) { if ( $n && ( my ( $c, $l ) = two($n) ) ) { return "$c$l" } else { return $c // $l } } f(1);');
    is merged($nodes), 'c l', 'read in the else' or diag $err;
}

# An array or hash a reference is taken of is a new one each pass, as a scalar is.
for my $src ( 'my @k = ($n); push @s, \@k', 'my %k = ( a => $n ); push @s, \%k', 'my $k = $n; push @s, \$k' ) {
    my ( $nodes, $err ) = translate("sub f (\@n) { my \@s; for my \$n (\@n) { $src } return \\\@s } f(1);\n");
    is scalar( grep { $_->{op} eq 'Ref' && $_->{fields}{fresh_each_pass} } ( $nodes // [] )->@* ), 1, "one reference made each pass: $src" or diag $err;
}

# The alias a foreach takes of its element cannot die, so an eval is not said to.
{
    my ( $nodes, $err ) = translate( 'sub f (@x) { my $s = 0; my $ok = eval { for (@x) { $s += look(); die "big\n" if $s > 5 } 1 }; return $s } sub look { return length $_ } f(1);' );
    ok $nodes, 'an eval over a loop' or diag $err;
    is [ grep { $_->{fields}{eval_may_die} } ( $nodes // [] )->@* ], [], '... has no node that may die with no way out';
}

done_testing;
