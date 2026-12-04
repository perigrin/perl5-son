# ABOUTME: `@$h[0]` of `my $h = {a=>1}`, `@$a{a}` of `my $a = [1]`: a slice through a reference
# ABOUTME: may die (not an ARRAY/HASH reference): refused by its stamp, pinned with an Exc edge where unknown.
use v5.42.0;
use Test2::V0;
use JSON::PP;
use File::Temp qw(tempdir);

# THE DEFECT (seventh final audit, V7: tf62 tn163 tn190). U18 pinned a whole
# deref, an element and an exists through a reference; a slice was not
# pinned, so an unused one fell out of the eval and the eval returned 1:
#     use strict; my $n = {a => 1}; my $v = eval { my @c = @$n[0, 1]; 1 };   perl died, chalk v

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

# the Slice stands on the control chain, and the eval's catch is reached from it by an Exc edge
sub pinned_slices ($src) {
    my @n   = wire($src)->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my %exc = map { $_->{inputs}[0] => 1 } grep { $_->{op} eq 'Exc' } @n;
    return grep { $_->{op} eq 'Slice' && defined $_->{control_in} && $exc{ $_->{id} } } @n;
}

my $E = 'print defined $v ? "v" : "died", "\n";';
for my $src (
    'my $n = {a=>1}; my $v = eval { my @c = @$n[0, 1]; 1 };',
    'my $n = {a=>1}; my $v = eval { my $c = "@$n[0]"; 1 };',
    'my $n = [1]; my $v = eval { my @c = @$n{"a"}; 1 };',
    'my $n = {a=>1}; my $v = eval { my @c = @{$n}[0]; 1 };',
    'my $n = {a=>1}; my $v = eval { my @c = $n->@[0]; 1 };',
    'my $n = [1]; my $v = eval { my @c = $n->@{a}; 1 };',
    'my $n = {a=>1}; my $v = eval { my $c = join ",", @$n[0]; 1 };',
    'my $n = "x"; my $v = eval { my @c = @$n[0]; 1 };') {
    is run_perl("use strict; $src $E"), "died\n", "perl dies: $src";
    # audit 8 R1: of a value whose stamp is the other kind it is refused by name;
    # of a value of no known kind it is pinned
    # (`@{$n}`: the block's $n reads as of no known kind, so it is pinned only)
    like refusal("use strict; $src $E"), qr/GAP: a dereference of a value perl does not take as that kind/, "refused: $src"
        unless $src =~ /\@\{\$n\}/;
    my $unknown = $src =~ s/my \$n = ([^;]+);/my \$n = \$ENV{SON_NO_SUCH} \/\/ $1;/r;
    ok scalar pinned_slices("use strict; $unknown $E"), "pinned, with an Exc edge: $unknown";
}
# of a fresh literal of its own kind, or a named aggregate: nothing pinned
for my $src (
    'my $n = [1]; my $v = eval { my @c = @$n[0]; 1 };',
    'my $n = {a=>1}; my $v = eval { my @c = @$n{a}; 1 };',
    'my @a = (1); my %h = (a=>1); my $v = eval { my @c = (@a[0], @h{a}); 1 };') {
    is [ pinned_slices("use strict; $src $E") ], [], "not pinned: $src";
}

done_testing;
