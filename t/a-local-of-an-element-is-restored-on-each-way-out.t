# ABOUTME: a `local` of an element, with no value, under a condition, or a `delete local`, is built:
# ABOUTME: each way out of its block has one ElemRestore where it stands, which each of these refused the sub for.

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

graph_of(<<'EOP');
my $b = { fn => { s => 1, k => 2 } }; sub show { join ',', map { "$_=" . ($b->{fn}{$_} // 'u') } sort keys $b->{fn}->%* } sub f { { local $b->{fn}{s}; print show(), "\n"; $b->{fn}{k}++ } print show(), "\n"; return 3 } f(); { local $b->{fn}{zz}; print show(), "\n" } print show(), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{a local with no value: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1, k => 2 } }; sub show { join ',', map { "$_=" . ($b->{fn}{$_} // 'u') } sort keys $b->{fn}->%* } sub f { my ($x) = @_; my $w = delete local $b->{fn}{s}; my $q = $w // 'none'; print show(), " $q\n"; return $q if $x; $b->{fn}{s} = 9; return show() } print f(1), "\n", show(), "\n", f(0), "\n", show(), "\n"; delete $b->{fn}{s}; print f(0), "\n", show(), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{delete local, a return in between: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1, k => 2 } }; sub show { join ',', map { "$_=" . ($b->{fn}{$_} // 'u') } sort keys $b->{fn}->%* } sub f { my ($x) = @_; local $b->{fn}{s} = 0 unless $x; local $b->{fn}{n} = 5 if $x > 1; $b->{fn}{s} .= '!'; return show() } print f($_), " | ", show(), "\n" for 0, 1, 2;
EOP
unlike producer_stderr(), qr/GAP:/, q{under an unless: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1, k => 2 } }; sub show { join ',', map { "$_=" . ($b->{fn}{$_} // 'u') } sort keys $b->{fn}->%* } sub f { my ($x) = @_; return do { local $b->{fn}{s} = 0 unless $x; local $b->{fn}{k} = 7 unless $x; show() } if $x < 2; return 'big' } print f($_), " | ", show(), "\n" for 0, 1, 2;
EOP
unlike producer_stderr(), qr/GAP:/, q{under a condition, with an early return: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1, k => 2 } }; sub show { join ',', map { "$_=" . ($b->{fn}{$_} // 'u') } sort keys $b->{fn}->%* } sub f { for my $x (@_) { next if $x == 2; next unless $x; local $b->{fn}{s} = "x$x"; print show(), "\n" } print show(), "\n" } f(1, 2, 0, 3);
EOP
unlike producer_stderr(), qr/GAP:/, q{a next before it, in a loop: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1, k => 2 } }; sub show { join ',', map { "$_=" . ($b->{fn}{$_} // 'u') } sort keys $b->{fn}->%* } sub f { for my $x (@_) { next if $x == 2; local $b->{fn}{s} = "x$x"; print show(), "\n"; last if $x == 3; } print show(), "\n" } f(1, 2, 0, 3, 4);
EOP
unlike producer_stderr(), qr/GAP:/, q{a last after it, in a loop: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1, k => 2 } }; sub show { join ',', map { "$_=" . ($b->{fn}{$_} // 'u') } sort keys $b->{fn}->%* } sub f { my ($x) = @_; local $b->{fn}{s} = 0 unless $x; die "oops\n" if $x < 2; return show() } for my $x (0, 1, 2) { my $r = eval { f($x) } // "died $@"; print $r, " | ", show(), "\n" }
EOP
unlike producer_stderr(), qr/GAP:/, q{under a condition, a die through it: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1, k => 2 } }; sub show { join ',', map { "$_=" . ($b->{fn}{$_} // 'u') } sort keys $b->{fn}->%* } sub f { my $w = delete local $b->{fn}{s}; die "oops $w\n" } my $r = eval { f() } // "died $@"; print $r, " | ", show(), "\n"; my @a = (1, 2, 3); sub g { delete local $a[1]; print join(',', map { $_ // 'u' } @a), "\n" } g(); print "@a\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{delete local, a die through it: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1, k => 2 } }; sub show { join ',', map { "$_=" . ($b->{fn}{$_} // 'u') } sort keys $b->{fn}->%* } sub f { my ($x) = @_; for my $i (0, 1) { local $b->{fn}{s} = "i$i" if $x == $i; print show(), "\n"; next if $i; print "-\n" } if ($x) { local $b->{fn}{k} = 5 if $x > 1; print show(), "\n" } } f($_) for 0, 1, 2; print show(), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{conditions in a loop: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1 } }; sub show { $b->{fn}{s} } sub f { for my $x (@_) { local $b->{fn}{s} = "x$x"; print show(), "\n"; last if $x == 3 } print show(), "\n" } f(1, 0, 3, 4);
EOP
unlike producer_stderr(), qr/GAP:/, q{a loop left by last after the local: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1 } }; sub show { $b->{fn}{s} } sub f { for my $x (@_) { local $b->{fn}{s} = "x$x"; print show(), "\n"; last if $x == 3; print "m\n" } print show(), "\n" } f(1, 0, 3, 4);
EOP
unlike producer_stderr(), qr/GAP:/, q{and statements after the last: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1 } }; sub show { $b->{fn}{s} } sub f { for my $x (@_) { next if $x == 2; local $b->{fn}{s} = "x$x"; print show(), "\n"; last if $x == 3; print "m\n" } print show(), "\n" } f(1, 2, 0, 3, 4);
EOP
unlike producer_stderr(), qr/GAP:/, q{a next before the local, a last after it: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1 } }; sub show { $b->{fn}{s} } sub f { for my $x (@_) { next if $x == 2; local $b->{fn}{s} = "x$x"; print show(), "\n"; } print show(), "\n" } f(1, 2, 0, 3, 4);
EOP
unlike producer_stderr(), qr/GAP:/, q{a next before the local: built};
graph_of(<<'EOP');
my $b = { fn => { s => 1 } }; sub show { $b->{fn}{s} } sub f { my $i = 0; while ($i < 3) { $i++; next if $i == 2; local $b->{fn}{s} = "x$i"; print show(), "\n"; next if $i == 3 } print show(), "\n" } f();
EOP
unlike producer_stderr(), qr/GAP:/, q{a while, a next either side: built};

# (a package scalar's under a condition is refused still)
graph_of(<<'EOP');
my %h = (a => 1); my $t = 0; sub c { $t++; $_[0] } { local $h{ c('a') } = 3 if c(1); print "$h{a} $t\n"; } print "$h{a} $t\n"; our $g = 1; sub k { my ($x) = @_; local $g = 5 if $x; w() } sub w { $g } print k(1), k(0), $g, "\n";
EOP
like producer_stderr(), qr/GAP: a `local` under a condition/, q{a package scalar's under a condition: refused by name};

done_testing;
