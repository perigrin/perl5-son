# ABOUTME: A store through $_ into an element of `values %h` or a slice (a map or grep body that derefs it) renders
# ABOUTME: as a store that reaches the container, or is refused by name: never `(values(%h))[$i] = ...`.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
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

sub round_trips ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src) or return fail "$name: translates";
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    unless (defined $out) { my $g = $d->gap // '(no reason)'; $g =~ s/\n.*//s; fail "$name: renders"; diag $g; return }
    is run_perl($out), $want, $name or diag "--- emitted ---\n$out";
}

# refused($src, $name): a refusal by name from the deparser, not from the producer.
sub refused ($src, $name) {
    my $data = graph_of($src) or return fail "$name: translates";
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    like $d->gap, qr/\AGAP: a store into an element of/, $name or diag "--- emitted ---\n", $out // '(none)';
}

round_trips( q{use v5.36; my %h = (a => {list => "x"}, b => {}); my @k = map { $_->{list} } values %h; print scalar(@k), "\n";}, 'map over values whose body derefs $_' );
round_trips( q{use v5.36; my %h = (a => undef, b => {list => "x"}); my @k = map { $_->{list} // "u" } values %h; print join(",", sort @k), " ", ref $h{a}, "\n";}, 'the vivified value is the hash\'s own' );
round_trips( q{use v5.36; my $r = {a => undef, b => {list => "x"}}; my @k = map { $_->{list} // "u" } values %$r; print join(",", sort @k), " ", ref $r->{a}, "\n";}, 'values of a hash reference' );
round_trips( q{use v5.36; my %h = (a => {list => "x"}, b => undef); my @k = grep { $_->{list} } values %h; print scalar(@k), " ", ref $h{b}, "\n";}, 'grep over values whose body derefs $_' );
round_trips( q{use v5.36; my %h = (a => undef, b => [1]); my @k = map { push @$_, 4; scalar @$_ } values %h; print join(",", sort @k), " ", ref $h{a}, "\n";}, 'the stored value is read back in the body' );
round_trips( q{use v5.36; my %h = (a => {l => 1}, b => undef); my @k = map { $_->{l} // "u" } @h{qw(a b)}; print "@k ", ref $h{b}, "\n";}, 'a hash slice' );
round_trips( q{use v5.36; my @a = (undef, {l => 1}); my @k = map { $_->{l} // "u" } @a[1,0]; print "@k ", ref $a[0], "\n";}, 'an array slice' );
refused( q{use v5.36; my %h = (a => undef); sub f { \%h } my @k = map { $_->{l} // "u" } values f()->%*; print "@k ", ref $h{a}, "\n";}, 'values of a hash rendered as a copy' );
refused( q{use v5.36; my @a = ({l => 1}, undef); my @k = map { $_->{l} // "u" } reverse @a; print "@k ", ref $a[1], "\n";}, 'reverse' );
round_trips( q{use v5.36; package P { sub new { bless {v => [1]}, shift } sub values { $_[0]{v} } } my $o = P->new; $o->values->[0] = 7; print $o->values->[0], "\n";}, 'a method named values that returns a reference' );
round_trips( q{use v5.36; my $r = [1]; sub f { $r } f()->[0] = 7; print $r->[0], "\n";}, 'a call that returns a reference' );
done_testing;
