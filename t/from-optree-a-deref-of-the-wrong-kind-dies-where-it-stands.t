# ABOUTME: `*$n`, `*{$n}{SLOT}`, `\&$n`, `@$n`, `%$n`, `$$n` of a value perl dies on die where they
# ABOUTME: stand (an Unwind with perl's message, or a deref pinned with its site): audit 8 R1.

use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $dir = tempdir(CLEANUP => 1);

sub producer_stderr ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err >/dev/null);
    open my $e, '<', "$dir/err" or return ''; local $/; return <$e> =~ s/^\S+ syntax OK\n//mr;
}

# dies_here($src) -> the program's wire has a die of its own (an Unwind of a
# message) or a deref standing on the control chain (pinned, its site named).
sub dies_here ($src) {
    my $f = "$dir/w." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null);
    my $w = eval { Sereal::Decoder->new->decode($json) } or return 0;
    my @n = ( $w->{methods}{'main::__PROGRAM__'}{nodes} // [] )->@*;
    return scalar grep { $_->{op} eq 'Unwind' || ( $_->{op} =~ /\A(?:PostfixDeref|Subscript|Slice|Exists)\z/ && defined $_->{control_in} ) } @n;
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
    unlike producer_stderr($src), qr/GAP/, "not refused: $src";
    ok dies_here($src), "dies where it stands: $src";
}
for my $src (
    q{use strict; my $n = {a => 1}; my $c = \&$n; print "alive\n";},
    q{use strict; my $n = [1, 2]; my $v = eval { my $c = \&$n; 1 }; print defined $v ? "v" : "died", "\n";},
) {
    unlike producer_stderr($src), qr/GAP/, "not refused: $src";
    ok dies_here($src), "dies where it stands: $src";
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
# where its stamp says so, it dies there (audit 8 R1: `\@$n`, `f(@$n{"a"})`,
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
    unlike producer_stderr($src), qr/GAP/, "not refused: $src";
    ok dies_here($src), "dies where it stands: $src";
}
{
    my $src = q{use strict; my $n = bless([1], "K"); my $v = eval { my $c = *$n; 1 }; print defined $v ? "v" : "died", "\n";};
    unlike producer_stderr($src), qr/GAP/, 'not refused: a glob of a blessed array';
    ok dies_here($src), 'dies where it stands: a glob of a blessed array';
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

# `\&$n` LIVES (strict refs does not cover it) of a code reference -- the code
# itself -- and of a known undef or integer, where perl makes a stub of that
# name in main (`main::`, `main::5`): the sub's Constant, no die (ttri0678
# ttri0854 ttri1206; f8-c had refused them).
sub code_of ($src) {
    my $f = "$dir/c." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $w = eval { Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) ) } or return 'no wire';
    my @n = ( $w->{methods}{'main::__PROGRAM__'}{nodes} // [] )->@*;
    return 'a die' if grep { $_->{op} eq 'Unwind' } @n;
    my ($c) = grep { $_->{op} eq 'Constant' && ( $_->{fields}{const_type} // '' ) eq 'code' } @n;
    return $c ? $c->{fields}{value} : ( grep { $_->{op} eq 'Ref' } @n ) ? 'a Ref' : 'the value';
}
for my $c (
    [ q{use strict; my $n = sub { 7 }; my $c = \&$n; print $c->(), ref($n), "\n";}, 'the value' ],
    [ q{use strict; my $n = undef; my $c = \&$n; print ref($c), "\n";}, 'main::' ],
    [ q{use strict; my $n = 5; my $c = \&$n; print ref($c), "\n";}, 'main::5' ],
) {
    my ( $src, $want ) = @$c;
    unlike producer_stderr($src), qr/GAP/, "not refused: $src";
    is code_of($src), $want, "perl's code value: $src";
}

done_testing;
