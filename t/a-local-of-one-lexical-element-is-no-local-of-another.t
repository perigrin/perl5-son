# ABOUTME: A `local` of an element of one `my` aggregate, named directly, is no `local` of another's:
# ABOUTME: an element of another handed to a sub reaching unknown code is not refused for it.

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

sub round_trips ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src) or return fail "$name: translates";
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    unless (defined $out) { my $g = $d->gap // '(no reason)'; $g =~ s/\n.*//s; fail "$name: renders"; diag $g; return }
    is run_perl($out), $want, $name or diag "--- emitted ---\n$out";
}

# not_wrong($src, $name): perl's answer, or a refusal by name -- never another answer.
sub not_wrong ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src) or return pass "$name: refused";
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    return pass "$name: refused by name" if !defined $out && ( $d->gap // '' ) =~ /\AGAP: |\Ano main::__PROGRAM__ in the graph/;    # (skipped by name: B::SoN says why)
    is run_perl($out), $want, $name or diag "--- emitted ---\n$out";
}



# FOUND SELF-HOSTING (chalk's Chalk::Regex::Graph::step: `$self->int_( $a[1] )`, whose
# callee reaches a call nothing can be said of, refused because some other sub of the
# program localized an element of its own `my` array).
{
    # (the wire: the deparser cannot yet lift a closure over $self, so the
    # check is that B::SoN translates the closure: a refused sub is no method)
    my $data = graph_of(q{use v5.42; use experimental 'class'; no warnings; our %H = (f => sub { "m@_" }); my @o = (1); sub lo { local $o[0] = 2; $o[0] } class Pg { method if_ ($c, $t) { return 0 unless $c; return $t->() } method m ($v) { $main::H{f}->($v) } method step ($k) { my ($op, @a) = @$k; $self->if_( 1, sub { $self->m( $a[0] ) } ) } } print lo(), Pg->new->step(["x", 7]), "\n";});
    ok( $data && grep( { /step::__ANON__/ } keys( ( $data->{methods} // {} )->%* ) ), 'a local of another array\'s element: the closure translates' );
}
{
    # (A HASH ELEMENT'S `local` through a reference -- chalk's Builder, `local $b->{k}` --
    # is no array element's)
    my $data = graph_of(q{use v5.42; use experimental 'class'; no warnings; our %H = (f => sub { "m@_" }); sub lo { my $r = { k => 1 }; local $r->{k} = 2; $r->{k} } class Pg { method if_ ($c, $t) { return 0 unless $c; return $t->() } method m ($v) { $main::H{f}->($v) } method step ($k) { my ($op, @a) = @$k; $self->if_( 1, sub { $self->m( $a[0] ) } ) } } print lo(), Pg->new->step(["x", 7]), "\n";});
    ok( $data && grep( { /step::__ANON__/ } keys( ( $data->{methods} // {} )->%* ) ), 'a local of a hash element through a reference: the closure translates' );
}
# (ONE THAT MAY BE ITS: through a reference, or a closure over it -- right or refused)
not_wrong( q{use v5.42; no warnings; our %H; sub f { my @a = (5); my $r = \@a; $H{f} = sub { local $r->[0] = 9; $_[0] }; $H{f}->($a[0]) . "$a[0]" } print f(), "\n";}, 'a local through a reference' );
not_wrong( q{use v5.42; no warnings; our %H; sub f { my @a = (5); $H{f} = sub { local $a[0] = 9; $_[0] }; $H{f}->($a[0]) . "$a[0]" } print f(), "\n";}, 'a local in a closure over it' );

done_testing;
