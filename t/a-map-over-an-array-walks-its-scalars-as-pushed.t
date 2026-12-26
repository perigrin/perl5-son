# ABOUTME: A map or grep over an array whose block calls an unknown callee walks an AliasList --
# ABOUTME: the array's element scalars, taken before the loop -- as perl walks what it pushed.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# FOUND COMPILING CHALK'S lib/: 53 subs (Chalk::IR::UseInfo::id's
# `map { ... $_->value() ... } $args->@*`) were refused because the block
# calls a method no one can see into, which may shift the array. perl pushes
# the element scalars before the block runs: a shift there leaves perl's list
# whole (`1,2,3 left 0`), and a store into an element is seen through the
# alias (`1,2,99`). The wire says so with one node made before the loop, an
# AliasList of the array; the loop counts it and reads its elements.

my $dir = tempdir( CLEANUP => 1 );
sub produce ($src) {
    my $f = "$dir/g" . int( rand 1e9 ) . '.pl';
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $err  = do { open my $e, '<', "$dir/err" or die; local $/; <$e> } =~ s/^\S+ syntax OK\n//mr;
    return ( $json, $err );
}
sub ops ($json) {
    my $j = eval { Sereal::Decoder->new->decode($json) } // return {};
    my %n;
    $n{ $_->{op} }++ for map { $_->{nodes}->@* } values $j->{methods}->%*;
    return \%n;
}

my $pre = <<'P';
package O; sub new { bless {v=>$_[1]}, $_[0] } sub value { $_[0]{v} }
sub shifter { shift @$main::r; $_[0]{v} } sub poke { $main::r->[2] = 99; $_[0]{v} }
package main;
our $r = [ O->new(1), O->new(2), O->new(3) ];
P
my %case = (
    'a method the block calls'           => [ value   => 'print join(",", map { $_->$m() } @$r), "\n";' ],
    'a method that shifts the array'     => [ shifter => 'print join(",", map { $_->$m() } @$r), " left ", scalar(@$r), "\n";' ],
    'a method that stores an element'    => [ poke    => 'print join(",", map { ref($_) ? $_->$m() : $_ } @$r), "\n";' ],
    'a block that writes its alias'      => [ value   => 'my @o = map { my $v = $_->$m(); $_ = $v * 10; $_ } @$r; print "@o | @$r\n";' ],
    # (a grep whose block calls an unknown callee may write \$_: refused apart)
    'grep over it, a block that pushes' => [ value => 'print join(",", map { $_->{v} } grep { push @$r, { v => 9 } if $_->{v} == 1; $_->{v} > 1 } @$r), " left ", scalar(@$r), "\n";' ],
);
for my $name ( sort keys %case ) {
    my ( $m, $body ) = $case{$name}->@*;
    my $src = $pre . qq{my \$m = "$m";\n$body\n};
    my ( $json, $err ) = produce($src);
    is $err, '', "map or grep over an array, $name: not refused";
    ok ops($json)->{AliasList}, '... its list an AliasList';
}

# A FOREACH over a lone array walks it live, as perl does: no AliasList.
my ( $json, $err ) = produce( $pre . 'for my $o (@$r) { print $o->{v} } print "\n";' . "\n" );
ok !ops($json)->{AliasList}, 'a foreach over an array walks the array itself';

# THE DEPARSER takes references to them before its loop: rendered as the
# array, its loop read the array live each pass.
my $src = $pre . qq{my \$m = "shifter";\n$case{'a method that shifts the array'}[1]\n};
( $json, $err ) = produce($src);
my $d   = SoN::Deparse->new;
my $out = $d->render( Sereal::Decoder->new->decode($json) ) // '';
my @ran = map { open my $h, '>', "$dir/run.pl" or die $!; print $h $_; close $h; scalar qx($^X $dir/run.pl 2>/dev/null) } $src, $out;
ok length $ran[0], 'perl prints something';
is $ran[1], $ran[0], 'the deparsed loop walks the scalars as pushed' or diag $d->gap // $out;

done_testing;
