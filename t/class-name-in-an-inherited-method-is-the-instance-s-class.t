# ABOUTME: `__CLASS__` is the class of the instance (perl reads it off $self), not the class
# ABOUTME: whose block holds the method: a subclass that inherits the method sees its own name.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DEFECT (seventh final audit, V5, 7 probes: t/td39, tn114, tn116-tn118,
# tn120, tn124): `__CLASS__` was folded to a Constant of the method's stash,
# with a comment that it is that name "for every call". pp_classname reads
# the class of PADIX_SELF's object: `class P { method m { __CLASS__ } }
# class Q :isa(P) {}` gives PQ, and the wire gave PP. It is ref($self).

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
my $pre = "use v5.38; use experimental 'class'; ";
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $pre, $src; close $o; $f }
sub run_perl ($f) { scalar qx(/usr/bin/timeout 10 $^X $f 2>&1) }
sub round_trips ($src) {
    my $f   = file($src);
    my $j   = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $d   = SoN::Deparse->new;
    my $out = $d->render( eval { Sereal::Decoder->new->decode($j) } // {} );
    return fail("renders: $src") || diag( $d->gap // do { local ( @ARGV, $/ ) = "$dir/err"; <> } ) unless defined $out;
    my $g = "$dir/g$n.pl";
    open my $o, '>', $g or die $!;
    print $o $out;
    close $o;
    is run_perl($g), run_perl($f), "round trips: $src" or diag $out;
}

round_trips($_) for
    'class P { method m { __CLASS__ } } class Q :isa(P) { } say P->new->m, Q->new->m;',
    'class P { method m { __CLASS__ eq "Q" ? "sub" : "base" } } class Q :isa(P) { } say P->new->m, Q->new->m;',
    'class P { method who { __CLASS__ . ":" . ref($self) } } class Q :isa(P) { method who { "Q>" . $self->SUPER::who() } } say P->new->who, " ", Q->new->who;',
    'class P { field $c; ADJUST { $c = __CLASS__ } method c { $c } } class Q :isa(P) { } say P->new->c, Q->new->c;',
    'class P { method m { __CLASS__->name } sub name { "p" } } class Q :isa(P) { sub name { "q" } } say P->new->m, Q->new->m;';

# A FIELD DEFAULT IS A GRAPH OF ITS OWN with no edge to $self, so a default
# that reads __CLASS__ is refused by name, not folded to the stash.
{
    my $src = 'class P { field $c = __CLASS__; method c { $c } } class Q :isa(P) { } say P->new->c, Q->new->c;';
    my $f   = file($src);
    is scalar qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err), '', "refused: $src";
    like do { local ( @ARGV, $/ ) = "$dir/err"; <> }, qr/GAP: .*a field default the producer does not model \(P \$c\)/, 'naming the field default';
}

done_testing;
