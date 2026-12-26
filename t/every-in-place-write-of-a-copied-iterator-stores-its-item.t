# ABOUTME: Every in-place write of a `my` foreach iterator copied from a list that is not a place (substr 4-arg or
# ABOUTME: lvalue, s/// and tr/// in either walker, in an arm or not) stores the slot read after it into the item (audit 14, X1, X3).

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub graph_of ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    unlink $f; return eval { Sereal::Decoder->new->decode($j) };
}

sub producer_stderr () {
    open my $fh, '<', "$dir/err" or return ''; local $/; return <$fh> =~ s/^\S+ syntax OK\n//mr;
}

# THE DEPARSER IS NO WITNESS (it spells a real foreach, which aliases). On the
# wire: each in-place write node W of the copy's slot (a builtin substr Call, a
# pinned RegexSubst or Transliterate over the slot's LexicalAccess) is followed by
# an Assign into an array Subscript (the item) of the slot read at W.
sub unstored_writes ($data) {
    my @bad;
    for my $m ( values( ( $data // {} )->{methods}->%* ) ) {
        my %by = map { $_->{id} => $_ } $m->{nodes}->@*;
        my @w = grep {
            my $n = $_;
            defined $n->{control_in} && ( $by{ $n->{inputs}[0] // -1 }{op} // '' ) eq 'LexicalAccess'
                && ( ( $n->{op} eq 'Call' && ( $n->{fields}{name} // '' ) eq 'substr' )
                     || ( $n->{op} =~ /\A(?:RegexSubst|Transliterate)\z/ && ( $n->{fields}{flags} // '' ) !~ /r/ ) )
        } $m->{nodes}->@*;
        for my $w (@w) {
            my $sym = $by{ $w->{inputs}[0] }{fields}{symbol};
            push @bad, "$w->{op} $w->{id}" unless grep {
                $_->{op} eq 'Assign' && ( $by{ $_->{inputs}[0] }{op} // '' ) eq 'Subscript'
                    && ( $by{ $_->{inputs}[0] }{fields}{kind} // '' ) eq 'array'
                    && do { my $v = $by{ $_->{inputs}[1] }; $v->{op} eq 'LexicalAccess' && $v->{fields}{symbol} eq $sym
                        && ( $v->{mem_in} // -1 ) == $w->{id} }
            } $m->{nodes}->@*;
        }
    }
    return @bad;
}

my $field = q{use v5.42; use experimental 'class'; class P { field $n = 'ab'; method m { for my $e ($n) { %s } $n } } print P->new->m, "\n";};
my @cases = (
    # X1: substr, 4-arg and lvalue
    [ 'kf103, a hash slice, 4-arg substr',  q{my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { substr($e, 0, 1, 'Q') } print "[$h{a}$h{b}]\n";} ],
    [ 'kf034, a hash slice, lvalue substr', q{my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { substr($e, 1) = 'Q'; print "[$e]" } print "[$h{a}$h{b}]\n";} ],
    [ 'kf120, a field, 4-arg substr',       sprintf( $field, q{substr($e, 0, 1, 'Q')} ) ],
    [ 'kf117, do { $x }',                   q{my $x = 'ab'; for my $e (do { $x }) { substr($e, 0, 1, 'Q'); print "[$e]" } print "[$x]\n";} ],
    [ 'kf314, (@a, @b)',                    q{my @a = ('ab', 'cd'); my @b = ('ef'); for my $e (@a, @b) { substr($e, 0, 1, 'Q') } print "[@a @b]\n";} ],
    [ 'kf114, in an if block',              q{my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { if (1) { substr($e, 0, 1, 'Q') } } print "[$h{a}$h{b}]\n";} ],
    [ 'kf303, under unless',                q{my @a = ('ab', 'cd'); for my $e (@a, 'ef') { substr($e, 0, 1, 'Q') unless $e eq 'ef' } print "[@a]\n";} ],
    # X3: s/// in an arm (the main walker)
    [ 'kf171, s/// under unless',           q{my @a = ('ab', 'cd'); for my $e (@a, 'ef') { $e =~ s/./X/ unless $e eq 'ef' } print "[@a]\n";} ],
    [ 'kf174, s/// in an if block',         q{my @a = ('ab', 'cd'); for my $e (@a, 'ef') { if ($e ne 'ef') { $e =~ s/./X/ } print "[$e]" } print "[@a]\n";} ],
    [ 'kf182, s/// under or',               q{my @a = ('ab', 'cd'); for my $e (@a, 'ef') { $e eq 'ef' or $e =~ s/./X/ } print "[@a]\n";} ],
    [ 'kf316, a hash slice, s/// under if', q{my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { $e =~ s/./X/ if $e =~ /a/ } print "[$h{a}$h{b}]\n";} ],
    [ 'kf317, a field, s/// under if',      sprintf( $field, q{$e =~ s/a/A/ if $e =~ /a/} ) ],
    # the ops no audit probed in an arm: tr, and substr then s/// in one arm
    [ 'tr under unless, (@a, @b)',          q{my @a = ('ab', 'cd'); my @b = ('ef'); for my $e (@a, @b) { $e =~ tr/a-z/A-Z/ unless $e eq 'ef' } print "[@a @b]\n";} ],
    [ 's/// then substr in an arm',         q{my %h = (a => 'ab'); for my $e (@h{qw(a)}) { if (1) { $e =~ s/a/A/; substr($e, 1, 1, 'Q') } } print "[$h{a}]\n";} ],
    # in an inner loop: the outer iterator is no reference to its item when its slot is written (kf132)
    [ 'kf132, substr ... for 1',            q{my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { substr($e, 0, 0, 'Q') for 1; print "[$e]" } print "[$h{a}$h{b}]\n";} ],
    [ 'substr in an inner foreach',         q{my %h = (a => 'ab'); for my $e (@h{qw(a)}) { for my $i (1) { substr($e, 0, 0, 'Q') } print "[$e]" } print "[$h{a}]\n";} ],
    # statement level, already right: must stay so
    [ 'W1, s/// at statement level',        q{my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { $e =~ s/./X/ } print "[$h{a}$h{b}]\n";} ],
);
for my $c (@cases) {
    my ( $name, $src ) = @$c;
    my $data = graph_of($src);
    my $err  = producer_stderr();
    if ( $err =~ /\bGAP: / ) { pass "$name: refused by name ($err)"; next }
    is $err, '', "$name: the producer says nothing";
    ok $data, "$name: a wire";
    is [ unstored_writes($data) ], [], "$name: each in-place write of the copy is stored into its item";
}

# AN ARM'S MERGE IS NO WRITE (the LOUD seven): the arm that wrote the alias
# stored its item there; the merge's Phi stored again on every pass wrote the
# literal's item too, which perl never writes (chalk: "Modification of a
# read-only value attempted").
for my $c (
    [ 'kf172, .= under unless',   q{my @a = ('ab', 'cd'); for my $e (@a, 'ef') { $e .= '!' unless $e eq 'ef'; print "[$e]" } print "[@a]\n";} ],
    [ 'kf183, $_ s/// under unless', q{my @a = ('ab', 'cd'); for (@a, 'ef') { s/./X/ unless $_ eq 'ef' } print "[@a]\n";} ],
    [ 'kf184, chop under unless', q{my @a = ('ab', 'cd'); for my $e (@a, 'ef') { chop $e unless $e eq 'ef' } print "[@a]\n";} ],
    [ 'kf198, map .= under unless', q{my @a = ('ab', 'cd'); my @o = map { $_ .= '!' unless $_ eq 'ef'; $_ } @a, 'ef'; print "[@o][@a]\n";} ],
    [ 'kf297, (@a, undef)',       q{my @a = ('ab', 'cd'); for my $e (@a, undef) { $e .= '!' if defined $e } print "[@a]\n";} ],
) {
    my ( $name, $src ) = @$c;
    my $data = graph_of($src);
    my $err  = producer_stderr();
    if ( $err =~ /\bGAP: / ) { pass "$name: refused by name ($err)"; next }
    my @n = $data->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my %by = map { $_->{id} => $_ } @n;
    is [ map { "Assign $_->{id}" } grep {
            $_->{op} eq 'Assign' && ( $by{ $_->{inputs}[0] }{op} // '' ) eq 'Subscript'
                && ( $by{ $_->{inputs}[1] }{op} // '' ) eq 'Phi' && !$by{ $_->{inputs}[1] }{fields}{memory}
        } @n ], [], "$name: no item store of an arm's merge";
}

# A 4-ARGUMENT OR LVALUE substr STORES ITS STRING (EffectTable::replaces_first,
# ModSets): over `do { $x }`, whose item perl aliases and the walk has no place
# for, it is refused by name as s/// and .= are (kf117, kf083, kf248). Missed,
# the write went to a literal of $x's value.
for my $w ( q{substr($e, 0, 1, 'Q')}, q{substr($e, 0, 1) = 'Q'} ) {
    graph_of(qq{my \$x = 'ab'; for my \$e (do { \$x }) { $w; print "[\$e]" } print "[\$x]\\n";});
    like producer_stderr(), qr/GAP: a foreach, map or grep over an item that hands on SVs the walk has no place for \(scope\)/,
        "kf117, do { \$x } with $w: refused by name";
}

# NOT A WRITE: a printf operand. perl flags it OPf_MOD, as sprintf's, and the
# op only reads it (%READS_ITS_OPERANDS); read as a store of the iterator, the
# by-reference alias was refused and the demoted iterator over `sort keys`
# hit the call-list refusal (chalk's corpus curly/dijkstra.pl lost: kf318, kf319).
for my $call ( q{printf "%s %s\n", $v, f($v)}, q{printf STDOUT "%s %s\n", $v, f($v)}, q{my $s = sprintf "%s %s\n", $v, f($v); print $s} ) {
    graph_of(qq{use v5.42; sub f (\$t) { \$t } my %g = (A => 1, B => 2); for my \$v (sort keys %g) { $call }});
    is producer_stderr(), '', "a foreach over sort keys with `$call`: translated";
}

# AND A READ: a printf operand followed by an operand op (`$far{$s}`) was taken
# for an lvalue -- the forward scan met the helem, not the printf -- so it read
# the iterator's bare slot, never stored, under a by-reference alias: `=1` for
# perl's `A=1` (kf319; at the base too, for printf without a handle). The
# deparsed wire prints what perl prints.
{
    require SoN::Deparse;
    # (`printf STDOUT ...` too, chalk's row kf319: the deparser spells its
    # handle as an argument, `printf(*STDOUT, ...)`, and is no witness of it)
    for my $p ( 'printf' ) {
        my $src = qq{sub d { 1 } my %g = (A => 1, B => 2); my %far; for my \$s (sort keys %g) { \$far{\$s} = d(\$s); $p "%s=%d\\n", \$s, \$far{\$s} }};
        my $d   = SoN::Deparse->new;
        my $out = $d->render( graph_of($src) // {} ) // '';
        my $f = "$dir/dp.pl";
        open my $fh, '>', $f or die $!; print $fh $out; close $fh;
        open $fh, '>', "$dir/src.pl" or die $!; print $fh $src; close $fh;
        is scalar qx{$^X $f 2>/dev/null}, scalar qx{$^X $dir/src.pl}, "$p of the iterator beside an element read: read through its alias";
    }
}

done_testing;
