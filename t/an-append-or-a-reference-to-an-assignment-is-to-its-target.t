# ABOUTME: A .= (multiconcat APPEND) on ($x = SRC) or (my $x = SRC), and \($t = SRC), are to $x / $t,
# ABOUTME: not to SRC, whatever SRC is (an element, $_[0], our $Y, a my in memory) (audit 11, U1 and U2).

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

# THE DEPARSER IS NO WITNESS FOR U1: it spells a read of the source taken
# before the store as a copy, so a graph that stores the append into $h{k}
# still prints perl's answer. The graph itself must not store into the source:
# no Assign into an element or a deref, no EntryWrite, beyond the program's own.
sub source_stores ($src) {
    my $data = graph_of($src) or return -1;
    my $n = 0;
    for my $m (values $data->{methods}->%*) {
        my %by = map { $_->{id} => $_ } $m->{nodes}->@*;
        for my $x ($m->{nodes}->@*) {
            $n++ if $x->{op} eq 'EntryWrite'
                || $x->{op} eq 'Assign' && ( $by{ $x->{inputs}[0] }{op} // '' ) =~ /\A(?:Subscript|PostfixDeref)\z/;
        }
    }
    return $n;
}
sub appends_to_the_copy ($src, $name, $own = 0) {
    is source_stores($src), $own, "$name: the source is not stored";
    round_trips($src, $name);
}
appends_to_the_copy(<<'P', 'kc154');
my %h = (k => 'ab'); (my $x = $h{k}) .= 'z'; print "$x $h{k}\n";
P
appends_to_the_copy(<<'P', 'kc155');
my %h = (k => 'ab'); my $r = \$h{k}; (my $x = $h{k}) .= 'z'; print "$x $h{k}\n";
P
appends_to_the_copy(<<'P', 'kc156');
my @a = ('ab'); my $r = \$a[0]; (my $x = $a[0]) .= 'z'; print "$x $a[0]\n";
P
appends_to_the_copy(<<'P', 'kc157');
my @a = ('ab'); (my $x = $a[0]) .= 'z'; print "$x $a[0]\n";
P
appends_to_the_copy(<<'P', 'kc160');
my $h = { k => 'ab' }; (my $x = $h->{k}) .= 'z'; print "$x $h->{k}\n";
P
appends_to_the_copy(<<'P', 'kc161');
my %h = (k => 'ab'); my $r = \$h{k}; my $x; ($x = $h{k}) .= 'z'; print "$x $h{k}\n";
P
appends_to_the_copy(<<'P', 'kc167');
my %h = (a => 'x', b => 'y'); my @o; for my $k (sort keys %h) { (my $n = $h{$k}) .= '::'; push @o, $n } print "@o $h{a}$h{b}\n";
P
appends_to_the_copy(<<'P', 'kc168');
sub f { (my $x = $_[0]) .= 'z'; $x } my $v = 'ab'; print f($v), " $v\n";
P
appends_to_the_copy(<<'P', 'kc169');
package O { sub new { bless { n => 'ab' }, shift } } my $o = O->new; (my $n = $o->{n}) .= 'z'; print "$n $o->{n}\n";
P
appends_to_the_copy(<<'P', 'kc170');
my @a = ('p', 'q'); my $r = \@a; my $i = $ENV{CHALK_NO_SUCH} // 1; (my $x = $a[$i]) .= 'z'; print "$x @a\n";
P
appends_to_the_copy(<<'P', 'kc176');
my %h = (k => 'ab'); my $r = \%h; (my $x = $h{k}) .= 'z'; print "$x $h{k}\n";
P
appends_to_the_copy(<<'P', 'kc177');
my %h = (k => 'ab'); for my $v (values %h) { } (my $x = $h{k}) .= 'z'; print "$x $h{k}\n";
P
appends_to_the_copy(<<'P', 'kc180');
my %h = (k => 'ab'); my $r = \$h{k}; (my $x = $h{k}) .= 'z'; print "$x $h{k} $$r\n";
P
appends_to_the_copy(<<'P', 'kc181');
my %h = (k => 'ab'); sub g { $h{k} } (my $x = $h{k}) .= 'z'; print "$x ", g(), "\n";
P
appends_to_the_copy(<<'P', 'kc185', 1);
our $Y = $ENV{CHALK_NO_SUCH} // 'ab'; (my $x = $Y) .= 'z'; print "$x $Y\n";
P
appends_to_the_copy(<<'P', 'kc191');
my %h = (k => 'ab'); my $x; ($x = $h{k}) .= 'z' for 1 .. 2; print "$x $h{k}\n";
P
appends_to_the_copy(<<'P', 'kc192');
my %h = (k => 'ab'); my $n = length((my $x = $h{k}) .= 'zz'); print "$n $x $h{k}\n";
P
appends_to_the_copy(<<'P', 'kc193', 2);   # (`my @a = (['ab'])` stores twice)
my @a = (['ab']); (my $x = $a[0][0]) .= 'z'; print "$x $a[0][0]\n";
P
appends_to_the_copy(<<'P', 'kc196');
my %h = (k => 'ab'); my $n = $ENV{CHALK_NO_SUCH} // 7; (my $x = $h{k}) .= "-$n-"; print "$x $h{k}\n";
P
appends_to_the_copy(<<'P', 'kc199', 1);
my %h = (k => 'ab'); my $r = \$h{k}; (my $x = $h{k}) .= 'z'; $$r .= 'y'; print "$x $h{k}\n";
P
appends_to_the_copy(<<'P', 'kc024');
my %h = (k => 'ab'); my $r = \$h{k}; (my $x = $h{k}) .= 'z'; (my $w = $h{k}) =~ s/a/A/; print "$x $w $h{k}\n";
P

# NOR FOR U2 WITH AN ELEMENT SOURCE (kc187): the reference must be to $t.
sub refers_to_t ($src) {
    my $data = graph_of($src) or return 0;
    for my $m (values $data->{methods}->%*) {
        my %by = map { $_->{id} => $_ } $m->{nodes}->@*;
        return 1 if grep { $_->{op} eq 'Ref' && do { my $i = $by{ $_->{inputs}[0] }; $i->{op} eq 'LexicalAccess' && $i->{fields}{symbol} eq 't' } } $m->{nodes}->@*;
    }
    return 0;
}
sub refers_to_the_target ($src, $name) {
    ok refers_to_t($src), "$name: the reference is to \$t";
    round_trips($src, $name);
}
refers_to_the_target(<<'P', 'kc014');
my $s = $ENV{CHALK_NO_SUCH} // 'abc'; my $r = \$s; my $t; my $q = \($t = $s); $$q .= 'z'; print "$s $t\n";
P
refers_to_the_target(<<'P', 'kc165');
my $s = $ENV{CHALK_NO_SUCH} // 5; my $r = \$s; my $t; my @r = \($t = $s); ${ $r[0] }++; print "$s $t\n";
P
refers_to_the_target(<<'P', 'kc166');
my $s = $ENV{CHALK_NO_SUCH} // 'abc'; my $r = \$s; sub app { ${ $_[0] } .= '!' } my $t; app(\($t = $s)); print "$s $t\n";
P
refers_to_the_target(<<'P', 'kc187');
my @a = ('ab'); my $t; my $q = \($t = $a[0]); $$q .= 'z'; print "$a[0] $t\n";
P
refers_to_the_target(<<'P', 'kc195');
my %h = (k => 1); my $s = $ENV{CHALK_NO_SUCH} // 3; my $r = \$s; my $t; my $q = \($t = $s); $$q += $h{k}; print "$s $t\n";
P

# AN APPEND ONTO AN ASSIGNMENT FROM A `my` was refused (final audit class D); it is the same rule.
round_trips(<<'P', 'an append onto an assignment of a constant');
my $x; ($x = 1) .= "z"; print "$x\n";
P
round_trips(<<'P', 'an append onto a copy of a `my` in memory');
my $x = $ENV{CHALK_NO_SUCH} // 2; my $r = \$x; (my $y = $x) .= "z"; print "$x $y $$r\n";
P

# A PRE-INCREMENT IS ITS TARGET TOO (_returns_its_target): `\(++$x)` is `\$x`.
round_trips(<<'P', 'a reference to a pre-increment of a scalar in memory');
my $x = $ENV{CHALK_NO_SUCH} // 3; my $r = \$x; my $q = \(++$x); $$q += 10; print "$x $$r\n";
P
round_trips(<<'P', 'a reference to a pre-decrement');
my $x = $ENV{CHALK_NO_SUCH} // 3; my $q = \(--$x); $$q += 10; print "$x\n";
P

# AN ELEMENT OR PACKAGE TARGET IS THE PLACE THE ASSIGNMENT'S STORE NAMES: `\($a[0] = 7)`
# is `\$a[0]` (it was a reference to the constant, read-only in perl's place).
round_trips(<<'P', 'a reference to an assignment into an array element');
my @a = (1, 2); my $rf = \($a[0] = 7); $$rf = 9; print "@a\n";
P
round_trips(<<'P', 'a reference to an assignment into a hash element');
my %h = (k => 1); my $rf = \($h{k} = 7); $$rf = 9; print "$h{k}\n";
P
round_trips(<<'P', 'a reference to an assignment into a package scalar');
our $G = 1; my $rf = \($G = 7); $$rf = 9; print "$G\n";
P
round_trips(<<'P', 'kc198');
my $s = $ENV{CHALK_NO_SUCH} // 'abc'; my $r = \$s; our $X; my $q = \($X = $s); $$q .= 'z'; print "$s $X\n";
P

# `\(local $_ = $x)` IS THE SCALAR `local` BOUND: a Ref over a read of the name
# at this version, `\$g`'s shape after a `local` (the deparser spells that read
# as a copy, so the graph is the witness; it was a Ref over the copied value).
{
    my $data = graph_of(<<'P');
my $x = 1; sub g { my $rf = \(local $_ = $x); $$rf = 9; print "$_\n"; } g();
P
    is producer_stderr(), '', 'a reference to a local assignment: the producer says nothing';
    my ($m) = grep { $_->{nodes} && grep { $_->{op} eq 'Ref' } $_->{nodes}->@* } values $data->{methods}->%*;
    my %by = map { $_->{id} => $_ } $m->{nodes}->@*;
    my ($ref) = grep { $_->{op} eq 'Ref' } $m->{nodes}->@*;
    is $by{ $ref->{inputs}[0] }{op}, 'EntryDef', 'a reference to a local assignment is to the name';
    ok defined $by{ $ref->{inputs}[0] }{mem_in}, '... read at the version the local made';
}

sub refuses ($src, $name, $gap) {
    my $data = graph_of($src);
    like producer_stderr(), qr/GAP: \Q$gap\E/, "$name: refused by name";
}
refuses(<<'P', 'kc175', 'an append of an assignment into rv2sv');
my %h = (k => 'ab'); my $r = \$h{k}; our $X; ($X = $h{k}) .= 'z'; print "$X $h{k}\n";
P
refuses(<<'P', 'kc194', 'an append of an assignment into helem');
my %h = (k => 'ab'); my %o; ($o{x} = $h{k}) .= 'z'; print "$o{x} $h{k}\n";
P
round_trips(<<'P', 'a reference to an append to a package scalar');
our $G = $ENV{CHALK_NO_SUCH} // 'a'; my $q = \($G .= 'b'); $$q .= 'c'; print "$G\n";
P

done_testing;
