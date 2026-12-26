# ABOUTME: A foreach, map or grep over a choice of lists, a grep beside other items, a grep whose map's body calls
# ABOUTME: unknown code, or X // (): the scalars perl hands on, stored through -- each once refused.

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

round_trips(<<'EOP', q{a grep over X // ()});
use v5.42; sub anyb { my ($n, $b) = @_; return 1 if $n->{hit}; return scalar grep { anyb($_, $b) } ( +($n->{items} // [])->@*, +($n->{alts} // [])->@*, $n->{body} // () ); } print anyb({ items => [ { hit => 1 }, { hit => 0 } ], body => { hit => 1 } }, 0), anyb({ alts => [ { hit => 0 } ] }, 0), "\n";
EOP
round_trips(<<'EOP', q{stored through X // ()});
use v5.42; my $n = { items => [ 1, 2 ], body => 3 }; my $f = sub { $_[0] .= "y"; 1 }; my $c = grep { $f->($_) } ( +($n->{items} // [])->@*, +($n->{alts} // [])->@*, $n->{body} // () ); print "$c|$n->{items}->@*|$n->{body}|", (exists $n->{alts} ? 1 : 0), "\n";
EOP
round_trips(<<'EOP', q{a map calling unknown code over a grep});
use v5.42; package P { sub in { $_[0]{in} } sub pat { my ($s) = @_; $s->{n}++; return $s->{v} } } my $s = bless { in => [ (map { bless { v => $_, n => 0 }, 'P' } 1 .. 2), undef ] }, 'P'; my @p = map { $_->pat } grep { ref } $s->in->@*; print "@p|", join(",", map { $_->{n} } grep { ref } $s->in->@*), "\n";
EOP
round_trips(<<'EOP', q{stored through that grep});
use v5.42; package P { sub in { $_[0]{in} } } my $s = bless { in => [ 1, 0, 2 ] }, 'P'; my $f = sub { $_[0] .= "!"; $_[0] }; my @p = map { $f->($_) } grep { $_ } $s->in->@*; print "@p|@{ $s->in }\n";
EOP
round_trips(<<'EOP', q{X // () beside an item});
use v5.42; my $n = { body => 3 }; for my $e (1, $n->{body} // ()) { print $e } print "\n"; my $c = grep { $_ > 1 } (1, $n->{body} // ()); print "$c\n";
EOP
round_trips(<<'EOP', q{a foreach storing through X // (), which makes no entry});
use v5.42; my $n = { body => 3 }; my $f = sub { $_[0] .= "y"; 1 }; for my $e (1, $n->{body} // ()) { my $x = $e; $f->($e) if $e > 1; print "$x$e," } print "$n->{body}\n"; for my $e (1, $n->{nope} // ()) { $f->(my $y = 1); print "[$e]" } print exists $n->{nope} ? "made" : "no", "\n";
EOP
graph_of(<<'EOP');
use v5.42; my @a = (3, 0, 2); my @b = (9); my $f = sub { $_[0] .= "!" }; my $g = sub { push @a, 7; 4 }; for my $e ((grep { $_ } @a), $g->()) { $f->($e); print "$e " } print "@a|@b\n";
EOP
like producer_stderr(), qr/GAP: a list item perl hands on as an SV/, q{still refused, a later item that moves what a grep handed on};
graph_of(<<'EOP');
use v5.42; my ($x, $y) = (1, 0); my $f = sub { $_[0] .= "!" }; $f->($_) for grep { $_ } $x, $y; print "$x $y\n"; $_ .= "?" for grep { $_ } $y, $x; print "$x $y\n";
EOP
like producer_stderr(), qr/GAP: a foreach over a grep whose body stores/, q{still refused, a grep over a plain my};

# (built; the deparser renders no AliasList but the one a loop walks: chalk's
# t2-a-loop-over-the-scalars-an-item-hands-on.t compares them with perl)
graph_of(<<'EOP');
use v5.42; sub mk { my ($k, @i) = @_; return bless { k => $k, i => [@i] }, 'N' } package N { sub leaves { my ($s) = @_; return $s unless $s->{i}->@*; return map { $_->leaves } $s->{k} eq 't' ? $s->{i}->@[1, 2] : $s->{i}->@*; } } print join(",", map { $_->{k} } main::mk('t', map { main::mk($_) } 1 .. 3)->leaves), "|", join(",", map { $_->{k} } main::mk('u', map { main::mk($_) } 1 .. 3)->leaves), "\n";

EOP
unlike producer_stderr(), qr/GAP:/, q{a map over ?: of a slice and an array: built};
graph_of(<<'EOP');
use v5.42; my @a = (1 .. 4); my $k = 1; my $bump = sub { $_[0] .= "!" }; my @r = map { $bump->($_); $_ } $k ? @a[1, 2] : @a; print "@r|@a\n"; $k = 0; @r = map { $bump->($_); $_ } $k ? @a[1, 2] : @a; print "@r|@a\n";

EOP
unlike producer_stderr(), qr/GAP:/, q{stored through it: built};
graph_of(<<'EOP');
use v5.42; my @a = (1 .. 3); my @b = (7, 8); my $f = sub { $_[0] .= "!" }; for my $k (0, 1) { for my $e ($k ? @a[0, 2] : grep { $_ > 7 } @b) { $f->($e) } } print "@a|@b\n"; for my $k (0, 1) { my $n = grep { $f->($_) } $k ? @a[1, 2] : @b; print "$n|@a|@b\n" }

EOP
unlike producer_stderr(), qr/GAP:/, q{a foreach over ?: of a slice and a grep: built};
graph_of(<<'EOP');
use v5.42; my @a = (3, 1, 2); my @b = (9); my $f = sub { $_[0] .= "!" }; for my $e (@b, sort { $a <=> $b } @a) { $f->($e); print "$e " } print "@a|@b\n"; for my $e (reverse(@a), @b) { $f->($e); print "$e " } print "@a|@b\n";

EOP
unlike producer_stderr(), qr/GAP:/, q{a sort and a reverse beside an array, stored through: built};

# (an iterator kept in memory over arrays beside other items: never a copy of the item -- refused by name until the
# arrays are known to be stored through it)
for my $t (
    [ 'stored through',       'for my $e (@a, @b) { my $r = \$e; $$r .= "!"; print $e }' ],
    [ 'a nested s///',        'for my $e (@a, @b) { s/^/X/ for $e; print $e }' ],
) {
    graph_of(qq{use v5.42; my \@a = ("ab"); my \@b = ("cd"); $t->[1] print "\@a \@b\\n";\n});
    like producer_stderr(), qr/GAP: a foreach, map or grep over .* an array beside other items/, "an iterator over two arrays, $t->[0]: refused, not wrong";
}

done_testing;
