# ABOUTME: A foreach over a repetition of constants, `for my $m (("add") x 3)`, is lowered where
# ABOUTME: the loop's `my` is only read; a store, a reference, a capture or a call it is handed to is refused.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# WHY (fail-closed, chalk t2-a-pinned-call-or-division-is-a-statement.t): perl
# aliases a repeat's items -- `for (($x) x 2) { $_++ }` adds 2 to $x, and an
# item that is a constant is read-only (a store dies). A `my` loop variable
# that the body only reads cannot tell an alias from a copy, so nothing is lost.
my $dir = tempdir( CLEANUP => 1 );
sub skipped ($src) {
    my $f = "$dir/p.pl"; open my $o, '>', $f or die $!; print $o $src; close $o;
    my $err = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>&1 >/dev/null);
    return $err =~ /skipped main::__PROGRAM__: (GAP: [^\n]*)/ ? $1 : '';
}
my $pre = 'package C; sub new { bless {n=>0}, shift } sub add { $_[0]{n} += $_[1]; return $_[0]{n} } package main; my $o = C->new; ';
is( skipped( $pre . 'for my $m (("add") x 3) { $o->$m(2); print $o->{n}, ";" } print "\n";' ), '',
    'a dynamic method name from a repeat of constants, only read: lowered' );
is( skipped( 'for my $m ((1, 2) x 2) { print $m + 1 } print "\n";' ), '', 'read in an expression: lowered' );
like( skipped( 'for my $m (("a") x 2) { $m .= "b"; print $m } print "\n";' ), qr/hands on SVs/, 'stored: refused' );
like( skipped( 'sub f { $_[0] .= "x"; 1 } for my $m (("a") x 2) { print f($m) } print "\n";' ), qr/hands on SVs/, 'handed to a sub: refused' );
like( skipped( 'my @r; for my $m (("a") x 2) { push @r, \$m } print scalar(@r), "\n";' ), qr/hands on SVs/, 'referenced: refused' );
like( skipped( 'my $x = 1; for my $m (($x) x 2) { $m++ } print $x print "\n";' ), qr/hands on SVs/, 'a repeat of a variable, stored: refused' );
done_testing;
