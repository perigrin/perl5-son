# ABOUTME: A `state` variable of a named sub is a location that lives across calls, its initialiser
# ABOUTME: run once behind a flag perl clears before it runs; an anonymous or lexical sub's stays refused.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DECISION (owner, 2026-12-17): `state` is a `my` without the scope's
# re-initialisation -- in SSA a location, like a file lexical, plus a
# once-flag. perl's `once` op reads its flag, clears it, then branches: the
# walk reads the flag, stores 1 into it, and walks `$was or INIT`.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

# probe($src, $want): 'refused', or 'same' (perl's answer through the deparser)
sub probe ( $src, $want ) {
    my $f   = file($src);
    my $j   = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $err = do { local ( @ARGV, $/ ) = "$dir/err"; <> } // '';
    if ( $err =~ /(GAP: .*)/ ) { return $want eq 'refused' ? pass("refused by name: $src") : fail("refused: $src") || diag $1 }
    return fail("lowered: $src") if $want eq 'refused';
    my $out = SoN::Deparse->new->render( eval { Sereal::Decoder->new->decode($j) } // {} );
    is run_perl($out // ''), run_perl($src), "perl's answer: $src" or diag $out;
}

probe( $_, 'same' ) for
    'use v5.36; my $c = 0; sub mk { $c++; return "v$c" } sub t { state $t = mk(); return $t } print t(), t(), " $c\n";',
    'use v5.36; sub c { state $n = 0; $n++; return $n } print c(), c(), c(), "\n";',
    'use v5.36; sub c { state $n; $n .= "x"; return $n } print c(), c(), "\n";',
    # (a bare `state @l;` / `state %h;` is not emptied on each call, as a `my` is)
    'use v5.36; sub c { state @l; push @l, 1; return scalar @l } c(); print c(), "\n";',
    'use v5.36; sub c { state %h; $h{$_[0]}++; return scalar keys %h } c("a"); print c("b"), "\n";',
    'use v5.36; sub r { my $k = shift; state $s = $k; return $s } print r(4), r(5), "\n";',
    'use v5.36; sub h { state %h = map { $_ => 1 } qw(a b); $h{c}++; return join ",", sort keys %h } print h(), " ", h(), "\n";';

# (a followed module's state slot starts as the compiling process left it: a
# BEGIN that ran t() set both $t and its once-flag, so perl runs mk() once)
mkdir "$dir/StT";
open my $m, '>', "$dir/StT/Mod.pm" or die $!;
print $m 'package StT::Mod; use v5.36; my $c = 0; sub mk { $c++; return "m$c" } sub t { state $t = mk(); return $t } BEGIN { t() } 1;';
close $m;
probe( "use v5.36; use lib '$dir'; use StT::Mod; print StT::Mod::t(), StT::Mod::t(), qq(\\n);", 'same' );

# (a closure's state is its clone's: each `sub {}` made has its own. Not yet
# lowered: an initialiser that may die -- perl clears the flag first, so it is
# not run again -- and an array's.)
probe( $_, 'refused' ) for
    'use v5.36; sub d { state $x = die "no\n"; return defined $x ? "d" : "u" } eval { d() }; print d(), "\n";',
    'use v5.36; sub a { state @a = (1, 2); push @a, 3; return scalar @a } print a(), a(), "\n";',
    'use v5.36; my @f = map { sub { state $n = 0; return ++$n } } 1 .. 2; print $f[0]->(), $f[0]->(), $f[1]->(), "\n";',
    'use v5.36; for my $i (1 .. 2) { my sub f { state $n = 0; return ++$n } print f(), f() } print "\n";';
done_testing;
