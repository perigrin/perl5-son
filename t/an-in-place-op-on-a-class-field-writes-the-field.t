# ABOUTME: s///, tr/// on a class field, and chop, chomp, op=, a list match, a $_[0] write on ($field = SRC),
# ABOUTME: read and write the field (a FieldAccess at its version), never a pad slot of its name (audit 12, V2).

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Verify;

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

my $PRE = "use v5.38; use experimental 'class';";

# THE DEPARSER IS NO WITNESS: the graph must name the field. No LexicalAccess of
# the field's name (a slot nothing reads), the field stored $stores times in
# P::m (an Assign into a FieldAccess), each op's subject a FieldAccess read at
# a version, and the wire passes the verifier.
sub writes_the_field ($body, $name, $stores, %o) {
    my $data = graph_of("$PRE $body");
    is producer_stderr(), '', "$name: the producer says nothing";
    unless ($data) { fail "$name: translates"; return }
    is [ SoN::Verify::verify($data)->{violations}->@* ], [], "$name: the wire verifies";
    my ($m) = grep { /P::m\z/ } keys $data->{methods}->%*;
    my @n = $data->{methods}{$m}{nodes}->@*;
    my %by = map { $_->{id} => $_ } @n;
    is [ grep { $_->{op} eq 'LexicalAccess' && ( $_->{fields}{symbol} // '' ) eq 'n' } @n ], [], "$name: no pad slot \$n";
    is scalar( grep { $_->{op} eq 'Assign' && $by{ $_->{inputs}[0] }{op} eq 'FieldAccess' } @n ), $stores, "$name: the field is stored $stores times";
    for my $op ( $o{subject} // () ) {
        ok scalar( grep { $_->{op} eq $op && $by{ $_->{inputs}[0] }{op} eq 'FieldAccess' && defined $by{ $_->{inputs}[0] }{mem_in} } @n ),
            "$name: the $op reads the field at a version";
    }
    for my $op ( $o{holds} // () ) {
        ok scalar( grep { $_->{op} eq 'ArrayLiteral' && grep { $by{$_}{op} eq $op } $_->{inputs}->@* } @n ), "$name: \@m holds the $op";
    }
}

writes_the_field(q{class P { field $n = 'ab'; method m { $n =~ s/a/A/; $n } }}, 'kd445 s///', 1, subject => 'RegexSubst');
writes_the_field(q{class P { field $n = 'ab'; method m { $n =~ tr/a/A/; $n } }}, 'kd446 tr///', 1, subject => 'Transliterate');
writes_the_field(q{class P { field $n = 'aab'; method m { my $c = $n =~ s/a/A/g; "$c $n" } }}, 'kd448 s///g count', 1, subject => 'RegexSubst');
writes_the_field(q{class P { field $n = 'ab'; method m { my $r = $n =~ s/a/A/r; "$r $n" } }}, 'kd449 s///r', 0, subject => 'RegexSubst');
writes_the_field(q{class P { field $n = 'ab'; method m { my $c = ($n =~ tr/a//); "$c $n" } }}, 'kd471 tr count', 0, subject => 'Transliterate');
writes_the_field(q{class P { field $n; method m ($v) { ($n = $v) =~ s/a/A/; $n } }}, 'kd325 s/// of ($n = $v)', 2, subject => 'RegexSubst');
writes_the_field(q{class P { field $n; method m ($v) { ($n = $v) =~ tr/a/A/; $n } }}, 'kd328 tr/// of ($n = $v)', 2);   # (its subject is the copied value)
writes_the_field(q{class P { field $n; method m ($v) { chop($n = $v); $n } }}, 'kd326 chop of ($n = $v)', 2);
writes_the_field(q{class P { field $n; method m ($v) { chomp($n = $v); $n } }}, 'kd327 chomp of ($n = $v)', 2);
writes_the_field(q{class P { field $n = 1; method m ($v) { ($n = $v) += 2; $n } }}, 'kd395 += on ($n = $v)', 2);
writes_the_field(q{class P { field $n; method m ($v) { ($n = $v) .= $v; $n } }}, 'kd430 .= $v on ($n = $v)', 2);
writes_the_field(q{class P { field $n; method m ($v) { my @m = ($n = $v) =~ /(.)(.)/; "@m $n" } }}, 'kd394 a list match of ($n = $v)', 1, holds => 'RegexMatch');
writes_the_field(q{sub g { $_[0] .= 'z' } class P { field $n; method m ($v) { main::g($n = $v); $n } }}, 'kd332 a $_[0] write on ($n = $v)', 1);
writes_the_field(q{class P { field $n = 'ab'; method m { undef $n; defined $n ? 1 : 0 } }}, 'undef $n', 1);
writes_the_field(q{class P { field $n = 'ab'; method m { chop $n; $n } }}, 'kd329 chop $n', 1);

# NOR A `my`: a stacked match is no op=, and its subject's target was read
# again as the list's value (`@m` was `($n)` for perl's `(a, b)`).
{
    my $data = graph_of(q{my $v = $ENV{CHALK_NO_SUCH} // 'ab'; my @m = (my $n = $v) =~ /(.)(.)/; print "@m $n\n";});
    my @n = $data->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my %by = map { $_->{id} => $_ } @n;
    ok scalar( grep { $_->{op} eq 'ArrayLiteral' && ( $_->{fields}{symbol} // '' ) eq 'm' && grep { $by{$_}{op} eq 'RegexMatch' } $_->{inputs}->@* } @n ),
        'a list match of (my $n = $v): @m holds the RegexMatch';
}

done_testing;
