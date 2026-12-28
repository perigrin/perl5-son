# ABOUTME: A foreach's variable, passed to a call beside a reference, then an item of an inner foreach's or map's list, is
# ABOUTME: the element it aliases: not a `my` slot nothing stores (it read as undef: found compiling T2 with itself).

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

my $subs = 'sub t { return 0 } sub u { $_[0] .= "u"; return 0 } my %h; ';
for my $case (
    [ 'a foreach item',            '$o .= "$_;" for $c, 9;' ],
    [ 'the only item',             '$o .= "$_;" for ($c);' ],
    [ 'beside an array',           'my @m = (8); $o .= "$_;" for $c, @m;' ],
    [ 'a map item',                '$o .= join ",", map { "<$_>" } $c, 9;' ],
    [ 'a grep item',               '$o .= join ",", grep { $_ > 1 } $c, 9;' ],
    [ 'in an arm of a choice',     '$o .= "$_;" for $h{x} ? $c : 4, $c ? $c : 3;' ],
    [ 'after the array is shifted', 'shift @at if $c eq "1"; $o .= "$_;" for $c, 9;' ],
    [ 'handed on to a sub that stores it', 'u($_) for $c, my $t = 9; $o .= $c;' ],
) {
    my ( $name, $body ) = @$case;
    round_trips( $subs . 'my @at = ( 1, 5, 6 ); my $o = ""; for my $c (@at) { t( $c, \%h ); ' . $body . ' } print "$o @at\n";' . "\n", $name );
    round_trips( $subs . 'sub f (@at) { my $o = ""; for my $c (@at) { u( $c, \%h ); ' . $body . ' } return "$o @at\n" } print f( 1, 5, 6 );' . "\n", "$name, in a sub, stored by the call" );
}

done_testing;
