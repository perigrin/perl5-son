# ABOUTME: EffectTable::may_push_readonly is true for every op whose value perl may hand on as its immortal
# ABOUTME: yes/no/undef (a store through an alias of it dies), measured by perl; false for a new value.
use v5.42.0;
use Test2::V0;
use B ();
use B::SoN::EffectTable;

# Eighth final audit, R3: `$_++ for defined $x` dies in perl ("Modification
# of a read-only value attempted") -- defined, !, ==, exists, ref, a match
# push PL_sv_yes/no/undef -- and the wire had no word for it.
my $x = 1; my %h = (a => 1); my $y;
my @dies = (
    'defined $x', '!$x', '!!$x', 'not $x', 'exists $h{a}', '$x == 1', '$x != 1', '$x < 2', '$x >= 2', '$x eq 1',
    '$x ne 1', '$x lt 2', '$x xor 0', 'ref $x', '$x =~ /1/', '$x =~ s/9/2/', 'wantarray', 'undef',
    'builtin::is_bool($x)', '-e "/"',
);
my @new = ( '$x <=> 1', '$x cmp 1', 'lc $x', '$x + 1', '(ref \$x) . ""', '"$x"' );
my @held;    # (an op of a freed sub is freed)
sub op_of ($expr) {
    my $cv = eval "no warnings; sub { $expr }" or die $@;
    push @held, $cv;
    my $o = B::svref_2object($cv)->ROOT->first;    # (lineseq)
    $o = $o->first while $o->name eq 'lineseq' || $o->name eq 'null' && ( $o->flags & B::OPf_KIDS );
    $o = $o->sibling while $o->name =~ /\A(?:nextstate|dbstate)\z/;
    $o = $o->first while $o->name eq 'null' && ( $o->flags & B::OPf_KIDS );
    return $o;
}
for my $e (@dies) {
    my $died = !eval "no warnings; \$_++ for $e; 1";
    ok $died, "perl dies: \$_++ for $e";
    ok B::SoN::EffectTable::may_push_readonly( op_of($e) ), "may push read-only: $e (" . op_of($e)->name . ')';
}
for my $e (@new) {
    ok eval("no warnings; \$_++ for $e; 1"), "perl lives: \$_++ for $e";
    ok !B::SoN::EffectTable::may_push_readonly( op_of($e) ), "a new value: $e (" . op_of($e)->name . ')';
}
done_testing;
