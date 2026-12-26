# ABOUTME: a closure made in a loop over a variable the loop renews each pass keeps that pass's
# ABOUTME: variable: its MakeCell says fresh_each_pass, never a refusal; an outer variable's does not.
use 5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub wire ($src) {
    my $f = "$dir/p.pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err);
    open my $e, '<', "$dir/err" or die $!;
    my $err = do { local $/; <$e> };
    return ( scalar( eval { Sereal::Decoder->new->decode($j) } ), $err );
}
sub cells ($w) {
    my @c;
    my $walk; $walk = sub ($x) {
        if (ref $x eq 'HASH') {
            push @c, $x->{fields} // {} if ( $x->{op} // '' ) eq 'MakeCell';
            $walk->($_) for values %$x;
        }
        elsif (ref $x eq 'ARRAY') { $walk->($_) for @$x }
    };
    $walk->($w->{methods}{'main::__PROGRAM__'} // {});
    return @c;
}

for my $case (
    [ 'a foreach body', q{my @f; for my $i (1..3) { my $y = $i * 10; push @f, sub { $y } } print join(",", map { $_->() } @f), "\n";} ],
    [ 'a while body',   q{my @f; my $i = 0; while ($i < 3) { my $y = $i; push @f, sub { $y }; $i++ } print join(",", map { $_->() } @f), "\n";} ],
) {
    my ($name, $src) = @$case;
    my ($w, $err) = wire($src);
    unlike $err, qr/GAP/, "$name: not refused";
    my @c = cells($w);
    is scalar(@c), 1, "$name: one cell";
    ok $c[0]{fresh_each_pass}, "$name: made anew each pass";
}

# AN OUTER VARIABLE captured in a loop is one variable for every pass: no mark.
{
    my ($w, $err) = wire(q{my $x = 1; my @f; for my $i (1..2) { push @f, sub { $x } } $x = 5; print $f[0]->(), "\n";});
    my @c = cells($w);
    ok !( grep { $_->{fresh_each_pass} } @c ), 'an outer variable: not made anew each pass';
}

done_testing;
