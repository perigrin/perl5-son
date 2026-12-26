# ABOUTME: `my (@segs, $lit) = ()` -- two targets, no value (Assign's `targets` counts them) -- is rendered as itself,
# ABOUTME: not `@segs = ($lit)`, which put an undef in the array (Chalk::Regex::Graph's replacement).

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

use SoN::Deparse;

my $dir = tempdir(CLEANUP => 1);

sub run_perl ($src) {
    my $f = "$dir/r." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $out = qx(/usr/bin/timeout 10 $^X $f 2>/dev/null); unlink $f; return $out;
}

sub graph_of ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    unlink $f; return eval { Sereal::Decoder->new->decode($j) };
}

sub producer_stderr () {
    open my $fh, '<', "$dir/err" or return ''; local $/; return <$fh> =~ s/^\S+ syntax OK\n//mr;
}

sub round_trips ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src);
    my $err  = producer_stderr();
    is $err, '', "$name: the producer says nothing";
    if (!$data) { fail "$name: translates"; return }
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    unless (defined $out) {
        my $g = $d->gap // '(no reason)'; $g =~ s/\n.*//s;
        fail "$name: renders"; diag $g; return;
    }
    my $got = run_perl($out);
    is $got, $want, $name
        or diag "--- emitted ---\n$out--- got ---\n$got--- want ---\n$want";
}


# `($P) = @_` INTO A DECLARED SCALAR -- a package scalar or an earlier `my` --
# is not the padrange form, so nothing bound the targets: one target was
# stored the whole @_ (its count, 1 for "abc") and two were dropped.
round_trips( 'use v5.42; sub f { my ( @segs, $lit ) = (); $lit = ""; push @segs, "a"; $lit .= "b"; print scalar(@segs), "@segs $lit\n" } f();', 'an array and a scalar' );
round_trips( 'use v5.42; sub f { my ( @segs, $lit ) = (); my $g = sub { push @segs, $lit; $lit = "" }; $lit = "b"; $g->(); print scalar(@segs), "@segs|$lit\n" } f(); f();', 'both captured' );
round_trips( 'use v5.42; sub f { my ( $x, $y ) = (); $x //= 1; $y .= "z"; print "$x$y\n" } f();', 'two scalars' );
round_trips( 'use v5.42; sub f { my ( %h, @l ) = (); $h{a} = 1; push @l, 2; print %h, @l, "\n" } f();', 'a hash and an array' );

done_testing;
