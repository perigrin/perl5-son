# ABOUTME: `%$n` of `my $n = [1]` dies (not a HASH reference): refused by its stamp (audit 8;
# ABOUTME: it was pinned where it stands); a read of its own kind is not pinned.
use v5.42.0;
use Test2::V0;
use JSON::PP;
use File::Temp qw(tempdir);

# THE DEFECT (sixth final audit, U18: uc70, uh39-uh60). A read through a fresh
# [...] or {...} was taken as one that cannot die ("never other than its
# kind"), so it was not pinned; nothing read the unused `my %c`, the deref fell
# out of the graph and the eval returned 1:
#     use strict; my $n = [1]; my $v = eval { my %c = %$n; 1 };   perl died, chalk v
# A fresh reference read as ITS kind still cannot die; as the other it always does.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

sub wire ($src) {
    my $f = file($src);
    JSON::PP->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,json,not_package=SoN $f 2>/dev/null) );
}

sub refusal ($src) {
    my $f = file($src);
    scalar qx($^X -Ilib -MO=-q,SoN,json,not_package=SoN $f 2>&1 >/dev/null);
}

# the deref (or element, or exists) of the literal stands on the control chain,
# and the eval's catch is reached from it by an Exc edge
sub pinned_reads ($src) {
    my @n   = wire($src)->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my %by  = map { $_->{id} => $_ } @n;
    my %exc = map { $_->{inputs}[0] => 1 } grep { $_->{op} eq 'Exc' } @n;
    return grep { $_->{op} =~ /\A(?:PostfixDeref|Subscript|Exists)\z/ && defined $_->{control_in}
        && $exc{ $_->{id} } && ( $by{ $_->{inputs}[0] }{op} // '' ) =~ /Literal\z/ } @n;
}

my $E = 'print defined $v ? "v" : "died", "\n";';
for my $src (
    'my $n = [1]; my $v = eval { my %c = %$n; 1 };',
    'my $n = {a=>1}; my $v = eval { my @c = @$n; 1 };',
    'my $n = [1]; my $v = eval { my $c = $n->{a}; 1 };',
    'my $n = {a=>1}; my $v = eval { my $c = $n->[0]; 1 };',
    'my $n = [1]; my $v = eval { exists $n->{a}; 1 };',
    'my $n = {a=>1}; my $v = eval { my $c = scalar(@$n); 1 };',
    'my $n = {a=>1}; my $v = eval { my $s = "@$n"; 1 };',
    'my $n = {a=>1}; my $v = eval { my $c = $#$n; 1 };') {
    is run_perl("use strict; $src $E"), "died\n", "perl dies: $src";
    # audit 8 R1: now refused by its stamp before it is lowered at all
    like refusal("use strict; $src $E"), qr/GAP: a dereference of a value perl does not take as that kind/, "refused: $src";
}
# its own kind cannot die: nothing pinned for it
for my $src (
    'my $n = [1]; my $v = eval { my @c = @$n; my $c = $n->[0] + $#$n; 1 };',
    'my $n = {a=>1}; my $v = eval { my %c = %$n; my $c = $n->{a}; 1 };') {
    is [ pinned_reads("use strict; $src $E") ], [], "not pinned: $src";
}

done_testing;
