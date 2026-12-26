# ABOUTME: An s/// or tr/// in place on a `my` foreach iterator over a list that is not a place stores the
# ABOUTME: iterator's new string into it and its item, never the in-place node, whose value is the count (audit 13, W1).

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

# THE DEPARSER IS NO WITNESS. An in-place s///-tr node (pinned, not /r, over a
# variable's slot) is read by chalk as its count; its new string is the slot
# read after it. So no node but a count takes one as an input -- the
# foreach's write-back stored it into the item and the slot (`1` for `Xb`).
sub in_place_handed_on ($data) {
    my @bad;
    for my $m ( values( ( $data // {} )->{methods}->%* ) ) {
        my %by = map { $_->{id} => $_ } $m->{nodes}->@*;
        my %in_place = map { $_->{id} => 1 } grep {
            $_->{op} =~ /\A(?:RegexSubst|Transliterate)\z/ && defined $_->{control_in}
                && ( $_->{fields}{flags} // '' ) !~ /r/
                && ( $by{ $_->{inputs}[0] }{op} // '' ) eq 'LexicalAccess'
        } $m->{nodes}->@*;
        for my $n ( $m->{nodes}->@* ) {
            next if $n->{op} =~ /\A(?:RegexSubstCount|TransliterateCount)\z/;
            push @bad, "$n->{op} $n->{id}" if grep { $in_place{$_} } $n->{inputs}->@*;
        }
    }
    return @bad;
}

my @cases = (
    [ 'ke140, a call\'s list, s///',  q{sub f { return ('ab', 'cd') } for my $e (f()) { $e =~ s/./X/; print "$e " } print "\n";} ],
    [ 'ke141, a call\'s list, tr',    q{sub f { return ('ab', 'cd') } for my $e (f()) { $e =~ tr/a-z/A-Z/; print "$e " } print "\n";} ],
    [ 'ke177, s///g',                 q{sub f { return ('aab') } for my $e (f()) { $e =~ s/a/A/g; print "$e\n" }} ],
    [ 'ke255, s///e',                 q{sub f { return ('ab') } for my $e (f()) { $e =~ s/a/uc 'x'/e; print "$e\n" }} ],
    [ 'ke191, a failed s///',         q{sub f { return ('ab') } for my $e (f()) { $e =~ s/z/Z/; print "[$e]\n" }} ],
    [ 'ke192, a failed tr',           q{sub f { return ('ab') } for my $e (f()) { $e =~ tr/z/Z/; print "[$e]\n" }} ],
    [ 'ke146, values %h',             q{my %h = (a => 'xy'); for my $v (values %h) { $v =~ s/x/X/; print "$v $h{a} " } print "$h{a}\n";} ],
    [ 'ke093, values %h, tr',         q{my %h = (a => 'ab'); for my $e (values %h) { $e =~ tr/a/A/; print "$h{a} " } print "$h{a}\n";} ],
    [ 'ke053, a hash slice',          q{my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { $e =~ s/./X/; print "$h{a}$h{b} " } print "\n";} ],
    [ 'ke324, lc',                    q{my $x = 'ab'; for my $e (lc $x) { $e =~ tr/a/A/; print "$e $x\n" }} ],
    [ 'ke318, in an if',              q{sub f { return ('ab') } for my $e (f()) { if (1) { $e =~ s/a/A/ } print "$e\n" }} ],
    [ 'ke176, the count too',         q{sub f { return ('ab', 'cd') } for my $e (f()) { my $c = $e =~ s/./X/; print "$c$e " } print "\n";} ],
    # (over a place the iterator is its element, a Subscript: no slot to read)
    [ 'ke085, @a, tr',                q{my @a = ('ab', 'cd'); for my $e (@a) { $e =~ tr/a-z/A-Z/; print "@a " } print "@a\n";} ],
    [ 'kd306, ($x = $h{k}), tr',      q{my %h = (k => 'ab'); my $x; for my $e ($x = $h{k}) { $e =~ tr/a/A/; } print "$x $h{k}\n";} ],
    [ 'a plain my, s/// and tr',      q{my $s = 'ab'; $s =~ s/a/A/; $s =~ tr/b/B/; my $n = ($s =~ tr/A//); print "$s $n\n";} ],
);
for my $c (@cases) {
    my ( $name, $src ) = @$c;
    my $data = graph_of($src);
    is producer_stderr(), '', "$name: the producer says nothing";
    ok $data, "$name: a wire";
    is [ in_place_handed_on($data) ], [], "$name: no node but a count takes the in-place node";
}

# A CLASS FIELD AS THE LIST (ke100): the item stored back is the iterator's
# new string, so the field is.
{
    my $data = graph_of(<<'P');
use v5.42; use experimental 'class';
class P { field $n = 'ab'; method m { for my $e ($n) { $e =~ s/a/A/; print "$n " } $n } }
print P->new->m, "\n";
P
    is producer_stderr(), '', 'ke100, a field: the producer says nothing';
    is [ in_place_handed_on($data) ], [], 'ke100, a field: no node but a count takes the in-place node';
}

# A STORE INTO THE COPY'S SLOT after the s/// (a handler stores a demoted slot
# and binds nothing) is its item's too: `$v .= '!'` reached $v, not $h{a}.
{
    my $data = graph_of(<<'P');
my %h = (a => 'xy'); for my $v (values %h) { $v =~ s/x/X/; $v .= '!'; print "[$v]" } print "[$h{a}]\n";
P
    is producer_stderr(), '', 'kex1, a store after: the producer says nothing';
    my @n = $data->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my %by = map { $_->{id} => $_ } @n;
    my ($cat) = grep { $_->{op} eq 'Concat' && grep { ( $by{$_}{fields}{value} // '' ) eq '!' } $_->{inputs}->@* } @n;
    ok $cat, 'kex1: the .= is a Concat';
    is [ map { $by{ $_->{inputs}[0] }{op} } grep { $_->{op} eq 'Assign' && $cat && $_->{inputs}[1] == $cat->{id} } @n ],
        bag { item 'LexicalAccess'; item 'Subscript'; end },
        'kex1: the new string is stored into the slot and the item';
}

# `"$x"` IS A NEW STRING (ke325): folded to $x's Constant, a foreach over it
# took it read-only and died; it is a Copy.
{
    my $data = graph_of(q{my $x = 'ab'; for my $e ("$x") { $e =~ s/a/A/; print "$e $x\n" }});
    is producer_stderr(), '', 'ke325: the producer says nothing';
    my @n = $data->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my %by = map { $_->{id} => $_ } @n;
    ok scalar( grep { $_->{op} eq 'ArrayLiteral' && grep { $by{$_}{op} eq 'Copy' } $_->{inputs}->@* } @n ),
        'ke325: the foreach list holds a Copy of "$x"';
}

done_testing;
