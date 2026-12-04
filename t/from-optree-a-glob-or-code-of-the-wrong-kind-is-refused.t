# ABOUTME: `*$n`, `*{$n}{SLOT}` and `\&$n` of a value perl dies on are refused by name: the
# ABOUTME: walk handed the value on as the glob (or a reference to it), so nothing died.

use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub producer_stderr ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    qx($^X -Ilib -MO=-q,SoN,json $f 2>$dir/err >/dev/null);
    open my $e, '<', "$dir/err" or return ''; local $/; return <$e> =~ s/^\S+ syntax OK\n//mr;
}

# Audit 8 R1: perl dies ("Not a GLOB reference", "Can't use string ... as a
# symbol ref while strict refs in use", "Not a CODE reference"); chalk lived.
for my $src (
    q{use strict; my $n = {a => 1}; my $c = *$n; print "alive\n";},
    q{use strict; my $n = [1, 2]; my $c = *{$n}{ARRAY}; print "alive\n";},
    q{use strict; my $n = 5; my $v = eval { my $c = *$n; 1 }; print defined $v ? "v" : "died", "\n";},
    q{use strict; my $n = "name"; my $c = *$n; print "alive\n";},
    q{no strict; my $n = undef; my $c = *$n; print "alive\n";},
) {
    like producer_stderr($src), qr/GAP: a glob of a value perl does not take as one/, "refused: $src";
}
for my $src (
    q{use strict; my $n = {a => 1}; my $c = \&$n; print "alive\n";},
    q{use strict; my $n = [1, 2]; my $v = eval { my $c = \&$n; 1 }; print defined $v ? "v" : "died", "\n";},
) {
    like producer_stderr($src), qr/GAP: `\\&\$x` of a value not known to be a code reference/, "refused: $src";
}

# What perl takes is not refused: a string under no strict refs names a glob.
is producer_stderr(q{no strict; our @name = (1); my $n = "name"; my $c = *$n; print "$c\n";}), '', 'a name, no strict refs';
# `\&name` under strict (its gv sits under an ex-list) and `\&{"name"}` (allowed
# under strict refs) are the sub, not refused.
for my $src (
    q{use strict; sub foo { 1 } my $c = \&foo; print ref($c), "\n";},
    q{use strict; sub foo { 1 } my $c = \&{"foo"}; print ref($c), "\n";},
) {
    unlike producer_stderr($src), qr/GAP: `\\&\$x`/, "not refused: $src";
}
# `open $fh` fills an undef $fh in place; its stamp still says Undef.
unlike producer_stderr(q{use strict; my $fh; open $fh, ">", "/dev/null" or die; print $fh "x\n"; print {$fh} "y\n"; close $fh;}),
    qr/GAP: a glob of a value/, 'a handle opened in place';
# An object may be a blessed glob (IO::Handle's kind): `C->new` is stamped Object.
unlike producer_stderr(q{use strict; package H; sub new { bless \do { local *FH }, shift } package main; my $h = H->new; my $c = *$h; print "ok\n";}),
    qr/GAP: a glob of a value/, 'an object may be a glob';

# @$n, %$n, $$n OF A VALUE OF ANOTHER KIND dies in perl whatever reads it;
# where its stamp says so, refused (audit 8 R1: `\@$n`, `f(@$n{"a"})`,
# `sprintf "%s", %$n` lived).
for my $src (
    q{use strict; my $n = {a => 1}; my $v = eval { my $c = \@$n; 1 }; print defined $v ? "v" : "died", "\n";},
    q{use strict; my $n = 5; my $c = \%$n; print "alive\n";},
    q{use strict; my $n = [1, 2]; my $c = $$n; print "alive\n";},
    q{use strict; my $n = {a => 1}; my $c = defined $$n; print "alive\n";},
    q{use strict; sub f { } my $n = sub { 7 }; my $v = eval { f(@$n{"a"}); 1 }; print defined $v ? "v" : "died", "\n";},
    q{use strict; my $n = [1]; my $v = eval { my $c = sprintf "%s", %$n; 1 }; print defined $v ? "v" : "died", "\n";},
    q{use strict; my $n = qr/x/; my %c = %$n; print "alive\n";},
    q{use strict; my $n = "name"; my $c = \$$n; print "alive\n";},
    # (bless hands on its reference: the kind is its operand's)
    q{use strict; my $n = bless([1], "K"); my $c = \%$n; print "alive\n";},
) {
    like producer_stderr($src), qr/GAP: a dereference of a value perl does not take as that kind/, "refused: $src";
}
like producer_stderr(q{use strict; my $n = bless([1], "K"); my $v = eval { my $c = *$n; 1 }; print defined $v ? "v" : "died", "\n";}),
    qr/GAP: a glob of a value perl does not take as one/, 'refused: a glob of a blessed array';
# $$n OF UNDEF where perl makes the scalar (a call's argument, `defined`,
# `\$$n`): the wire does not make it (audit 8 R2).
for my $src (
    q{use strict; sub f { } my $n = undef; my $v = eval { f($$n); 1 }; print ref($n) || "undef", "\n";},
    q{use strict; my $n = undef; my $c = defined $$n; print ref($n) || "undef", "\n";},
    q{use strict; my $n = undef; my $c = \$$n; print ref($n) || "undef", "\n";},
) {
    like producer_stderr($src), qr/GAP: a scalar dereference of undef perl makes the scalar for/, "refused: $src";
}
# The right kind, a name without strict refs, and a value of no known kind are not.
for my $src (
    q{use strict; my $n = [1]; my $c = \@$n; print "@$c\n";},
    q{no strict; our @name = (1); my $n = "name"; my $c = \@$n; print "@$c\n";},
    q{use strict; my $n = $ENV{X} // [1]; my @c = @$n; print "@c\n";},
    # `C->new` and a method's `$self` are stamped Object whatever they bless (fab35, vvb107)
    q{package C; sub new { bless {}, shift } sub ks { my $self = shift; keys %$self } package main; my $o = C->new; print join(",", %$o, $o->ks), "\n";},
) {
    unlike producer_stderr($src), qr/GAP: a dereference of a value/, "not refused: $src";
}

done_testing;
